import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

import 'plain_text.dart';

import 'retry_schedule.dart';
import '../l10n/l10n.dart';
import 'http_client.dart';

/// One entry from an RSS or Atom feed.
class FeedItem {
  final String title;
  final String? summary;
  final DateTime? published;
  final String? link;

  /// The publisher's own tags — RSS `<category>`, Atom `term`. WIRED files
  /// its coupon posts under "Gear / Deals", which is a plainer signal than
  /// anything in the headline.
  final List<String> categories;

  const FeedItem({
    required this.title,
    this.summary,
    this.published,
    this.link,
    this.categories = const [],
  });
}

/// Whether [item] is selling something rather than reporting something.
///
/// Built from what the panel's own feeds actually carry. On the day this was
/// written, 26 of WIRED's first 40 items were coupon posts — "Peacock Promo
/// Codes: 40% Off September 2026", "Motley Fool Promo Code: \$200 Off" —
/// crowding the news out of a seven-line tile. They give themselves away three
/// ways, and any one is enough:
///
/// - the **headline**: promo codes, coupons, vouchers, "40% off", "\$20 off",
///   and anything labelled sponsored or paid for;
/// - the **address**: `/story/peacock-promo-code/`, `/sponsored/`;
/// - the **publisher's category**: "Deals", "Coupons", "Sponsored".
///
/// Deliberately not "deal" on its own: a trade deal, a Brexit deal and a pay
/// deal are all news. Nor buying guides and reviews, which are editorial even
/// when they earn commission.
bool isPromotional(FeedItem item) {
  final title = item.title.toLowerCase();
  if (_promoTitle.hasMatch(title)) return true;

  final link = item.link;
  if (link != null) {
    final path = (Uri.tryParse(link)?.path ?? link).toLowerCase();
    if (_promoPath.hasMatch(path)) return true;
  }

  for (final c in item.categories) {
    // "Gear / Deals" — the last part is the one that says what it is.
    final leaf = c.split('/').last.trim().toLowerCase();
    if (_promoCategories.contains(leaf)) return true;
  }
  return false;
}

final _promoTitle = RegExp(
  r'\bpromo(tional)? codes?\b'
  r'|\bcoupons?\b'
  r'|\b(discount|voucher|referral) codes?\b'
  r'|\bvouchers?\b'
  r'|\b\d+% off\b'
  r'|[$£€]\s?\d[\d,.]*\s+off\b'
  r'|\bsponsored\b|\bpaid (post|content|partnership)\b'
  r'|\bpartner content\b|\badvertorial\b|\badvertisement\b'
  r'|^\s*\[ad\]|^\s*ad\s*[:|\-–]|\(ad\)'
  r'|\b(black friday|cyber monday|prime day|boxing day) deals?\b'
  r'|\bdeal alert\b|\btoday.s best deals\b',
);

final _promoPath = RegExp(
  r'promo-codes?\b|\bcoupons?\b|coupon-codes?|discount-codes?'
  r'|voucher-codes?|/sponsored\b|/paid-post|/partner-content|/advertorial'
  r'|/deals/',
);

const _promoCategories = {
  'deals',
  'coupons',
  'coupon',
  'promo codes',
  'promotions',
  'promotion',
  'sponsored',
  'sponsored content',
  'partner content',
  'paid content',
  'paid post',
  'advertisement',
  'advertorial',
};

/// One event from an iCalendar feed.
class CalendarEvent {
  final String title;
  final DateTime start;
  final DateTime? end;
  final bool allDay;
  final String? location;

  const CalendarEvent({
    required this.title,
    required this.start,
    this.end,
    this.allDay = false,
    this.location,
  });
}

class _Cached<T> {
  _Cached(this.items, this.fetchedAt, this.error);
  final List<T> items;
  final DateTime fetchedAt;
  final String? error;
}

/// Fetches and caches the feeds dashboard widgets read from.
///
/// Keyed by URL rather than by widget, so two widgets pointed at the same
/// feed cost one fetch. Everything is cached and served stale while a refresh
/// is in flight — a dashboard should never flash empty because a news site is
/// slow, and on a panel nobody is watching, a fetch failing is not worth
/// clearing the screen for.
class FeedService extends ChangeNotifier {
  FeedService({Duration? refreshInterval})
    : _refreshInterval = refreshInterval ?? const Duration(minutes: 15);

  final Duration _refreshInterval;

  final Dio _dio = httpClient(
    connect: const Duration(seconds: 8),
    receive: const Duration(seconds: 12),
    responseType: ResponseType.plain,
    headers: const {'User-Agent': homeCanvasAgent},
  );

