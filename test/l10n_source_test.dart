import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/dashboard/dashboard_fonts.dart';
import 'package:home_canvas/dashboard/widget_registry.dart';
import 'package:home_canvas/dashboard/widgets/widgets.dart';
import 'package:home_canvas/l10n/l10n.dart';

import 'needs_addons.dart';

/// `l10n/en-GB.arb` is every string the app shows, by key, in British
/// English — the file every language pack translates. It is written from the
/// code, never by hand:
///
///     L10N_WRITE=1 flutter test test/l10n_source_test.dart
///
/// Writing it also marks people's translations of any string whose British
/// English changed as out of date (see [markOutdated]), and lists the keys
/// the AI's packs need translating again.
///
/// Without L10N_WRITE this checks it is up to date, and that every pack in
/// `assets/l10n/` and `assets/l10n/people/` only has keys the source has,
/// with the same placeholders.
void main() {
  setUpAll(registerBuiltInWidgets);

  test('the source pack lists every string in the app', () {
    if (skippedWithoutAddons()) return;
    final source = sourceStrings();
    final file = File('l10n/en-GB.arb');
    final written = const JsonEncoder.withIndent('  ').convert({
      '@@locale': 'en-GB',
      '@@x-source':
          'Written from the code by test/l10n_source_test.dart — '
          'do not edit by hand.',
      ...source,
    });
    if (Platform.environment['L10N_WRITE'] == '1') {
      if (file.existsSync()) {
        final before = L10n.parsePack(file.readAsStringSync());
        final changed = [
          for (final e in source.entries)
            if (before[e.key] case final was? when was != e.value) e.key,
        ];
        if (changed.isNotEmpty) {
          // ignore: avoid_print
          print(
            'British English changed for ${changed.length} strings; the '
            'AI\'s packs need these translated again:\n  '
            '${changed.join('\n  ')}',
          );
        }
        final people = Directory('assets/l10n/people');
        for (final f
            in people.existsSync()
                ? people.listSync().whereType<File>()
                : const <File>[]) {
          if (!f.path.endsWith('.arb')) continue;
          final raw = f.readAsStringSync();
          final marked = markOutdated(raw, before, source);
          if (marked != raw) f.writeAsStringSync(marked);
        }
      }
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('$written\n');
    }
    expect(
      file.existsSync() ? file.readAsStringSync().trim() : '',
      written.trim(),
      reason:
          'l10n/en-GB.arb is out of date. Write it again with '
          'L10N_WRITE=1 flutter test test/l10n_source_test.dart',
    );
  });

  test('a changed British string marks people\'s translation out of date', () {
    const before = {'a.one': 'Settings', 'a.two': 'Close', 'a.three': 'Open'};
    const after = {'a.one': 'Settings and help', 'a.two': 'Close'};
    const pack =
        '{\n'
        '  "@@locale": "fr",\n'
        '  "@@x-translators": ["Camille"],\n'
        '  "a.two": "Fermer",\n'
        '  "a.one": "Réglages"\n'
        '}\n';
    final marked = markOutdated(pack, before, after);
    final json = jsonDecode(marked) as Map;
    expect(json['@a.one'], {'x-outdated': 'Settings'});
    expect(json.containsKey('@a.two'), isFalse);
    expect(json['a.one'], 'Réglages', reason: 'a person\'s words are kept');
    // Headers first, then each string with its note after it, by key.
    expect(json.keys.toList(), [
      '@@locale',
      '@@x-translators',
      'a.one',
      '@a.one',
      'a.two',
    ]);
    final people = PeoplePack.parse(marked);
    expect(people.strings, {'a.two': 'Fermer'});
    expect(people.outdated, {'a.one'});
    // Marked once: the English it was made from is kept, however many
    // times the British changes after.
    final again = markOutdated(marked, after, {
      'a.one': 'Settings, help and more',
      'a.two': 'Close',
    });
    expect((jsonDecode(again) as Map)['@a.one'], {'x-outdated': 'Settings'});
    // Nothing changed, nothing written.
    expect(markOutdated(pack, after, after), pack);
  });

  test('every pack translates keys the app has, placeholders intact', () {
    if (skippedWithoutAddons()) return;
    final source = sourceStrings();
    final people = Directory('assets/l10n/people');
    for (final f in [
      ...Directory('assets/l10n').listSync().whereType<File>(),
      if (people.existsSync()) ...people.listSync().whereType<File>(),
    ]) {
      if (!f.path.endsWith('.arb')) continue;
      final pack = L10n.parsePack(f.readAsStringSync());
      final json = jsonDecode(f.readAsStringSync()) as Map;
      expect(
        json['@@locale'],
        f.uri.pathSegments.last.replaceAll('.arb', ''),
        reason: '${f.path}: "@@locale" must be its language',
      );
      expect(
        kLanguages.any((l) => l.code == json['@@locale']),
        isTrue,
        reason: '${f.path}: its language must be in kLanguages',
      );
      if (!f.path.contains('/people/')) {
        expect(
          json['@@x-ai-created'],
          isNotNull,
          reason: '${f.path} must say whether an AI created it',
        );
      }
      for (final e in pack.entries) {
        expect(
          source,
          contains(e.key),
          reason: '${f.path}: ${e.key} is not in the app',
        );
        final english = source[e.key];
        if (english == null) continue;
        expect(
          placeholders(e.value),
          placeholders(english),
          reason:
              '${f.path}: ${e.key} must keep the placeholders of "$english"',
        );
      }
    }
  });
}

