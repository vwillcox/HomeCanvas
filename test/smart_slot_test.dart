import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:home_canvas/dashboard/dashboard_model.dart';
import 'package:home_canvas/dashboard/dashboard_theme.dart';
import 'package:home_canvas/dashboard/smart_slot.dart';
import 'package:home_canvas/dashboard/widget_registry.dart';
import 'package:home_canvas/dashboard/widgets/smart_slot_tile.dart';
import 'package:home_canvas/screens/dashboard_screen.dart';
import 'package:home_canvas/services/config_service.dart';
import 'package:home_canvas/services/dashboard_service.dart';
import 'package:home_canvas/services/home_assistant_service.dart';
import 'package:home_canvas/services/spotify_service.dart';
import 'package:home_canvas/services/now_playing_service.dart';

/// Home Assistant with whatever states a test gives it, asked for nothing.
class _Ha extends HomeAssistantService {
  _Ha() : super(ConfigService());

  final states = <String, HaEntity>{};
  String? wrong;
  int asked = 0;

  void put(String id, String state, [Map<String, dynamic> a = const {}]) {
    states[id] = HaEntity(id: id, state: state, attributes: a);
    notifyListeners();
  }

  void fail(String? error) {
    wrong = error;
    notifyListeners();
  }

  @override
  bool get configured => true;
  @override
  String? get error => wrong;
  @override
  Iterable<HaEntity> get all => states.values;
  @override
  HaEntity? entity(String id) => states[id];
  @override
  Future<void> refresh() async => asked++;
}

class _Spotify extends SpotifyService {
  _Spotify() : super(ConfigService());

  bool playing = false;

  void sound(bool on) {
    playing = on;
    notifyListeners();
  }

  @override
  bool get available => true;
  @override
  NowPlaying get now =>
      NowPlaying(title: 'Song', status: playing ? 'playing' : 'paused');
}

Map<String, dynamic> row(
  String id,
  Object when, {
  String type = 'slot_test',
  Map<String, dynamic>? options,
}) => {
  'id': id,
  'type': type,
  'options': options ?? {'text': id},
  'when': when is String ? {'kind': when} : when,
};

DashboardWidgetConfig slot(
  List<Map<String, dynamic>> rows, {
  String id = 'slot',
  int linger = 60,
}) => DashboardWidgetConfig(
  id: id,
  type: smartSlotType,
  x: 2,
  y: 1,
  width: 4,
  height: 3,
  page: 1,
  options: {'widgets': rows, 'linger': linger},
);

