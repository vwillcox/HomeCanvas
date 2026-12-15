import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/dashboard/widget_registry.dart';
import 'package:home_canvas/dashboard/widgets/widgets.dart';
import 'package:home_canvas/l10n/l10n.dart';

import 'needs_addons.dart';

void main() {
  tearDown(() => L10n.instance.debugUse('en-GB', const {}));

  test('placeholders and plurals, by each language\'s rules', () {
    expect(format('Hello {name}', {'name': 'Vince'}), 'Hello Vince');
    expect(format('Left {missing}', {}), 'Left {missing}');

    const shares = '{n, plural, =0{none} one{# share} other{# shares}}';
    expect(format(shares, {'n': 0}), 'none');
    expect(format(shares, {'n': 1}), '1 share');
    expect(format(shares, {'n': 12}), '12 shares');

    // Polish: one, few (2–4, 22–24…), many.
    const akcje =
        '{n, plural, one{# akcja} few{# akcje} many{# akcji} other{# akcji}}';
    expect(format(akcje, {'n': 1}, locale: 'pl'), '1 akcja');
    expect(format(akcje, {'n': 3}, locale: 'pl'), '3 akcje');
    expect(format(akcje, {'n': 5}, locale: 'pl'), '5 akcji');
    expect(format(akcje, {'n': 22}, locale: 'pl'), '22 akcje');

    // Welsh has a form for two.
    const cy =
        '{n, plural, zero{dim} one{un} two{dau} few{tri} many{chwech} other{#}}';
    expect(format(cy, {'n': 2}, locale: 'cy'), 'dau');
    expect(format(cy, {'n': 6}, locale: 'cy'), 'chwech');
  });

  test('a pack translates what it has and leaves the rest in British', () {
    L10n.instance.debugUse('fr', {'settings.language.title': 'Langue'});
    expect(tr('settings.language.title', 'Language'), 'Langue');
    expect(
      tr('settings.language.choose', 'Choose a language'),
      'Choose a language',
    );
  });

  test('widget settings reach the editor translated by key', () {
    if (skippedWithoutAddons()) return;
    registerBuiltInWidgets();
    L10n.instance.debugUse('fr', {
      'widget.news.name': 'Actualités',
      'widget.news.option.sources.label': 'Flux',
      'widget.news.option.layout.choice.tabs': 'Un onglet par flux',
      'category.news & reference': 'Actualités et références',
    });
    final json = WidgetRegistry.find('news')!.toJson();
    expect(json['name'], 'Actualités');
    expect(json['categoryName'], 'Actualités et références');
    final options = <String, Map>{
      for (final o in (json['options'] as List).cast<Map>()) '${o['key']}': o,
    };
    expect(options['sources']!['label'], 'Flux');
    // Untranslated text stays as written.
    expect(options['sources']!['addLabel'], 'Add a feed');
    expect(
      (options['layout']!['choices'] as Map)['tabs'],
      'Un onglet par flux',
    );
  });

  test(
    'a pack is loaded from assets, or British English if there is none',
    () async {
      final bundle = _Bundle({
        'assets/l10n/de.arb':
            '{"@@locale": "de", "@@x-ai-created": true, "a.b": "Hallo"}',
      });
      await L10n.instance.use('de', bundle: bundle);
      expect(L10n.instance.code, 'de');
      expect(L10n.instance.status.byAi, 1);
      expect(L10n.instance.status.badge, 'AI-created');
      expect(tr('a.b', 'Hello'), 'Hallo');

      await L10n.instance.use('xx', bundle: bundle);
      expect(L10n.instance.code, 'en-GB');
      expect(L10n.instance.status.badge, isNull);
      expect(tr('a.b', 'Hello'), 'Hello');
    },
  );

  test('people\'s translations win over the AI\'s, string by string', () async {
    final bundle = _Bundle({
      'l10n/en-GB.arb':
          '{"@@locale": "en-GB", "a.one": "One", "a.two": "Two", '
          '"a.three": "Three", "a.four": "Four"}',
      'assets/l10n/fr.arb':
          '{"@@locale": "fr", "@@x-ai-created": true, "a.one": "Un (IA)", '
          '"a.two": "Deux (IA)", "a.three": "Trois (IA)", '
          '"a.four": "Quatre (IA)"}',
      'assets/l10n/people/fr.arb':
          '{"@@locale": "fr", "@@x-translators": ["Camille (@camille)"], '
          '"a.one": "Un", "a.three": "Trois", '
          '"@a.three": {"x-outdated": "Three things", '
          '"x-outdated-translation": "Trois"}, "a.four": "", '
          '"a.gone": "Parti"}',
    });
    await L10n.instance.use('fr', bundle: bundle);
    expect(tr('a.one', 'One'), 'Un');
    expect(tr('a.two', 'Two'), 'Deux (IA)');
    // Out of date: the AI's, translated from the British as it is now.
    expect(tr('a.three', 'Three'), 'Trois (IA)');
    // Blank: nobody has translated it.
    expect(tr('a.four', 'Four'), 'Quatre (IA)');

    final status = L10n.instance.status;
    expect(status.total, 4);
    expect(status.byPeople, 1, reason: 'a.gone is not in the app');
    expect(status.byAi, 3);
    expect(status.outdated, 1);
    expect(status.translators, ['Camille (@camille)']);
    expect(status.checkedPercent, 25);
    expect(status.badge, 'AI · 25% checked');
    expect(
      status.describe('Français'),
      'Français — translated by AI, 25% checked by people so far',
    );
  });

  test('what the language list says, by who wrote the words', () {
    // All the AI's.
    var s = const PackStatus(total: 100, byAi: 100);
    expect(s.badge, 'AI-created');
    expect(s.note, startsWith('Translated by AI and not yet checked'));
    // Some checked; never rounded to 0% or 100% while it isn't.
    s = const PackStatus(total: 1000, byPeople: 1, byAi: 999);
    expect(s.badge, 'AI · 1% checked');
    s = const PackStatus(total: 1000, byPeople: 999, byAi: 1);
    expect(s.badge, 'AI · 99% checked');
    // All people's: nothing to say.
    s = const PackStatus(total: 100, byPeople: 100);
    expect(s.badge, isNull);
    expect(s.note, isNull);
    expect(s.describe('Cymraeg'), 'Cymraeg');
    // People's, unfinished, with no AI's under it: the rest is British.
    s = const PackStatus(total: 100, byPeople: 60);
    expect(s.badge, '60% translated');
    expect(
      s.describe('Íslenska'),
      'Íslenska — 60% translated so far; the rest is in British English',
    );
    // US English only holds what differs: nothing is ever missing.
    s = const PackStatus(total: 2000, byPeople: 44, variant: true);
    expect(s.badge, isNull);
    s = const PackStatus(total: 2000, byAi: 44, variant: true);
    expect(s.badge, 'AI-created');
  });

  test('every language is offered by its own name, once', () {
    expect(kLanguages.first.code, kSourceLanguage);
    expect({for (final l in kLanguages) l.code}, hasLength(kLanguages.length));
    expect(kLanguages.where((l) => l.variant).map((l) => l.code), ['en-US']);
  });

  test('every language bundled has a pack, and the AI\'s say so', () async {
    final statuses = await L10n.instance.statuses(bundle: _DiskBundle());
    for (final l in kLanguages.skip(1)) {
      final s = statuses[l.code]!;
      expect(s.byAi + s.byPeople, greaterThan(0), reason: l.code);
    }
  });
}

/// The app's own assets, read from the checkout.
class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final f = File(key);
    if (!f.existsSync()) throw StateError('no $key');
    return ByteData.sublistView(f.readAsBytesSync());
  }
}

class _Bundle extends CachingAssetBundle {
  _Bundle(this.files);
  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final s = files[key];
    if (s == null) throw StateError('no $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(s)));
  }
}