  final Map<String, _Cached<FeedItem>> _feeds = {};

  /// When each feed's headlines were fetched — not when it was last tried,
  /// which is what its cache entry is stamped with.
  final Map<String, DateTime> _refreshed = {};

  /// When the headlines [feed] gives for [url] were fetched.
  DateTime? refreshedAt(String url) => _refreshed[url];
  final Map<String, _Cached<CalendarEvent>> _calendars = {};
  final Set<String> _inFlight = {};

  /// Each site's icon by origin, null where none was found.
  final Map<String, String?> _icons = {};
  Timer? _timer;

  /// Retries quickly until something has been fetched, then settles.
  ///
  /// A fixed periodic timer meant a feed that failed at boot — which is most
  /// of them, since the panel starts before the network — stayed empty for the
  /// whole interval.
  late final RetrySchedule _retry = RetrySchedule(settled: _refreshInterval);

  bool _disposed = false;

  /// Whether anything at all has been fetched. Per-service rather than
  /// per-feed: the question being asked is "is this panel working yet", and
  /// one feed answering is enough to say the network is up.
  bool get hasAnyContent =>
      _feeds.values.any((c) => c.items.isNotEmpty) ||
      _calendars.values.any((c) => c.items.isNotEmpty);

  void start() {
    if (_timer != null) return;
    _scheduleNext();
  }