void main() {
  setUpAll(() {
    WidgetRegistry.register(smartSlotWidgetType);
    WidgetRegistry.register(
      DashboardWidgetType(
        type: 'slot_test',
        name: 'Slot test',
        description: '',
        glyph: '•',
        options: const [
          WidgetOption(key: 'text', label: 'Text'),
          WidgetOption(key: 'key', label: 'Key', kind: OptionKind.secret),
        ],
        build: (_, w) => Text(w.option('text', '')),
      ),
    );
  });

  group('conditions', () {
    final noon = DateTime(2026, 12, 30, 12);
    bool holds(Map<String, dynamic> when, {String? state}) =>
        SlotCondition.fromJson(
          when,
        ).holds(SlotFacts(now: noon, stateOf: (_) => state));

    test('an entity is, or is not, in one of the states given', () {
      final on = {'kind': 'ha_state', 'entity': 'switch.tv', 'state': 'on'};
      expect(holds(on, state: 'on'), isTrue);
      expect(holds(on, state: 'off'), isFalse);
      expect(holds({...on, 'not': true}, state: 'off'), isTrue);
      expect(holds({...on, 'state': 'home, On'}, state: 'on'), isTrue);
    });

    test('an entity that cannot be told is neither', () {
      final on = {'kind': 'ha_state', 'entity': 'switch.tv', 'state': 'on'};
      for (final state in [null, 'unavailable', 'unknown']) {
        expect(holds(on, state: state), isFalse);
        expect(holds({...on, 'not': true}, state: state), isFalse);
      }
    });

    test('certain hours', () {
      expect(holds({'kind': 'time', 'from': '11:00', 'to': '13:00'}), isTrue);
      expect(holds({'kind': 'time', 'from': '13:00', 'to': '14:00'}), isFalse);
    });

    test('none is always, and one from a newer version never', () {
      expect(SlotCondition.fromJson(null).kind, SlotCondition.always);
      expect(holds({'kind': 'moon_phase'}), isFalse);
    });
  });

  group('choosing', () {
    final start = DateTime(2026, 12, 30, 12);
    final entries = SlotEntry.of(
      slot([
        row('mass', 'music_assistant'),
        row('spotify', 'spotify'),
        row('photos', 'always'),
      ]),
    );
    late SlotChooser chooser;
    setUp(() => chooser = SlotChooser());

    String? at(int second, {bool mass = false, bool spotify = false}) => chooser
        .choose(
          entries,
          SlotFacts(
            now: start.add(Duration(seconds: second)),
            musicAssistant: mass,
            spotify: spotify,
          ),
          const Duration(seconds: 60),
        )
        ?.id;

    test('the first that is true, higher ones taking over at once', () {
      expect(at(0), 'photos');
      expect(at(1, spotify: true), 'spotify');
      expect(at(2, spotify: true, mass: true), 'mass');
    });

    test('a gap between songs changes nothing', () {
      expect(at(0, mass: true), 'mass');
      expect(at(5), 'mass');
      expect(at(8, mass: true), 'mass');
      expect(at(60), 'mass');
      expect(at(67), 'mass');
      expect(at(68), 'photos', reason: 'a minute after it was last playing');
    });

    test('nor does it show what was playing underneath', () {
      expect(at(0, mass: true, spotify: true), 'mass');
      expect(at(5, spotify: true), 'mass');
      expect(at(60, spotify: true), 'spotify');
    });

    test('music put on somewhere else is shown without the wait', () {
      expect(at(0, mass: true), 'mass');
      expect(at(5), 'mass');
      expect(at(10, spotify: true), 'spotify');
    });

    test('hours end when they end', () {
      final timed = SlotEntry.of(
        slot([
          row('trains', {'kind': 'time', 'from': '07:00', 'to': '12:00'}),
          row('photos', 'always'),
        ]),
      );
      String? when(DateTime now) => chooser
          .choose(timed, SlotFacts(now: now), const Duration(minutes: 1))
          ?.id;
      expect(when(DateTime(2026, 12, 30, 11, 59, 59)), 'trains');
      expect(when(DateTime(2026, 12, 30, 12)), 'photos');
    });

    test('nothing true shows nothing', () {
      final only = SlotEntry.of(slot([row('mass', 'music_assistant')]));
      expect(
        chooser.choose(only, SlotFacts(now: start), Duration.zero),
        isNull,
      );
    });
  });

  group('the saved slot', () {
    test('its widgets have its place, and settings of their own', () {
      final e = SlotEntry.of(slot([row('a', 'spotify')])).single;
      expect(e.widget.type, 'slot_test');
      expect((e.widget.x, e.widget.y, e.widget.page), (2, 1, 1));
      expect((e.widget.width, e.widget.height), (4, 3));
      expect(e.widget.options, {'text': 'a'});
    });

    test('one not chosen yet, a slot in a slot, and nonsense are left out', () {
      final s = slot([
        row('a', 'always', type: ''),
        row('b', 'always', type: smartSlotType),
        {'type': 'slot_test'},
      ]);
      expect(SlotEntry.of(s), isEmpty);
      s.options['widgets'] = 'nonsense';
      expect(SlotEntry.of(s), isEmpty);
    });

    test('the dashboard finds the widgets in it', () {
      final settings = DashboardSettings(
        widgets: [
          DashboardWidgetConfig(
            id: 'n',
            type: 'news',
            x: 0,
            y: 0,
            width: 1,
            height: 1,
          ),
          slot([row('a', 'spotify', type: 'bins')]),
        ],
      );
      expect(settings.everyWidget.map((w) => w.id), ['n', 'a']);
      expect(settings.everyWidget.last.page, 1);
    });

    test('its widgets\' keys never leave the panel, and are put back', () {
      Map<String, dynamic> saved() => DashboardSettings(
        widgets: [
          slot([
            row('a', 'spotify', options: {'text': 'x', 'key': 'made-up'}),
          ]),
        ],
      ).toJson();
      final masked = DashboardService.maskSecrets(saved());
      expect(jsonEncode(masked), isNot(contains('made-up')));
      expect(jsonEncode(masked), contains(DashboardService.secretMask));

      DashboardSettings read(Object json) => DashboardSettings.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
      );
      final back = read(masked).widgets.single;
      DashboardService.keepSecrets(back, read(saved()).everyWidget);
      expect(SlotEntry.of(back).single.widget.options['key'], 'made-up');
      // Another widget cannot borrow it.
      final other = slot([
        row('b', 'always', options: {'key': DashboardService.secretMask}),
      ]);
      DashboardService.keepSecrets(other, read(saved()).everyWidget);
      expect(
        SlotEntry.of(other).single.widget.options.containsKey('key'),
        isFalse,
      );
    });
  });

  group('on the dashboard', () {
    late _Ha ha;
    late _Spotify spotify;

    Future<void> mount(
      WidgetTester tester,
      DashboardWidgetConfig config, {
      bool shown = true,
    }) => tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<HomeAssistantService>.value(value: ha),
          ChangeNotifierProvider<SpotifyService>.value(value: spotify),
        ],
        child: MaterialApp(
          home: TickerMode(
            enabled: shown,
            child: Material(
              child: DashboardTile(
                config: config,
                theme: kBuiltInThemes.first,
                settings: DashboardSettings(),
              ),
            ),
          ),
        ),
      ),
    );

    setUp(() {
      ha = _Ha();
      spotify = _Spotify();
    });

    testWidgets('changes as music starts', (tester) async {
      final s = slot([
        row('mass', 'music_assistant'),
        row('spotify', 'spotify'),
        row('photos', 'always'),
      ], id: 'changes');
      await mount(tester, s);
      expect(find.text('photos'), findsOneWidget);

      spotify.sound(true);
      await tester.pumpAndSettle();
      expect(find.text('spotify'), findsOneWidget);
      expect(find.text('photos'), findsNothing);

      // A television is not Music Assistant.
      ha.put('media_player.tv', 'playing');
      await tester.pumpAndSettle();
      expect(find.text('spotify'), findsOneWidget);

      ha.put('media_player.kitchen', 'playing', {'mass_player_type': 'player'});
      await tester.pumpAndSettle();
      expect(find.text('mass'), findsOneWidget);
      expect(SlotChooser.showingIn(s)?.id, 'mass');
    });

    testWidgets('what Home Assistant last said is not held for ever', (
      tester,
    ) async {
      ha.put('switch.tv', 'on');
      final s = slot(
        [
          row('tv', {'kind': 'ha_state', 'entity': 'switch.tv', 'state': 'on'}),
          row('photos', 'always'),
        ],
        id: 'down',
        linger: 0,
      );
      await mount(tester, s);
      expect(find.text('tv'), findsOneWidget);
      ha.fail('Could not reach Home Assistant');
      await tester.pumpAndSettle();
      expect(find.text('photos'), findsOneWidget);
    });

    testWidgets('asks Home Assistant only when shown, and only if need be', (
      tester,
    ) async {
      final s = slot([row('mass', 'music_assistant')], id: 'asks');
      await mount(tester, s);
      await tester.pump();
      final first = ha.asked;
      expect(first, greaterThan(0));
      await tester.pump(SmartSlot.every);
      expect(ha.asked, first + 1);

      await mount(tester, s, shown: false);
      await tester.pump(SmartSlot.every * 5);
      expect(ha.asked, first + 1);

      await tester.pumpWidget(const SizedBox());
      ha.asked = 0;
      await mount(tester, slot([row('a', 'spotify')], id: 'no-ha'));
      await tester.pump(SmartSlot.every * 3);
      expect(ha.asked, 0);
    });

    testWidgets('an empty slot says so; one with nothing on is bare', (
      tester,
    ) async {
      await mount(tester, slot([], id: 'empty'));
      expect(find.textContaining('in the editor'), findsOneWidget);
      await mount(tester, slot([row('a', 'spotify')], id: 'bare'));
      await tester.pumpAndSettle();
      expect(find.byType(Text), findsNothing);
    });
  });
}
