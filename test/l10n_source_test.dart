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
/// Writing it also brings people's packs into step (see [updatePeoplePack]):
/// translations of any string whose British English changed are marked out
/// of date, and strings the app no longer has go. It lists the keys the
/// AI's packs need translating again.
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
          final updated = updatePeoplePack(raw, before, source);
          if (updated != raw) f.writeAsStringSync(updated);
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
    final marked = updatePeoplePack(pack, before, after);
    final json = jsonDecode(marked) as Map;
    expect(json['@a.one'], {
      'x-outdated': 'Settings',
      'x-outdated-translation': 'Réglages',
    });
    expect(json.containsKey('@a.two'), isFalse);
    expect(json['a.one'], 'Réglages', reason: 'a person\'s words are kept');
    // The file's own order, as Weblate keeps it, each mark after its string.
    expect(json.keys.toList(), [
      '@@locale',
      '@@x-translators',
      'a.two',
      'a.one',
      '@a.one',
    ]);
    final people = PeoplePack.parse(marked);
    expect(people.strings, {'a.two': 'Fermer'});
    expect(people.outdated, {'a.one'});
    // Marked once: the English it was made from is kept, however many
    // times the British changes after.
    final later = {'a.one': 'Settings, help and more', 'a.two': 'Close'};
    final again = updatePeoplePack(marked, after, later);
    expect((jsonDecode(again) as Map)['@a.one'], {
      'x-outdated': 'Settings',
      'x-outdated-translation': 'Réglages',
    });
    // Nothing changed, nothing written.
    expect(updatePeoplePack(pack, after, after), pack);
  });

  test('changing the words brings a string up to date, mark or no mark', () {
    const after = {'a.one': 'Settings and help', 'a.two': 'Close'};
    // As Weblate writes it: the words changed, the mark left behind.
    const edited =
        '{\n'
        '  "@@locale": "fr",\n'
        '  "a.one": "Réglages et aide",\n'
        '  "@a.one": {\n'
        '    "x-outdated": "Settings",\n'
        '    "x-outdated-translation": "Réglages"\n'
        '  },\n'
        '  "a.two": ""\n'
        '}\n';
    final people = PeoplePack.parse(edited);
    expect(people.strings, {'a.one': 'Réglages et aide'});
    expect(people.outdated, isEmpty);
    // A blank string is one nobody has translated.
    expect(L10n.parsePack(edited).containsKey('a.two'), isFalse);
    // A mark made by hand, with no translation recorded, counts until it
    // is deleted.
    expect(
      PeoplePack.isOutdated({'x-outdated': 'Settings'}, 'Réglages et aide'),
      isTrue,
    );

    // The tooling tidies the mark away the next time it runs.
    final tidied = jsonDecode(updatePeoplePack(edited, after, after)) as Map;
    expect(tidied.keys.toList(), ['@@locale', 'a.one', 'a.two']);
    // And if the British changes again, the new words are marked.
    final moved = updatePeoplePack(edited, after, {
      'a.one': 'Settings, help and more',
      'a.two': 'Close',
    });
    expect((jsonDecode(moved) as Map)['@a.one'], {
      'x-outdated': 'Settings and help',
      'x-outdated-translation': 'Réglages et aide',
    });
  });

  test('a string the app no longer has goes from people\'s pack', () {
    const pack =
        '{\n'
        '  "@@locale": "fr",\n'
        '  "a.one": "Réglages",\n'
        '  "a.two": "Fermer",\n'
        '  "@a.two": {\n'
        '    "x-outdated": "Shut",\n'
        '    "x-outdated-translation": "Fermer"\n'
        '  },\n'
        '  "a.typo": "Ouvrir"\n'
        '}\n';
    final updated = updatePeoplePack(
      pack,
      {'a.one': 'Settings', 'a.two': 'Close'},
      {'a.one': 'Settings'},
    );
    // Gone with its mark; a key that never was the app's stays, for the
    // checks to point out.
    expect((jsonDecode(updated) as Map).keys.toList(), [
      '@@locale',
      'a.one',
      'a.typo',
    ]);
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

/// People's pack [raw], brought into step with British English that was
/// [before] and is now [after]:
///
/// - a translation whose British changed is marked out of date, with the
///   British it was translated from and the translation as it is:
///   `"@key": {"x-outdated": "…", "x-outdated-translation": "…"}`. The panel
///   then shows the AI's translation (or the British) in its place, until a
///   person changes the words, or decides they're still right and deletes
///   the mark. A person's words are never deleted;
/// - a mark that no longer counts, because the words have changed since
///   (see [PeoplePack.isOutdated]), is taken away;
/// - a string the app no longer has goes, with its mark.
///
/// The file keeps its order, each mark straight after its string, which is
/// how Weblate writes it too. Returns [raw] itself if nothing changed.
String updatePeoplePack(
  String raw,
  Map<String, String> before,
  Map<String, String> after,
) {
  final json = (jsonDecode(raw) as Map).cast<String, Object?>();
  final out = <String, Object?>{};
  var changed = false;
  for (final MapEntry(:key, :value) in json.entries) {
    if (key.startsWith('@@')) {
      out[key] = value;
      continue;
    }
    if (key.startsWith('@')) {
      // A mark goes with its string, below. One for no string stays where
      // it is, for the checks to point out.
      if (!json.containsKey(key.substring(1))) out[key] = value;
      continue;
    }
    if (before.containsKey(key) && !after.containsKey(key)) {
      changed = true;
      continue;
    }
    var note = json['@$key'];
    if (value is String && value.trim().isNotEmpty) {
      final current = PeoplePack.isOutdated(note, value);
      if (!current && note is Map && note.containsKey('x-outdated')) {
        final rest = {...note}
          ..remove('x-outdated')
          ..remove('x-outdated-translation');
        note = rest.isEmpty ? null : rest;
        changed = true;
      }
      final was = before[key];
      final now = after[key];
      if (!current && was != null && now != null && was != now) {
        note = {'x-outdated': was, 'x-outdated-translation': value};
        changed = true;
      }
    }
    out[key] = value;
    if (note != null) out['@$key'] = note;
  }
  if (!changed) return raw;
  return '${const JsonEncoder.withIndent('  ').convert(out)}\n';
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
