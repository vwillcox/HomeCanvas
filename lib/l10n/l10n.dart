import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';

/// A language the panel can be shown in.
@immutable
class Language {
  const Language(this.code, this.name, this.english, {this.variant = false});

  /// "en-GB", "fr" — also the name of its packs, `assets/l10n/<code>.arb`
  /// and `assets/l10n/people/<code>.arb`.
  final String code;

  /// What it calls itself: "Français".
  final String name;

  /// What it is called in English: "French".
  final String english;

  /// A form of British English, like American English: its pack holds only
  /// what differs, and a string it lacks is already right.
  final bool variant;

  /// For Flutter's own widgets and for plural rules: "en_GB", "nb".
  String get intlCode => code.replaceAll('-', '_');

  Locale get locale {
    final parts = code.split('-');
    return parts.length > 1 ? Locale(parts[0], parts[1]) : Locale(parts[0]);
  }

  Map<String, dynamic> toJson() => {
    'code': code,
    'name': name,
    'english': english,
  };
}

/// Every language on offer. British English is the one the app is written
/// in; every other is translated over it. Whether that was done by AI or by
/// people is in its packs, not here: see [PackStatus].
///
/// A new language is a line here and a pack: see TRANSLATING.md.
const kLanguages = [
  Language('en-GB', 'English (UK)', 'English (UK)'),
  Language('en-US', 'English (US)', 'English (US)', variant: true),
  Language('fr', 'Français', 'French'),
  Language('de', 'Deutsch', 'German'),
  Language('es', 'Español', 'Spanish'),
  Language('it', 'Italiano', 'Italian'),
  Language('nl', 'Nederlands', 'Dutch'),
  Language('pt', 'Português', 'Portuguese'),
  Language('pl', 'Polski', 'Polish'),
  Language('sv', 'Svenska', 'Swedish'),
  Language('nb', 'Norsk bokmål', 'Norwegian'),
  Language('da', 'Dansk', 'Danish'),
  Language('cy', 'Cymraeg', 'Welsh'),
  Language('ga', 'Gaeilge', 'Irish'),
];

const kSourceLanguage = 'en-GB';

/// Where a language's words come from, read from its packs.
@immutable
class PackStatus {
  const PackStatus({
    this.total = 0,
    this.byPeople = 0,
    this.byAi = 0,
    this.outdated = 0,
    this.translators = const [],
    this.variant = false,
  });

  /// British English, and the status of a language whose packs can't be
  /// read: nothing to say about it.
  static const source = PackStatus(variant: true);

  /// Works it out from the British [source] keys, the AI's pack and
  /// people's (only their translations still up to date).
  factory PackStatus.measure({
    required Set<String> source,
    required Map<String, String> ai,
    required PeoplePack people,
    bool variant = false,
  }) {
    final known = source.isNotEmpty
        ? source
        : {...ai.keys, ...people.strings.keys};
    final byPeople = people.strings.keys.where(known.contains).length;
    final byAi = ai.keys
        .where((k) => known.contains(k) && !people.strings.containsKey(k))
        .length;
    return PackStatus(
      total: known.length,
      byPeople: byPeople,
      byAi: byAi,
      outdated: people.outdated.where(known.contains).length,
      translators: people.translators,
      variant: variant,
    );
  }

  /// Strings in the app.
  final int total;

  /// Shown in a person's words: translated or checked by someone, against
  /// the British English as it is now.
  final int byPeople;

  /// Shown in the AI's words: nobody has checked them yet.
  final int byAi;

  /// People's translations of British English that has changed since. The
  /// AI's (or the British) is shown instead until someone looks again.
  final int outdated;

  /// Who translated or checked it, as they asked to be credited.
  final List<String> translators;

  /// Nothing can be missing: British English itself, or a form of it.
  final bool variant;

  /// Strings shown in British English because nobody has translated them.
  int get missing => variant ? 0 : math.max(0, total - byPeople - byAi);

  /// Of what is translated, how much a person has checked: 1–99 for some
  /// but not all, so neither 0 nor 100 is ever rounded to.
  int get checkedPercent => _percent(byPeople, byPeople + byAi);

  /// Of every string, how much is translated at all.
  int get translatedPercent =>
      _percent(byPeople + byAi, byPeople + byAi + missing);

  static int _percent(int part, int whole) {
    if (whole <= 0 || part >= whole) return 100;
    if (part <= 0) return 0;
    return (part * 100 ~/ whole).clamp(1, 99);
  }