/// People's pack [raw], with every translation whose British English is
/// different in [after] from [before] marked out of date:
/// `"@key": {"x-outdated": "<the British it was translated from>"}`. The
/// panel then shows the AI's translation (or the British) in its place,
/// until a person brings it up to date and takes the mark away. A person's
/// words are never deleted. Returns [raw] itself if nothing changed.
String markOutdated(
  String raw,
  Map<String, String> before,
  Map<String, String> after,
) {
  final json = (jsonDecode(raw) as Map).cast<String, Object?>();
  var changed = false;
  for (final key in json.keys.toList()) {
    if (key.startsWith('@')) continue;
    final was = before[key];
    final now = after[key];
    if (was == null || now == null || was == now) continue;
    if (json.containsKey('@$key')) continue;
    json['@$key'] = {'x-outdated': was};
    changed = true;
  }
  if (!changed) return raw;
  return '${const JsonEncoder.withIndent('  ').convert(peopleOrder(json))}\n';
}

/// A people's pack in the order the tools write it: its headers, then each
/// string by key with its `@key` note after it.
Map<String, Object?> peopleOrder(Map<String, Object?> json) {
  final keys = json.keys.where((k) => !k.startsWith('@')).toList()..sort();
  return {
    for (final e in json.entries)
      if (e.key.startsWith('@@')) e.key: e.value,
    for (final k in keys) ...{
      k: json[k],
      if (json.containsKey('@$k')) '@$k': json['@$k'],
    },
    // A note for a string the pack doesn't have: kept, for the checks to
    // point out.
    for (final e in json.entries)
      if (e.key.startsWith('@') &&
          !e.key.startsWith('@@') &&
          !json.containsKey(e.key.substring(1)))
        e.key: e.value,
  };
}

/// The names in a string's placeholders: {name}, {count, plural, …}.
Set<String> placeholders(String s) => {
  for (final m in RegExp(r'\{\s*(\w+)\s*[,}]').allMatches(s)) m[1]!,
};

Map<String, String> sourceStrings() {
  final out = <String, String>{};
  void add(String key, String english, String where) {
    final had = out[key];
    if (had != null && had != english) {
      fail('$key is "$had" in one place and "$english" in $where');
    }
    out[key] = english;
  }

  // Widgets' names, descriptions and settings, and the palette's groups.
  for (final t in WidgetRegistry.all) {
    for (final (key, english) in t.texts()) {
      add(key, english, 'widget ${t.type}');
    }
  }
  for (final f in kDashboardFonts) {
    for (final (key, english) in f.texts()) {
      add(key, english, 'font ${f.family}');
    }
  }
  for (final c in [...WidgetCategory.order, WidgetCategory.themes]) {
    add('category.${c.toLowerCase()}', c, 'WidgetCategory');
  }

  // tr('key', 'British', …) in the Dart code, with adjacent literals joined.
  final call = RegExp(
    r"""\btr\(\s*'([\w.\-]+)'\s*,\s*((?:(?:'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")\s*)+)""",
  );
  final literal = RegExp(
    r"'((?:[^'\\]|\\.)*)'"
    '|'
    r'"((?:[^"\\]|\\.)*)"',
  );
  for (final f in Directory(
    'lib',
  ).listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.dart')) continue;
    // Comments explain tr() with examples; they are not strings to show.
    final code = f
        .readAsLinesSync()
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');
    for (final m in call.allMatches(code)) {
      final english = literal
          .allMatches(m[2]!)
          .map((l) => _unescape(l[1] ?? l[2]!))
          .join();
      add(m[1]!, english, f.path);
    }
  }

  // The web pages, and the script they share for signing in:
  // data-t="key">British< and t("key", "British").
  final marked = RegExp(r'<\w[^<>]*\sdata-t="([\w.\-]+)"[^<>]*>([^<]*)<');
  // In either quote: t("key", "British") or t('key', 'British').
  final scripted = RegExp(
    r'''\bt\(\s*(["'])([\w.\-]+)\1\s*,\s*(["'])((?:(?!\3)[^\\]|\\.)*)\3''',
  );
  for (final f in Directory('assets/dashboard').listSync().whereType<File>()) {
    if (!f.path.endsWith('.html') && !f.path.endsWith('.js')) continue;
    final html = f.readAsStringSync();
    for (final m in marked.allMatches(html)) {
      add(m[1]!, m[2]!.replaceAll(RegExp(r'\s+'), ' ').trim(), f.path);
    }
    // Sentences with markup: data-t-html="key" on an element, its inner HTML
    // the British text, spaces run together as a browser shows them.
    final withMarkup = RegExp(
      r'<(\w+)\b[^<>]*\sdata-t-html="([\w.\-]+)"[^<>]*>(.*?)</\1>',
      dotAll: true,
    );
    for (final m in withMarkup.allMatches(html)) {
      add(m[2]!, m[3]!.replaceAll(RegExp(r'\s+'), ' ').trim(), f.path);
    }
    // Words in attributes: data-t-placeholder="key" beside placeholder="…",
    // and the same for title and aria-label.
    for (final tag in RegExp(r'<\w[^<>]*>').allMatches(html)) {
      final t = tag[0]!;
      for (final (marker, attr) in [
        ('data-t-placeholder', 'placeholder'),
        ('data-t-title', 'title'),
        ('data-t-aria', 'aria-label'),
      ]) {
        final key = RegExp('$marker="([\\w.\\-]+)"').firstMatch(t);
        final english = RegExp('\\s$attr="([^"]*)"').firstMatch(t);
        if (key != null && english != null) add(key[1]!, english[1]!, f.path);
      }
    }
    for (final m in scripted.allMatches(html)) {
      add(m[2]!, _unescape(m[4]!), f.path);
    }
  }
  return Map.fromEntries(
    out.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
  );
}

String _unescape(String s) => s
    .replaceAll(r"\'", "'")
    .replaceAll(r'\"', '"')
    .replaceAll(r'\n', '\n')
    .replaceAll(r'\$', r'$')
    .replaceAll(r'\\', r'\');