  void _scheduleNext() {
    _timer?.cancel();
    _timer = Timer(_retry.next(hasContent: hasAnyContent), () {
      refreshAll();
      if (!_disposed) _scheduleNext();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _dio.close(force: true);
    super.dispose();
  }

  /// Items for [url], fetching them if they aren't cached yet. Returns
  /// whatever is known now — possibly nothing on the very first call, with a
  /// rebuild to follow once the fetch lands.
  ///
  /// [maxAge] lets a widget ask for fresher content than the default: a news
  /// tile watching a wire service wants minutes, one showing a weekly blog
  /// does not, and there is no reason for either to impose its choice on the
  /// other.
  List<FeedItem> feed(String url, {Duration? maxAge}) {
    if (url.isEmpty) return const [];
    final cached = _feeds[url];
    if (cached == null || _isStale(cached.fetchedAt, maxAge)) _fetchFeed(url);
    return cached?.items ?? const [];
  }

  /// Headlines for [url] as though just fetched — a test's, with no network.
  @visibleForTesting
  void seed(String url, List<FeedItem> items) {
    _feeds[url] = _Cached(items, DateTime.now(), null);
    _refreshed[url] = DateTime.now();
    notifyListeners();
  }

  List<CalendarEvent> calendar(String url) {
    if (url.isEmpty) return const [];
    final cached = _calendars[url];
    if (cached == null || _isStale(cached.fetchedAt)) _fetchCalendar(url);
    return cached?.items ?? const [];
  }

  String? errorFor(String url) => _feeds[url]?.error ?? _calendars[url]?.error;

  bool _isStale(DateTime at, [Duration? maxAge]) =>
      DateTime.now().difference(at) > (maxAge ?? _refreshInterval);

  /// The icon of the site [link] is on, looked for once per site — so a
  /// headline can show where it came from. Null until found, or if there is
  /// none.
  String? siteIcon(String? link) {
    final uri = link == null ? null : Uri.tryParse(link);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      return null;
    }
    final origin = '${uri.scheme}://${uri.host}';
    if (_icons.containsKey(origin)) return _icons[origin];
    _findIcon(origin);
    return null;
  }

  Future<void> _findIcon(String origin) async {
    if (!_inFlight.add(origin)) return;
    try {
      final body = await _get('$origin/');
      // Most sites have this one whether or not the page names it; if not,
      // the headline falls back to a letter.
      _icons[origin] =
          (body == null ? null : pickIcon(origin, body)) ??
          '$origin/apple-touch-icon.png';
      notifyListeners();
    } finally {
      _inFlight.remove(origin);
    }
  }

  /// The best icon a page's `<head>` offers: an apple-touch-icon first, as
  /// the one reliably a PNG of some size, then the largest other icon.
  /// `.ico` and SVG are skipped — Flutter draws neither.
  @visibleForTesting
  static String? pickIcon(String origin, String page) {
    final end = page.toLowerCase().indexOf('</head>');
    final head = html.parse(end < 0 ? page : page.substring(0, end));
    final base = Uri.parse('$origin/');
    String? best;
    var bestScore = 0;
    for (final l in head.querySelectorAll('link')) {
      final rel = (l.attributes['rel'] ?? '').toLowerCase();
      final href = (l.attributes['href'] ?? '').trim();
      if (!rel.contains('icon') || rel.contains('mask') || href.isEmpty) {
        continue;
      }
      final Uri uri;
      try {
        uri = base.resolve(href);
      } catch (_) {
        continue;
      }
      if (uri.scheme != 'https' && uri.scheme != 'http') continue;
      final type = (l.attributes['type'] ?? '').toLowerCase();
      final path = uri.path.toLowerCase();
      if (path.endsWith('.ico') ||
          path.endsWith('.svg') ||
          type.contains('svg') ||
          type.contains('icon')) {
        continue;
      }
      final size =
          int.tryParse(
            RegExp(
                  r'(\d+)x\d+',
                ).firstMatch(l.attributes['sizes'] ?? '')?.group(1) ??
                '',
          ) ??
          16;
      final score = (rel.contains('apple-touch') ? 10000 : 0) + size;
      if (score > bestScore) {
        best = uri.toString();
        bestScore = score;
      }
    }
    return best;
  }

  /// Fetch [urls] again now, however fresh they are, finishing when all have
  /// landed. For a pull-to-refresh, which wants to know when to stop spinning.
  Future<void> refresh(Iterable<String> urls) =>
      Future.wait([for (final u in urls) _fetchFeed(u)]);

  /// Has [urls] fetched, those that are missing or old, and finishes once
  /// each has been tried — by this or by a fetch already going — or [within]
  /// has passed. For reading them out: there is no second look.
  Future<void> ready(
    Iterable<String> urls, {
    Duration within = const Duration(seconds: 10),
  }) async {
    final until = DateTime.now().add(within);
    for (final url in urls) {
      final cached = _feeds[url];
      if (cached == null ||
          cached.error != null ||
          _isStale(cached.fetchedAt)) {
        unawaited(_fetchFeed(url));
      }
    }
    while (urls.any(_inFlight.contains) && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Stops keeping [url] fresh: it was wanted once.
  void forget(String url) {
    _feeds.remove(url);
    _refreshed.remove(url);
  }

  void refreshAll() {
    for (final url in _feeds.keys.toList()) {
      _fetchFeed(url);
    }
    for (final url in _calendars.keys.toList()) {
      _fetchCalendar(url);
    }
  }

  /// The most of a feed or calendar taken. Ordinary ones are tens of
  /// kilobytes, a calendar with years of history a few megabytes; anything
  /// past this is not something to hold in memory on a Pi.
  static const int _maxBytes = 10 * 1024 * 1024;

  Future<String?> _get(String url) async {
    final cancel = CancelToken();
    try {
      final r = await _dio.get<List<int>>(
        url,
        cancelToken: cancel,
        options: Options(responseType: ResponseType.bytes),
        onReceiveProgress: (got, _) {
          if (got > _maxBytes) cancel.cancel('over ${_maxBytes ~/ 1048576} MB');
        },
      );
      final bytes = r.data;
      return bytes == null ? null : utf8.decode(bytes, allowMalformed: true);
    } catch (e) {
      debugPrint('FeedService: $url failed: $e');
      return null;
    }
  }

  Future<void> _fetchFeed(String url) async {
    if (!_inFlight.add(url)) return;
    try {
      final body = await _get(url);
      if (body == null) {
        _feeds[url] = _Cached(
          _feeds[url]?.items ?? const [],
          DateTime.now(),
          tr('widget.news.feedUnreachable', 'Feed unreachable'),
        );
      } else {
        // Parsed on another isolate: a long feed took long enough on this
        // one to drop frames from whatever was playing.
        _feeds[url] = _Cached(
          await compute(parseFeed, body),
          DateTime.now(),
          null,
        );
        _refreshed[url] = DateTime.now();
      }
      notifyListeners();
    } finally {
      _inFlight.remove(url);
    }
  }

  Future<void> _fetchCalendar(String url) async {
    if (!_inFlight.add(url)) return;
    try {
      // webcal:// is just https:// wearing a hat — it is what Apple and
      // Google hand out for subscription links.
      final fetchUrl = url.replaceFirst(RegExp(r'^webcal://'), 'https://');
      final body = await _get(fetchUrl);
      if (body == null) {
        _calendars[url] = _Cached(
          _calendars[url]?.items ?? const [],
          DateTime.now(),
          tr('widget.news.calendarUnreachable', 'Calendar unreachable'),
        );
      } else {
        _calendars[url] = _Cached(
          await compute(parseIcs, body),
          DateTime.now(),
          null,
        );
      }
      notifyListeners();
    } finally {
      _inFlight.remove(url);
    }
  }

  /// Blend several feeds into one list.
  ///
  /// Not simply "newest first": a wire service posting every few minutes
  /// would bury a slower feed entirely, and the point of adding a second
  /// source is to see it. So each item is scored on how recent it is *and*
  /// on how many items that feed has already contributed, which lets a
  /// genuinely fresh story from a busy feed still win while a quiet feed's
  /// best item is never crowded out.
  ///
  /// Undated items are treated as a day old — old enough not to lead, recent
  /// enough not to vanish.
  static List<FeedItem> mix(
    List<List<FeedItem>> feeds, {
    required int max,
    DateTime? now,
    double perFeedPenalty = 0.65,
  }) {
    final at = now ?? DateTime.now();
    final scored = <({FeedItem item, double score})>[];

    for (final feed in feeds) {
      final sorted = [...feed]
        ..sort((a, b) {
          final x = a.published, y = b.published;
          if (x == null && y == null) return 0;
          if (x == null) return 1;
          if (y == null) return -1;
          return y.compareTo(x);
        });
      for (var i = 0; i < sorted.length; i++) {
        final published =
            sorted[i].published ?? at.subtract(const Duration(days: 1));
        final hours = at.difference(published).inMinutes / 60.0;
        // Halves roughly every six hours, so today's news leads and
        // yesterday's is still present rather than gone.
        final recency = 1 / (1 + (hours < 0 ? 0 : hours) / 6);
        final fairness = 1 / (1 + i * perFeedPenalty);
        scored.add((item: sorted[i], score: recency * fairness));
      }
    }

    scored.sort((a, b) => b.score.compareTo(a.score));

    // The same story often appears in two feeds, and twice in one feed is
    // not unheard of either.
    final seen = <String>{};
    final out = <FeedItem>[];
    for (final s in scored) {
      final key = s.item.title.toLowerCase().trim();
      if (!seen.add(key)) continue;
      out.add(s.item);
      if (out.length >= max) break;
    }
    return out;
  }

  /// RSS 2.0 and Atom, which differ enough in element names to be worth
  /// handling separately but not enough to be worth a dependency.
  @visibleForTesting
  static List<FeedItem> parseFeed(String body) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(body);
    } catch (e) {
      debugPrint('FeedService: malformed feed: $e');
      return const [];
    }

    String? text(XmlElement e, String name) {
      final match = e.findElements(name).firstOrNull;
      return match?.innerText.trim();
    }

    final items = <FeedItem>[];

    for (final item in doc.findAllElements('item')) {
      final title = text(item, 'title');
      if (title == null || title.isEmpty) continue;
      items.add(
        FeedItem(
          title: _unescape(title),
          summary: _stripHtml(text(item, 'description')),
          published: _parseDate(text(item, 'pubDate')),
          link: text(item, 'link'),
          categories: [
            for (final c in item.findElements('category'))
              if (c.innerText.trim().isNotEmpty) _unescape(c.innerText.trim()),
          ],
        ),
      );
    }

    for (final entry in doc.findAllElements('entry')) {
      final title = text(entry, 'title');
      if (title == null || title.isEmpty) continue;
      items.add(
        FeedItem(
          title: _unescape(title),
          summary: _stripHtml(text(entry, 'summary') ?? text(entry, 'content')),
          published: _parseDate(
            text(entry, 'updated') ?? text(entry, 'published'),
          ),
          link: entry.findElements('link').firstOrNull?.getAttribute('href'),
          categories: [
            for (final c in entry.findElements('category'))
              if ((c.getAttribute('term') ?? '').trim().isNotEmpty)
                c.getAttribute('term')!.trim(),
          ],
        ),
      );
    }

    items.sort((a, b) {
      final at = a.published, bt = b.published;
      if (at == null || bt == null) return 0;
      return bt.compareTo(at);
    });
    return items;
  }

  /// The subset of iCalendar a dashboard needs: the summary, when it starts,
  /// when it ends, and whether it is an all-day event.
  ///
  /// Recurrence is not expanded. A repeating event therefore shows on its
  /// first occurrence only, which is wrong often enough to be worth saying
  /// out loud — most published feeds (Google, Apple, Outlook subscription
  /// links) already expand recurrences for you, which is why this is
  /// tolerable rather than merely convenient.
  @visibleForTesting
  static List<CalendarEvent> parseIcs(String body) {
    // Long lines are wrapped with a CRLF and a leading space or tab.
    final unfolded = body.replaceAll(RegExp(r'\r?\n[ \t]'), '');
    final events = <CalendarEvent>[];

    String? summary, location;
    DateTime? start, end;
    var allDay = false;
    var inEvent = false;

    for (final raw in unfolded.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line == 'BEGIN:VEVENT') {
        inEvent = true;
        summary = location = null;
        start = end = null;
        allDay = false;
        continue;
      }
      if (!inEvent) continue;
      if (line == 'END:VEVENT') {
        inEvent = false;
        if (summary != null && start != null) {
          events.add(
            CalendarEvent(
              title: summary,
              start: start,
              end: end,
              allDay: allDay,
              location: location,
            ),
          );
        }
        continue;
      }

      final colon = line.indexOf(':');
      if (colon < 0) continue;
      final name = line.substring(0, colon);
      final value = line.substring(colon + 1);
      final key = name.split(';').first.toUpperCase();

      switch (key) {
        case 'SUMMARY':
          summary = _unescapeIcs(value);
        case 'LOCATION':
          location = _unescapeIcs(value);
        case 'DTSTART':
          allDay =
              name.toUpperCase().contains('VALUE=DATE') &&
              !name.toUpperCase().contains('DATE-TIME');
          start = _parseIcsDate(value);
        case 'DTEND':
          end = _parseIcsDate(value);
      }
    }

    events.sort((a, b) => a.start.compareTo(b.start));
    return events;
  }