  /// Beside the language's name wherever one is chosen: "AI-created",
  /// "AI · 40% checked", "60% translated", or nothing once people have
  /// written all of it.
  String? get badge {
    if (byAi > 0) {
      return byPeople == 0
          ? tr('settings.language.aiCreated', 'AI-created')
          : tr('settings.language.aiPartChecked', 'AI · {percent}% checked', {
              'percent': checkedPercent,
            });
    }
    if (missing > 0) {
      return tr('settings.language.partTranslated', '{percent}% translated', {
        'percent': translatedPercent,
      });
    }
    return null;
  }

  /// Under Language in Settings: [name], and who wrote it if not people.
  String describe(String name) {
    if (byAi > 0) {
      return byPeople == 0
          ? tr(
              'settings.language.aiSubtitle',
              '{name} — translated by AI and not yet checked by a person',
              {'name': name},
            )
          : tr(
              'settings.language.partCheckedSubtitle',
              '{name} — translated by AI, {percent}% checked by people so far',
              {'name': name, 'percent': checkedPercent},
            );
    }
    if (missing > 0) {
      return tr(
        'settings.language.partTranslatedSubtitle',
        '{name} — {percent}% translated so far; the rest is in British English',
        {'name': name, 'percent': translatedPercent},
      );
    }
    return name;
  }

  /// Under the editor's language list, or null for nothing to say.
  String? get note {
    if (byAi > 0) {
      return byPeople == 0
          ? tr(
              'web.editor.aiNote',
              'Translated by AI and not yet checked by a person, so some '
                  'wording may be off.',
            )
          : tr(
              'settings.language.partCheckedNote',
              'Translated by AI, and {percent}% checked by people so far, so '
                  'some wording may be off.',
              {'percent': checkedPercent},
            );
    }
    if (missing > 0) {
      return tr(
        'settings.language.partTranslatedNote',
        '{percent}% translated so far: the rest is in British English.',
        {'percent': translatedPercent},
      );
    }
    return null;
  }
}

/// A language's pack of people's translations, `assets/l10n/people/<code>.arb`:
/// the strings someone has translated or checked, which win over the AI's.
@immutable
class PeoplePack {
  const PeoplePack({
    this.strings = const {},
    this.outdated = const {},
    this.translators = const [],
  });

  static const empty = PeoplePack();

  /// Up to date: written against the British English as it is now.
  final Map<String, String> strings;

  /// Keys whose British English changed after they were translated, marked
  /// with the British they were translated from and the translation then:
  ///
  ///     "@key": {"x-outdated": "…", "x-outdated-translation": "…"}
  ///
  /// Left out of [strings] until someone brings them up to date: see
  /// [isOutdated].
  final Set<String> outdated;

  /// `@@x-translators`: who to thank.
  final List<String> translators;

  static PeoplePack parse(String raw) {
    final json = jsonDecode(raw);
    if (json is! Map) return empty;
    final written = L10n.parsePack(raw);
    final outdated = {
      for (final e in written.entries)
        if (isOutdated(json['@${e.key}'], e.value)) e.key,
    };
    final names = json['@@x-translators'];
    return PeoplePack(
      strings: {
        for (final e in written.entries)
          if (!outdated.contains(e.key)) e.key: e.value,
      },
      outdated: outdated,
      translators: [
        if (names is List)
          for (final n in names)
            if (n is String && n.trim().isNotEmpty) n.trim(),
      ],
    );
  }

  /// Whether [note], a string's `@key` entry, still marks [text] out of
  /// date. It does while [text] is the translation the mark recorded, so
  /// changing the words brings a string up to date even where the mark
  /// stays behind, as it does in Weblate; and while a mark records no
  /// translation, as one made by hand may not, until it is deleted.
  static bool isOutdated(Object? note, String text) {
    if (note is! Map || !note.containsKey('x-outdated')) return false;
    final then = note['x-outdated-translation'];
    return then is! String || then == text;
  }
}

/// The words the panel shows, in the language chosen for it.
///
/// Every string is written in the code in British English, with a key:
/// `tr('settings.title', 'Settings')`. Each language has up to two packs of
/// the same keys: the AI's, `assets/l10n/<code>.arb`, and people's,
/// `assets/l10n/people/<code>.arb`, which wins string by string. Anything
/// neither has falls back to the British text, so a half-finished
/// translation shows English rather than blanks.
///
/// Strings may carry ICU-style placeholders — `{name}` — and plurals:
/// `{count, plural, one{# share} other{# shares}}`, with each language's own
/// plural forms (Polish has "few" and "many", Welsh and Irish more).
class L10n extends ChangeNotifier {
  L10n._();

