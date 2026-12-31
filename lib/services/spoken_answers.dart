import '../dashboard/dashboard_model.dart';
import '../dashboard/day_brief.dart';
import '../l10n/dates.dart';
import '../l10n/l10n.dart';
import 'feed_service.dart';
import 'news_mix.dart';
import 'weather_service.dart';

/// What the panel says when asked for the weather, the temperature or the
/// headlines: "hey canvas, what's the weather tomorrow?". Words only — the
/// voice is the reader's.

/// The weather [day] days from now: 0 for the rest of today. Null for a day
/// the forecast doesn't reach.
String? sayWeatherFor(Weather w, DateTime now, {int day = 0}) {
  if (day == 0) return DayBrief.sayWeather(w, now);
  final date = DateTime(now.year, now.month, now.day + day);
  for (final d in w.daily) {
    if (d.date.year != date.year ||
        d.date.month != date.month ||
        d.date.day != date.day) {
      continue;
    }
    return [
      tr('spoken.dayWeather', '{day}: {sky}.', {
        'day': day == 1 ? tr('spoken.tomorrow', 'Tomorrow') : weekdayName(date),
        'sky': d.description.toLowerCase(),
      }),
      tr('brief.say.highLow', 'A high of {high}, and a low of {low}.', {
        'high': d.tempMax.round(),
        'low': d.tempMin.round(),
      }),
      tr('spoken.rainChance', 'The chance of rain is {chance} percent.', {
        'chance': d.precipitationChance,
      }),
    ].join(' ');
  }
  return null;
}

/// How warm it is outside, and [indoorC] inside where there is a sensor.
String sayTemperature(Weather w, {double? indoorC}) {
  final now = w.temperature.round();
  final feels = w.feelsLike.round();
  final fahrenheit = w.unit.contains('F');
  return [
    tr('spoken.outside', 'It’s {temp} {unit} outside.', {
      'temp': now,
      'unit': DayBrief.saidUnit(w),
    }),
    // A degree either way is not worth the breath.
    if ((feels - now).abs() > 1)
      tr('spoken.feelsLike', 'It feels like {temp}.', {'temp': feels}),
    if (indoorC != null)
      tr('spoken.inside', 'Inside, it’s {temp}.', {
        'temp': (fahrenheit ? indoorC * 9 / 5 + 32 : indoorC).round(),
      }),
  ].join(' ');
}

/// Whose headlines are read on a dashboard with no News tile. Asked for them
/// only when somebody asks the panel.
const defaultNews = NewsSource(
  url: 'https://feeds.bbci.co.uk/news/rss.xml',
  name: 'BBC News',
);

/// The feeds of every News tile among [widgets] — those under the topic
/// [about], when it names one — each once, and whether its tile leaves out
/// promotions.
List<({NewsSource source, bool hidePromos})> newsFeeds(
  Iterable<DashboardWidgetConfig> widgets, {
  String about = '',
}) {
  final seen = <String>{};
  return [
    for (final w in widgets)
      if (w.type == 'news')
        for (final s in NewsSource.listedIn(w.options))
          if (about.isEmpty || s.topic.toLowerCase() == about.toLowerCase())
            if (seen.add('${s.url} ${s.only}'))
              (source: s, hidePromos: w.options['hidePromotions'] != false),
  ];
}

/// The top [count] headlines from [feeds], best first, as the News tile ranks
/// them, with a story several of them tell said once.
List<String> topHeadlines(
  List<({NewsSource source, bool hidePromos})> feeds,
  List<FeedItem> Function(String url) itemsOf, {
  int count = 5,
  DateTime? now,
}) {
  final from = Map<FeedItem, String>.identity();
  final lists = [
    for (final f in feeds)
      [
        for (final item in itemsOf(f.source.url))
          if ((!f.hidePromos || !isPromotional(item)) && f.source.keeps(item))
            item,
      ],
  ];
  for (final (i, list) in lists.indexed) {
    for (final item in list) {
      from.putIfAbsent(item, () => feeds[i].source.url);
    }
  }
  final stories = lists.length == 1
      // One feed keeps the order its publisher chose.
      ? [for (final item in lists.single) NewsStory(item)]
      : sameStories(
          FeedService.mix(
            lists,
            max: lists.fold(0, (n, l) => n + l.length),
            now: now,
          ),
          sourceOf: (item) => from[item],
        );
  return [
    for (final s in stories.take(count))
      // A full stop, so each is said as a sentence of its own.
      s.item.title.trim().replaceFirst(RegExp(r'[.\s]*$'), '') +
          (RegExp(r'[?!…][.\s]*$').hasMatch(s.item.title.trim()) ? '' : '.'),
  ];
}