  static DateTime? _parseIcsDate(String v) {
    final s = v.trim();
    // 20260812  |  20260812T090000  |  20260812T090000Z
    final m = RegExp(
      r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})(Z)?)?$',
    ).firstMatch(s);
    if (m == null) return null;
    final year = int.parse(m.group(1)!);
    final month = int.parse(m.group(2)!);
    final day = int.parse(m.group(3)!);
    final hour = int.tryParse(m.group(4) ?? '') ?? 0;
    final minute = int.tryParse(m.group(5) ?? '') ?? 0;
    final second = int.tryParse(m.group(6) ?? '') ?? 0;
    final utc = m.group(7) != null;
    final dt = utc
        ? DateTime.utc(year, month, day, hour, minute, second).toLocal()
        : DateTime(year, month, day, hour, minute, second);
    return dt;
  }

  static String _unescapeIcs(String v) => v
      .replaceAll(r'\,', ',')
      .replaceAll(r'\;', ';')
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\N', '\n')
      .replaceAll(r'\\', r'\');

  /// Decodes the HTML entities feeds arrive full of.
  ///
  /// Named ones first, then numeric, which is also what unpicks the
  /// double-encoding feeds are prone to: `&amp;#038;` becomes `&#038;` on the
  /// first pass and `&` on the second.
  ///
  /// The numeric pass matters more than it looks. Feeds are full of `&#8217;`
  /// for an apostrophe and `&#8211;` for a dash, and a headline reading
  /// "Simpsons: Hit &#038; Run" on the wall is the sort of thing you notice
  /// every time you walk past it.
  static String _unescape(String v) => decodeEntities(v);

  static String? _stripHtml(String? v) {
    if (v == null || v.isEmpty) return null;
    final text = plainText(v);
    return text.isEmpty ? null : text;
  }

  static DateTime? _parseDate(String? v) {
    if (v == null || v.isEmpty) return null;
    final iso = DateTime.tryParse(v);
    if (iso != null) return iso.toLocal();
    // RFC 822, as RSS uses: "Mon, 10 Aug 2026 07:11:00 +0100"
    final m = RegExp(
      r'(\d{1,2})\s+(\w{3})\s+(\d{4})\s+(\d{2}):(\d{2})(?::(\d{2}))?',
    ).firstMatch(v);
    if (m == null) return null;
    const months = {
      'jan': 1,
      'feb': 2,
      'mar': 3,
      'apr': 4,
      'may': 5,
      'jun': 6,
      'jul': 7,
      'aug': 8,
      'sep': 9,
      'oct': 10,
      'nov': 11,
      'dec': 12,
    };
    final month = months[m.group(2)!.toLowerCase()];
    if (month == null) return null;
    return DateTime(
      int.parse(m.group(3)!),
      month,
      int.parse(m.group(1)!),
      int.parse(m.group(4)!),
      int.parse(m.group(5)!),
      int.tryParse(m.group(6) ?? '') ?? 0,
    );
  }
}
