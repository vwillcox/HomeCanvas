import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/services/home_control.dart';
import 'package:home_canvas/services/routines.dart';
import 'package:home_canvas/services/tv_service.dart';
import 'package:home_canvas/services/voice_commands.dart';

/// "Work mode": the lounge to 80% warm white, the rest off, and the heater
/// asked about.
HomeRoutine _workMode() => HomeRoutine(
  name: 'Work mode',
  phrases: ['Work mode'],
  lights: [
    RoutineLights(
      targets: ['light.lounge_1', 'light.lounge_2', 'area:office'],
      brightness: 80,
      white: LightWhite.warm,
    ),
  ],
  otherLightsOff: true,
  questions: [
    RoutineQuestion(
      prompt: 'Do you want the heater on or off?',
      entity: 'climate.heater',
      name: 'heater',
    ),
  ],
);

/// "Good morning": the lounge to 80%, in winter only.
HomeRoutine _goodMorning() => HomeRoutine(
  name: 'Good morning',
  phrases: ['Good morning'],
  lights: [
    RoutineLights(
      targets: ['light.lounge_1', 'light.lounge_2'],
      brightness: 80,
      seasons: {Season.winter},
    ),
  ],
);

void main() {
  group('the time of year', () {
    test('by the month: winter December to February', () {
      Season on(int month) => Season.of(DateTime(2026, month, 15));
      expect(
        [for (var m = 1; m <= 12; m++) on(m)],
        [
          Season.winter, Season.winter, Season.spring, Season.spring, //
          Season.spring, Season.summer, Season.summer, Season.summer,
          Season.autumn, Season.autumn, Season.autumn, Season.winter,
        ],
      );
      // The first and last days, not just the middle.
      expect(Season.of(DateTime(2026, 12)), Season.winter);
      expect(Season.of(DateTime(2027, 2, 28, 23, 59)), Season.winter);
      expect(Season.of(DateTime(2027, 3)), Season.spring);
    });

    test('the other way round south of the equator', () {
      Season on(int month) =>
          Season.of(DateTime(2026, month, 15), southern: true);
      expect(on(12), Season.summer);
      expect(on(1), Season.summer);
      expect(on(3), Season.autumn);
      expect(on(6), Season.winter);
      expect(on(8), Season.winter);
      expect(on(9), Season.spring);
    });
  });

  group('kept in the config', () {
    test('lights, the rest off, and questions, as they were', () {
      final back = HomeRoutine.fromJson(_workMode().toJson());
      expect(back.lights.single.targets, [
        'light.lounge_1',
        'light.lounge_2',
        'area:office',
      ]);
      expect(back.lights.single.brightness, 80);
      expect(back.lights.single.white, LightWhite.warm);
      expect(back.otherLightsOff, isTrue);
      expect(back.questions.single.prompt, 'Do you want the heater on or off?');
      expect(back.questions.single.entity, 'climate.heater');
      expect(back.questions.single.name, 'heater');
    });

    test('the seasons, as they were', () {
      final j = _goodMorning().toJson();
      expect((j['lights'] as List).single['seasons'], ['winter']);
      final back = HomeRoutine.fromJson(j);
      expect(back.lights.single.seasons, {Season.winter});
      expect(back.lights.single.setIn(Season.winter), isTrue);
      expect(back.lights.single.setIn(Season.summer), isFalse);
    });

    test('all year writes no seasons, and reads as all year', () {
      final all = RoutineLights(targets: ['light.a']);
      expect(all.toJson().containsKey('seasons'), isFalse);
      expect(Season.values.every(all.setIn), isTrue);
      // All four is all year, as none is.
      final four = RoutineLights.fromJson({
        'targets': ['light.a'],
        'seasons': ['spring', 'summer', 'autumn', 'winter'],
      })!;
      expect(four.seasons, isEmpty);
      expect(four.toJson().containsKey('seasons'), isFalse);
    });

    test('a routine without them writes none of them', () {
      final j = HomeRoutine.bedtime().toJson();
      expect(j.containsKey('lights'), isFalse);
      expect(j.containsKey('otherLightsOff'), isFalse);
      expect(j.containsKey('questions'), isFalse);
    });

    test('what makes no sense is dropped, not kept broken', () {
      final r = HomeRoutine.fromJson({
        'name': 'Odd',
        'lights': [
          {'targets': []},
          {
            'targets': ['light.a'],
            'brightness': 250,
            'white': 'purple',
            'seasons': ['monsoon'],
          },
          'not a map',
        ],
        'questions': [
          {'prompt': '', 'entity': 'fan.fan'},
          {'prompt': 'Fan?', 'entity': 'not an entity'},
          {'prompt': 'Fan on?', 'entity': 'fan.fan'},
        ],
      });
      expect(r.lights.single.targets, ['light.a']);
      expect(r.lights.single.brightness, 100);
      expect(r.lights.single.white, isNull);
      expect(r.lights.single.seasons, isEmpty);
      expect(r.questions.single.prompt, 'Fan on?');
    });

    test('what Home Assistant is given for them', () {
      expect(_workMode().lights.single.serviceData, {
        'entity_id': ['light.lounge_1', 'light.lounge_2'],
        'area_id': ['office'],
        'brightness_pct': 80,
        'color_temp_kelvin': 2700,
      });
      // As they were, but on.
      expect(RoutineLights(targets: ['light.a']).serviceData, {
        'entity_id': ['light.a'],
      });
    });
  });

  group('an answer', () {
    bool? answer(String said) =>
        RoutineQuestion.answer(VoiceCommands.words(said));

    test('on, or off', () {
      for (final on in ['On.', 'on please', 'yes', 'yeah go on', 'OK']) {
        expect(answer(on), isTrue, reason: on);
      }
      for (final off in ['Off.', 'no', 'no thanks', 'leave it off', 'nope']) {
        expect(answer(off), isFalse, reason: off);
      }
    });

    test('neither, or both: left as it is', () {
      for (final none in [
        'leave it',
        '',
        // The question itself, heard back: not an answer.
        'Do you want the heater on or off?',
        'yes no',
      ]) {
        expect(answer(none), isNull, reason: none);
      }
    });
  });

  group('carried out', () {
    late List<String> did;
    late List<String> said;
    late bool? reply;
    late List<String>? lightsOn;
    late bool serviceWorks;
    late Season season;

    HomeControl control() => HomeControl(
      tvReady: () => false,
      tv: (on) async => TvSwitch.notSetUp,
      assistReady: () => true,
      assist: (text) async {
        // Slower than a service call, as Assist is: what is asked after it
        // must still land after it.
        await Future<void>.delayed(const Duration(milliseconds: 5));
        did.add('assist: $text');
        return 'Done';
      },
      stopPlaying: () async {},
      screenOff: () async {},
      say: said.add,
      screenDelay: Duration.zero,
      service: (domain, service, data) async {
        did.add('$domain.$service $data');
        return serviceWorks;
      },
      lightsOnBesides: (keep) async {
        did.add('on besides $keep');
        return lightsOn;
      },
      question: (q) async {
        did.add('asked: ${q.prompt}');
        return reply;
      },
      season: () => season,
    );

    setUp(() {
      did = [];
      said = [];
      reply = true;
      lightsOn = ['light.hallway', 'light.lamp'];
      serviceWorks = true;
      season = Season.summer;
    });

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('the lights set, the rest put off, then the question', () async {
      control().runRoutine(_workMode());
      await settle();
      expect(did, [
        // Which are on is known before any is switched.
        'on besides [light.lounge_1, light.lounge_2, area:office]',
        'light.turn_on {entity_id: [light.lounge_1, light.lounge_2], '
            'area_id: [office], brightness_pct: 80, color_temp_kelvin: 2700}',
        'light.turn_off {entity_id: [light.hallway, light.lamp]}',
        'asked: Do you want the heater on or off?',
        'homeassistant.turn_on {entity_id: climate.heater}',
      ]);
      expect(said, ['Heater on.']);
    });

    test('off, as answered', () async {
      reply = false;
      control().runRoutine(_workMode());
      await settle();
      expect(did.last, 'homeassistant.turn_off {entity_id: climate.heater}');
      expect(said, ['Heater off.']);
    });

    test('no answer: the heater is left, and that is said', () async {
      reply = null;
      control().runRoutine(_workMode());
      await settle();
      expect(did.where((d) => d.startsWith('homeassistant.')), isEmpty);
      expect(said, ['Leaving the heater as it is.']);
    });

    test('all the lights off, and one lamp set: the lamp last', () async {
      control().runRoutine(
        HomeRoutine(
          name: 'Bedtime',
          steps: {RoutineStep.lightsOff},
          lights: [
            RoutineLights(targets: ['light.bedside'], brightness: 10),
          ],
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(did.first, 'assist: turn off all the lights');
      expect(did.last, startsWith('light.turn_on {entity_id: [light.bedside]'));
    });

    test('nothing else on: nothing put off', () async {
      lightsOn = [];
      control().runRoutine(_workMode());
      await settle();
      expect(did.where((d) => d.startsWith('light.turn_off')), isEmpty);
    });

    test('Home Assistant refusing is said, before the question', () async {
      serviceWorks = false;
      control().runRoutine(_workMode());
      await settle();
      expect(said, [
        "Home Assistant couldn't set all the lights.",
        "Home Assistant couldn't turn the heater on.",
      ]);
    });

    test('lights for winter, in winter: set', () async {
      season = Season.winter;
      control().runRoutine(_goodMorning());
      await settle();
      expect(did, [
        'light.turn_on {entity_id: [light.lounge_1, light.lounge_2], '
            'brightness_pct: 80}',
      ]);
      expect(said, isEmpty);
    });

    test(
      'lights for winter, in summer: nothing asked of Home Assistant',
      () async {
        control().runRoutine(_goodMorning());
        await settle();
        expect(did, isEmpty);
        expect(said, isEmpty);
      },
    );

    test('out of season they are not "every other light" either', () async {
      lightsOn = ['light.hallway'];
      final r = _goodMorning()..otherLightsOff = true;
      control().runRoutine(r);
      await settle();
      expect(did, [
        'on besides [light.lounge_1, light.lounge_2]',
        'light.turn_off {entity_id: [light.hallway]}',
      ]);
    });

    test('not knowing which lights are on is a problem too', () async {
      lightsOn = null;
      control().runRoutine(_workMode());
      await settle();
      expect(said.first, "Home Assistant couldn't set all the lights.");
      expect(did.where((d) => d.startsWith('light.turn_off')), isEmpty);
    });
  });
}
