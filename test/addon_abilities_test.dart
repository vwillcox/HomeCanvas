import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:home_canvas/addons/addon_abilities.dart';
import 'package:home_canvas/addons/addon_host.dart';
import 'package:home_canvas/addons/addon_settings.dart';
import 'package:home_canvas/addons/addon_starter.dart';
import 'package:home_canvas/dashboard/dashboard_model.dart';
import 'package:home_canvas/services/home_control.dart';
import 'package:home_canvas/services/routines.dart';
import 'package:home_canvas/services/tv_service.dart';
import 'package:home_canvas/services/voice_commands.dart';

/// What an add-on brings besides widgets, and what the app makes of it.
void main() {
  group('starting', () {
    test('built-in, then installed; an installed one takes the place', () {
      final did = <String>[];
      final abilities = AddonAbilities()
        ..start(
          builtIn: {
            'pc_control': (h) => did.add('built-in ${h.id}'),
            'other': (h) => did.add('built-in ${h.id}'),
          },
          installed: {'pc_control': (h) => did.add('installed ${h.id}')},
        );
      expect(did, ['built-in other', 'installed pc_control']);
      expect(abilities.started, ['other', 'pc_control']);
    });

    test('one that throws leaves nothing behind, and the rest start', () {
      final abilities = AddonAbilities()
        ..start(
          installed: {
            'broken': (h) {
              h
                ..provide<String>('half')
                ..addSwitchable(_Thing('heater'))
                ..hear((_) => 'half')
                ..addSettings(_section(SettingsTab.home));
              throw StateError('no');
            },
            'fine': (h) => h.addSwitchable(_Thing('fan')),
          },
        );
      expect(abilities.started, ['fine']);
      expect([for (final s in abilities.switchables) s.id], ['fan']);
      expect(abilities.find<String>(), isNull);
      expect(abilities.hearing('anything'), isNull);
      expect(abilities.settingsFor(SettingsTab.home), isEmpty);
    });

    test('the first to add an id, or offer a type, keeps it', () {
      final first = _Thing('heater');
      final abilities = AddonAbilities()
        ..start(
          installed: {
            'one': (h) => h
              ..addSwitchable(first)
              ..provide<String>('one'),
            'two': (h) => h
              ..addSwitchable(_Thing('heater'))
              ..provide<String>('two'),
          },
        );
      expect(abilities.switchables, [first]);
      expect(abilities.find<String>(), 'one');
    });

    test('an add-on finds the app’s services, and what one before it '
        'offered or added', () {
      final found = <Object?>[];
      final abilities = AddonAbilities(
        lookup: <T extends Object>() {
          return T == int ? 7 as T : null;
        },
      )..provide<double>(1.5);
      abilities.start(
        installed: {
          'one': (h) {
            h
              ..addSwitchable(_Thing('heater'))
              ..provide<String>('from one');
          },
          'two': (h) => found.addAll([
            h.find<int>(),
            h.find<double>(),
            h.find<String>(),
            h.find<bool>(),
            h.switchable('heater')?.id,
            h.switchable('none'),
          ]),
        },
      );
      expect(found, [7, 1.5, 'from one', null, 'heater', null]);
    });
  });

  group('hearing', () {
    test('the first that makes something of it; one that throws is passed', () {
      final asked = <String>[];
      final abilities = AddonAbilities()
        ..start(
          installed: {
            'broken': (h) => h.hear((_) => throw StateError('no')),
            'deaf': (h) => h.hear((heard) {
              asked.add(heard);
              return null;
            }),
            'heater': (h) =>
                h.hear((s) => s.contains('warm') ? 'Heater on' : null),
          },
        );
      expect(abilities.hearing('make it warm'), 'Heater on');
      expect(abilities.hearing('make it cold'), isNull);
      expect(asked, ['make it warm', 'make it cold']);
    });

    test('nothing said after the wake words is not offered', () {
      final abilities = AddonAbilities()
        ..start(installed: {'greedy': (h) => h.hear((_) => 'mine')});
      expect(abilities.hearing(VoiceCommands.afterWake('hey canvas')), isNull);
      expect(
        abilities.hearing(VoiceCommands.afterWake('hey canvas warm up')),
        'mine',
      );
    });
  });

  testWidgets('add-ons start under the providers, and find what is there', (
    tester,
  ) async {
    late AddonHost host;
    final atStart = <Object?>[];
    final abilities = AddonAbilities();
    await tester.pumpWidget(
      Provider<String>.value(
        value: 'a service',
        child: AddonStarter(
          abilities: abilities,
          builtIn: {
            'one': (h) {
              host = h;
              atStart.addAll([h.find<String>(), h.find<int>()]);
            },
          },
          child: const SizedBox(),
        ),
      ),
    );
    expect(atStart, ['a service', null]);
    // And later, from something left running.
    expect(host.find<String>(), 'a service');
    await tester.pumpWidget(const SizedBox());
    expect(host.find<String>(), isNull);
  });

  testWidgets('an add-on’s section is on its tab of Settings', (tester) async {
    final abilities = AddonAbilities()
      ..start(
        installed: {'one': (h) => h.addSettings(_section(SettingsTab.home))},
      );
    Future<void> show(int tab) => tester.pumpWidget(
      Provider<AddonAbilities>.value(
        value: abilities,
        child: MaterialApp(
          home: Material(
            child: Builder(
              builder: (context) =>
                  ListView(children: addonSections(context, tab)),
            ),
          ),
        ),
      ),
    );
    await show(SettingsTab.home.index);
    expect(find.text('Heater'), findsOneWidget);
    expect(find.text('what is in it'), findsOneWidget);
    await show(SettingsTab.music.index);
    expect(find.text('Heater'), findsNothing);
  });

  testWidgets('without add-ons, Settings has no more on it', (tester) async {
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          expect(addonSections(context, 2), isEmpty);
          return const SizedBox();
        },
      ),
    );
  });

  group('switched by voice', () {
    late List<String> said;
    late List<Switchable> things;

    HomeControl control() => HomeControl(
      tvReady: () => true,
      tv: (on) async => TvSwitch.done,
      assistReady: () => true,
      assist: (text) async => 'Done',
      stopPlaying: () async {},
      screenOff: () async {},
      say: said.add,
      switchables: () => things,
      screenDelay: Duration.zero,
    );

    setUp(() {
      said = [];
      things = [];
    });

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('said with the rest, by what it is called', () async {
      final heater = _Thing('heater', label: 'Heater');
      things = [heater];
      final shown = control().switchThings(
        {HomeThing.tv},
        on: false,
        others: {'heater': 'the big one'},
      );
      expect(shown, 'TV and Heater off');
      await settle();
      expect(heater.switched, [(false, 'the big one')]);
      expect(said, isEmpty);
    });

    test('none to switch, or none here: left for Home Assistant', () {
      things = [_Thing('heater', ready: false)];
      expect(
        control().switchThings({}, on: true, others: {'heater': null}),
        isNull,
      );
      expect(
        control().switchThings({}, on: true, others: {'absent': null}),
        isNull,
      );
    });

    test('what went wrong is said, whether returned or thrown', () async {
      things = [
        _Thing('heater', problem: 'The heater is unplugged.'),
        _Thing('fan', label: 'fan', throws: true),
      ];
      control().switchThings(
        {},
        on: true,
        others: {'heater': null, 'fan': null},
      );
      await settle();
      expect(said, ['The heater is unplugged.', "Couldn't reach the fan."]);
    });

    test('asked of it in a routine, and the rest of Home Assistant', () async {
      final pc = _Thing('pc', label: 'PC', words: {'pc'});
      things = [pc];
      final asked = <String>[];
      HomeControl home({bool assist = true}) => HomeControl(
        tvReady: () => true,
        tv: (on) async => TvSwitch.done,
        assistReady: () => assist,
        assist: (text) async {
          asked.add(text);
          return 'Done';
        },
        stopPlaying: () async {},
        screenOff: () async {},
        say: said.add,
        switchables: () => things,
        screenDelay: Duration.zero,
      );
      final film = HomeRoutine(
        name: 'Film day',
        ask: ['turn the PC off', 'turn off the purifier', 'turn the TV on'],
      );
      home().runRoutine(film);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(pc.switched, [(false, null)]);
      // The TV is a step of its own, never switched twice at once.
      expect(asked, ['turn off the purifier', 'turn the TV on']);
      // Without Home Assistant, still the PC.
      asked.clear();
      home(assist: false).runRoutine(film);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(pc.switched.length, 2);
      expect(asked, isEmpty);
      expect(said, isEmpty);
      // With no PC to switch, Home Assistant is asked, as it always was.
      things = [];
      home().runRoutine(film);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(asked.first, 'turn the PC off');
    });

    test('words of its own, heard with "on" or "off"', () {
      final commands = VoiceCommands(
        pageCount: 1,
        pages: const [],
        widgets: const <DashboardWidgetConfig>[],
        nameOf: (_) => null,
        switchables: [
          _Thing('heater', words: {'heater'}),
          // Never in place of the panel's own words.
          _Thing('greedy', words: {'arty', 'tv'}),
        ],
      );
      VoiceSwitch? heard(String s) {
        final a = commands.resolve('hey canvas $s');
        return a is VoiceSwitch ? a : null;
      }

      expect(heard('turn the heater on')?.others, {'heater': null});
      expect(heard('turn the heater and the tv off')?.things, {HomeThing.tv});
      expect(heard('turn arty off')?.things, {HomeThing.artMatrix});
      expect(heard('turn arty off')?.others, isEmpty);
      // Nor its sound: muted, never switched.
      expect(
        commands.resolve('hey canvas mute arty'),
        isA<VoiceArtMatrixMute>().having((m) => m.muted, 'muted', isTrue),
      );
      expect(heard('turn the tv off')?.others, isEmpty);
      expect(heard('turn the bedroom heater on'), isNull);
    });
  });
}

AddonSettings _section(SettingsTab tab) => AddonSettings(
  tab: tab,
  title: () => 'Heater',
  build: (_) => const Text('what is in it'),
);

class _Thing implements Switchable {
  _Thing(
    this.id, {
    String? label,
    this.words = const {},
    this.ready = true,
    this.problem,
    this.throws = false,
  }) : label = label ?? id;

  @override
  final String id;

  @override
  final String label;

  @override
  final Set<String> words;

  @override
  final bool ready;

  final String? problem;
  final bool throws;
  final switched = <(bool, String?)>[];

  @override
  List<String> get names => const [];

  @override
  Future<String?> setPower(bool on, {String? named}) async {
    switched.add((on, named));
    if (throws) throw StateError('no');
    return problem;
  }
}