  /// The one the whole app reads through [tr].
  static final L10n instance = L10n._();

  Language _language = kLanguages.first;
  Map<String, String> _strings = const {};
  PackStatus _status = PackStatus.source;

  Language get language => _language;
  String get code => _language.code;

  /// Who wrote the words of the current language.
  PackStatus get status => _status;

  /// Every translated string in the current language, by key — for the
  /// browser editor, which translates itself from the same packs.
  Map<String, String> get strings => _strings;

  /// Switches to [code], or to British English if there is no such pack.
  Future<void> use(String code, {AssetBundle? bundle}) async {
    final language = kLanguages.firstWhere(
      (l) => l.code == code,
      orElse: () => kLanguages.first,
    );
    final packs = await _read(language, bundle ?? rootBundle);
    _language = language;
    _strings = {...packs.ai, ...packs.people.strings};
    _status = packs.status;
    notifyListeners();
  }

  Map<String, PackStatus>? _statuses;

  /// The status of every language, for a list to choose from. Read once:
  /// the packs are part of the app and don't change while it runs.
  Future<Map<String, PackStatus>> statuses({AssetBundle? bundle}) async {
    if (bundle == null && _statuses != null) return _statuses!;
    final out = <String, PackStatus>{
      for (final l in kLanguages)
        l.code: (await _read(l, bundle ?? rootBundle)).status,
    };
    if (bundle == null) _statuses = out;
    return out;
  }

  Set<String>? _sourceKeys;

  /// [language]'s two packs, and what they add up to. A pack that isn't
  /// there is simply empty.
  Future<({Map<String, String> ai, PeoplePack people, PackStatus status})>
  _read(Language language, AssetBundle bundle) async {
    if (language.code == kSourceLanguage) {
      return (
        ai: const <String, String>{},
        people: PeoplePack.empty,
        status: PackStatus.source,
      );
    }
    Future<String?> load(String path) async {
      try {
        return await bundle.loadString(path, cache: false);
      } catch (_) {
        return null;
      }
    }

    final aiRaw = await load('assets/l10n/${language.code}.arb');
    final peopleRaw = await load('assets/l10n/people/${language.code}.arb');
    if (aiRaw == null && peopleRaw == null) {
      debugPrint('L10n: no pack for ${language.code}');
    }
    final ai = aiRaw == null ? const <String, String>{} : parsePack(aiRaw);
    var people = PeoplePack.empty;
    try {
      if (peopleRaw != null) people = PeoplePack.parse(peopleRaw);
    } catch (e) {
      debugPrint('L10n: people\'s pack for ${language.code} unreadable: $e');
    }
    // The British source, for how many strings there are in all. A bundle
    // made for a test may not have it: the packs' own keys stand in.
    var source = bundle == rootBundle ? _sourceKeys : null;
    if (source == null) {
      final raw = await load('l10n/en-GB.arb');
      source = raw == null ? const <String>{} : parsePack(raw).keys.toSet();
      if (bundle == rootBundle) _sourceKeys = source;
    }
    return (
      ai: ai,
      people: people,
      status: PackStatus.measure(
        source: source,
        ai: ai,
        people: people,
        variant: language.variant,
      ),
    );
  }

  /// Uses [strings] as the pack for [code] — for tests.
  @visibleForTesting
  void debugUse(
    String code,
    Map<String, String> strings, {
    PackStatus status = PackStatus.source,
  }) {
    _language = kLanguages.firstWhere(
      (l) => l.code == code,
      orElse: () => Language(code, code, code),
    );
    _strings = strings;
    _status = status;
    notifyListeners();
  }

  /// [english] in the current language, by [key], with [args] filled in.
  String t(
    String key,
    String english, [
    Map<String, Object?> args = const {},
  ]) => format(_strings[key] ?? english, args, locale: _language.intlCode);

  /// The translation of [key], or null where the pack has none — for text
  /// whose British original lives somewhere else, like a widget's settings.
  String? lookup(String key) => _strings[key];

  /// The strings of an ARB pack: every key not starting with "@", but not
  /// a blank one, which means "not translated" (Weblate writes `""` for a
  /// string someone has cleared).
  static Map<String, String> parsePack(String raw) {
    final json = jsonDecode(raw);
    if (json is! Map) return const {};
    return {
      for (final e in json.entries)
        if (e.key case final String key when !key.startsWith('@'))
          if (e.value case final String text when text.trim().isNotEmpty)
            key: text,
    };
  }
}

/// [english], translated by [key] into the panel's language.
String tr(String key, String english, [Map<String, Object?> args = const {}]) =>
    L10n.instance.t(key, english, args);

/// Fills in an ICU-style [pattern]: `{name}` from [args], and
/// `{n, plural, =0{…} one{…} few{…} other{…}}` by [locale]'s plural rules,
/// with `#` inside standing for the number. Anything it can't make sense of
/// is left as written rather than thrown.
String format(
  String pattern,
  Map<String, Object?> args, {
  String locale = 'en_GB',
}) {
  if (!pattern.contains('{')) return pattern;
  final out = StringBuffer();
  var i = 0;
  while (i < pattern.length) {
    final open = pattern.indexOf('{', i);
    if (open < 0) {
      out.write(pattern.substring(i));
      break;
    }
    out.write(pattern.substring(i, open));
    final close = _matching(pattern, open);
    if (close < 0) {
      out.write(pattern.substring(open));
      break;
    }
    out.write(_argument(pattern.substring(open + 1, close), args, locale));
    i = close + 1;
  }
  return out.toString();
}

/// The index of the brace closing the one at [open], or -1.
int _matching(String s, int open) {
  var depth = 0;
  for (var i = open; i < s.length; i++) {
    if (s[i] == '{') depth++;
    if (s[i] == '}' && --depth == 0) return i;
  }
  return -1;
}

String _argument(String body, Map<String, Object?> args, String locale) {
  final comma = body.indexOf(',');
  if (comma < 0) {
    final name = body.trim();
    return args.containsKey(name) ? '${args[name]}' : '{$body}';
  }
  final name = body.substring(0, comma).trim();
  final rest = body.substring(comma + 1);
  final comma2 = rest.indexOf(',');
  if (comma2 < 0) return '{$body}';
  final kind = rest.substring(0, comma2).trim();
  final cases = _cases(rest.substring(comma2 + 1));
  final value = args[name];

  String pick(String? chosen) =>
      format(chosen ?? cases['other'] ?? '', args, locale: locale);

  if (kind == 'plural') {
    final n = value is num ? value : num.tryParse('$value');
    if (n == null) return pick(null);
    final exact =
        cases['=${n is int || n == n.roundToDouble() ? n.round() : n}'];
    final chosen =
        exact ??
        Intl.pluralLogic<String?>(
          n,
          locale: locale,
          zero: cases['zero'],
          one: cases['one'],
          two: cases['two'],
          few: cases['few'],
          many: cases['many'],
          other: cases['other'],
        );
    // In the language's own style: 5,881 in English, 5.881 in German.
    String shown;
    try {
      shown = NumberFormat.decimalPattern(locale).format(n);
    } catch (_) {
      shown = n == n.roundToDouble() ? '${n.round()}' : '$n';
    }
    return pick(chosen).replaceAll('#', shown);
  }
  if (kind == 'select') return pick(cases['$value']);
  return '{$body}';
}

/// "one{# share} other{# shares}" → {one: "# share", other: "# shares"}.
Map<String, String> _cases(String s) {
  final out = <String, String>{};
  var i = 0;
  while (i < s.length) {
    final open = s.indexOf('{', i);
    if (open < 0) break;
    final close = _matching(s, open);
    if (close < 0) break;
    out[s.substring(i, open).trim()] = s.substring(open + 1, close);
    i = close + 1;
  }
  return out;
}

/// Asks every widget on screen to build again — after the language changes,
/// so text read through [tr] is read afresh. Nothing is remounted: screens
/// stay open and state is kept.
void rebuildEverything() {
  void mark(Element e) {
    e.markNeedsBuild();
    e.visitChildren(mark);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(mark);
}

/// The locale for Flutter's own widgets: [code]'s if Flutter translates
/// them, and British English if not.
Locale materialLocale(String code) {
  final language = kLanguages.firstWhere(
    (l) => l.code == code,
    orElse: () => kLanguages.first,
  );
  return GlobalMaterialLocalizations.delegate.isSupported(language.locale)
      ? language.locale
      : kLanguages.first.locale;
}
