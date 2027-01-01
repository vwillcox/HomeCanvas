import 'dart:async';

import 'package:flutter/foundation.dart';

import '../addons/addon_host.dart' show Switchable;
import '../config/app_config.dart' show TvAppSettings;
import 'art_matrix_service.dart' show ArtMatrixResult;
import 'routines.dart';
import 'tv_service.dart' show TvSwitch;
import 'vidaa_client.dart' show TvSource;
import 'voice_commands.dart' show HomeThing, VoiceCommands, VoiceSwitch;

/// Does what "turn the TV off", "lights on" and "I'm going to bed" ask for:
/// the television through `TvService`, the lights through Home Assistant's
/// Assist, the rest on the panel itself.
///
/// Everything it reaches is passed in, so it can be tested with none of it
/// there. Each call says at once what it is doing, for the voice indicator,
/// and does it after; only what went wrong is said out loud, through [say].
class HomeControl {
  HomeControl({
    required this.tvReady,
    required this.tv,
    required this.assistReady,
    required this.assist,
    required this.stopPlaying,
    required this.screenOff,
    required this.say,
    this.tvInputs = _noInputs,
    this.tvInput = _noInput,
    this.tvApps = _noApps,
    this.openApp = _noApp,
    this.switchables = _noSwitchables,
    this.artMatrixReady = _never,
    this.artMatrix = _noArtMatrix,
    this.artMatrixBrightness = _noArtMatrixLevel,
    this.artMatrixMute = _noArtMatrix,
    this.service = _noService,
    this.lightsOnBesides = _noLights,
    this.question = _noAnswer,
    this.season = _seasonNorth,
    this.screenDelay = const Duration(seconds: 5),
  });

  static Season _seasonNorth() => Season.of(DateTime.now());

  static bool _never() => false;
  static Future<bool> _noService(String d, String s, Map<String, Object?> m) =>
      Future.value(false);
  static Future<List<String>?> _noLights(List<String> keep) =>
      Future.value(null);
  static Future<bool?> _noAnswer(RoutineQuestion q) => Future.value(null);
  static List<TvSource> _noInputs() => const [];
  static Future<TvSwitch> _noInput(String id) async => TvSwitch.notSetUp;
  static TvAppSettings _noApps() => const TvAppSettings();
  static Future<bool> _noApp(String remote, String app, String link) async =>
      false;
  static List<Switchable> _noSwitchables() => const [];
  static Future<ArtMatrixResult> _noArtMatrix(bool on) async =>
      ArtMatrixResult.notSetUp;
  static Future<ArtMatrixResult> _noArtMatrixLevel(int level) async =>
      ArtMatrixResult.notSetUp;

  /// Whether there is a television in Settings → TV.
  final bool Function() tvReady;

  /// Switches the television: see `TvService.setPower`.
  final Future<TvSwitch> Function(bool on) tv;

  /// The television's inputs: see `TvService.knownInputs`.
  final List<TvSource> Function() tvInputs;

  /// Puts the television on an input, by its id: see `TvService.setInput`.
  final Future<TvSwitch> Function(String id) tvInput;

  /// The apps on the box plugged into the television.
  final TvAppSettings Function() tvApps;

  /// Opens an app on that box: see `TvAppLauncher.open`.
  final Future<bool> Function(String remote, String app, String link) openApp;

  /// What the television calls the box [tvApps] are on: "Bedroom TV".
  String get tvBox {
    final input = tvApps().input;
    if (input.isEmpty) return '';
    return tvInputs().where((i) => i.id == input).firstOrNull?.deviceName ?? '';
  }

  /// Whether Home Assistant is set up: the lights, and a routine's own
  /// requests, go through its Assist.
  final bool Function() assistReady;

  /// Says [text] to Home Assistant's Assist; its answer, or null for none.
  final Future<String?> Function(String text) assist;

  /// Stops whatever the panel is playing: music, the radio, a video.
  final Future<void> Function() stopPlaying;

  /// Darkens the panel's screen.
  final Future<void> Function() screenOff;

  /// Says something out loud — a problem, or a routine's reply.
  final void Function(String text) say;

  /// What the add-ons bring to be switched — the PC — as they are now.
  final List<Switchable> Function() switchables;

  /// Whether there is an Art Matrix in Settings → Art Matrix.
  final bool Function() artMatrixReady;

  /// Switches the Art Matrix's display: see `ArtMatrixService.setPower`.
  final Future<ArtMatrixResult> Function(bool on) artMatrix;

  /// Sets the Art Matrix's brightness, which puts it on too: see
  /// `ArtMatrixService.setBrightness`.
  final Future<ArtMatrixResult> Function(int level) artMatrixBrightness;

  /// Mutes the Art Matrix's sound, or unmutes it: see
  /// `ArtMatrixService.setMuted`.
  final Future<ArtMatrixResult> Function(bool muted) artMatrixMute;

  /// Calls a Home Assistant service with its data as given — the lights to
  /// a brightness and a white — and says whether it was taken.
  final Future<bool> Function(
    String domain,
    String service,
    Map<String, Object?> data,
  )
  service;

  /// The lights on now, but for those in a routine's — see
  /// `HomeAssistantService.lightsOnBesides`. Null when it could not tell.
  final Future<List<String>?> Function(List<String> keep) lightsOnBesides;

  /// Asks [RoutineQuestion.prompt] out loud and waits for the answer, said
  /// or touched: true for on, false for off, null for none.
  final Future<bool?> Function(RoutineQuestion q) question;

  /// The time of year at home, for lights a routine sets only in some of
  /// it — see [RoutineLights.seasons].
  final Season Function() season;

  /// How long the screen stays lit after a routine, so its reply is seen.
  final Duration screenDelay;

  /// What Assist is told for the lights: all of them, which it takes as
  /// every light exposed to it. Only "all" works without a room — asked
  /// to "turn the lights off" it finds nothing to turn off.
  static String lightsAsk(bool on) =>
      'turn ${on ? 'on' : 'off'} all the lights';

  /// Switches [things] on or off, and says what that is — "TV and lights
  /// off" — or null when none of them is set up here, for Home Assistant to
  /// be asked instead.
  ///
  /// [others] are what add-ons switch, by id, each with the name of the
  /// one said or null: see `VoiceSwitch.others`.
  String? switchThings(
    Set<HomeThing> things, {
    required bool on,
    Map<String, String?> others = const {},
  }) {
    final doing = [
      if (things.contains(HomeThing.tv) && tvReady()) HomeThing.tv,
      if (things.contains(HomeThing.lights) && assistReady()) HomeThing.lights,
      if (things.contains(HomeThing.artMatrix) && artMatrixReady())
        HomeThing.artMatrix,
    ];
    final theirs = {
      for (final s in switchables())
        if (others.containsKey(s.id) && s.ready) s: others[s.id],
    };
    if (doing.isEmpty && theirs.isEmpty) return null;
    unawaited(_switch(doing, theirs, on: on));
    // In the order they always were: the PC before the Art Matrix.
    final names = [
      if (doing.contains(HomeThing.tv)) 'TV',
      if (doing.contains(HomeThing.lights)) 'lights',
      for (final s in theirs.keys) s.label,
      if (doing.contains(HomeThing.artMatrix)) 'Art Matrix',
    ].join(' and ');
    return '$names ${on ? 'on' : 'off'}';
  }

  Future<void> _switch(
    List<HomeThing> things,
    Map<Switchable, String?> theirs, {
    required bool on,
  }) async {
    final problems = await Future.wait([
      if (things.contains(HomeThing.tv)) _tv(on, quietIfGone: false),
      if (things.contains(HomeThing.lights)) _lights(on),
      for (final MapEntry(key: s, value: named) in theirs.entries)
        _theirs(s, on, named),
      if (things.contains(HomeThing.artMatrix))
        _artMatrix(() => artMatrix(on), quietIfGone: false),
    ]);
    for (final p in problems.nonNulls) {
      say(p);
    }
  }

  /// Puts the television on [input], and says what that is — "TV on HDMI 2" —
  /// or null when there is none set up here.
  String? switchTvInput(TvSource input) {
    if (!tvReady()) return null;
    unawaited(() async {
      final problem = await _tvAsked(
        'to ${input.id}',
        () => tvInput(input.id),
        quietIfGone: false,
      );
      if (problem != null) say(problem);
    }());
    final device = input.deviceName.trim();
    final name = input.name.replaceFirstMapped(
      RegExp(r'^HDMI(\d)$', caseSensitive: false),
      (m) => 'HDMI ${m[1]}',
    );
    return 'TV on $name${device.isEmpty ? '' : ', $device'}';
  }

  /// Opens [app] on the box plugged into the television, with the television
  /// on and showing it first, and says what that is — "HBO Max on the TV" —
  /// or null when there is no such box here.
  String? openTvApp(String name, String app) {
    final apps = tvApps();
    if (!apps.isConfigured || !assistReady()) return null;
    unawaited(() async {
      if (apps.input.isNotEmpty && tvReady()) {
        final problem = await _tvAsked(
          'to ${apps.input} for $name',
          () => tvInput(apps.input),
          quietIfGone: false,
        );
        if (problem != null) return say(problem);
      }
      final opened = await _try(openApp(apps.remote, app, apps.linkFor(app)));
      debugPrint('Home: $name on the TV: ${opened == true}');
      if (opened != true) say("$name didn't open on the TV.");
    }());
    return '$name on the TV';
  }

  /// Sets the Art Matrix to [level] percent, 1 to 100, which puts it on as
  /// well, and says what that is — "Art Matrix 40%" — or null when there is
  /// none set up here, for Home Assistant to be asked instead.
  String? setArtMatrixBrightness(int level) {
    if (!artMatrixReady()) return null;
    final to = level.clamp(1, 100);
    unawaited(_artMatrixLevel(to));
    return 'Art Matrix $to%';
  }

  Future<void> _artMatrixLevel(int level) async {
    final problem = await _artMatrix(
      () => artMatrixBrightness(level),
      quietIfGone: false,
    );
    if (problem != null) say(problem);
  }

  /// Mutes the Art Matrix's sound, or unmutes it, and says what that is —
  /// "Art Matrix muted" — or null when there is none set up here, for Home
  /// Assistant to be asked instead.
  String? setArtMatrixMuted(bool muted) {
    if (!artMatrixReady()) return null;
    unawaited(_artMatrixSound(muted));
    return 'Art Matrix ${muted ? 'muted' : 'unmuted'}';
  }

  Future<void> _artMatrixSound(bool muted) async {
    final problem = await _artMatrixMuted(muted, quietIfGone: false);
    if (problem != null) say(problem);
  }

  /// The Art Matrix's sound muted or unmuted; what to say about it if it
  /// went wrong. Refused is most likely an Art Matrix whose firmware has no
  /// sound to mute, so that is what is said.
  Future<String?> _artMatrixMuted(bool muted, {required bool quietIfGone}) =>
      _artMatrix(
        () => artMatrixMute(muted),
        quietIfGone: quietIfGone,
        refused: "This Art Matrix can't be ${muted ? 'muted' : 'unmuted'}.",
      );

  /// Starts [routine], and says what to show for it: its reply, or its
  /// name when it has none.
  String runRoutine(HomeRoutine routine) {
    unawaited(_routine(routine));
    final reply = routine.reply.trim();
    return reply.isNotEmpty ? reply : routine.name;
  }

  Future<void> _routine(HomeRoutine r) async {
    final steps = r.steps;
    // The playing first, so the reply is not said over music.
    if (steps.contains(RoutineStep.musicOff)) {
      await _guard('stop playing', stopPlaying);
    }
    final reply = r.reply.trim();
    if (reply.isNotEmpty) say(reply);
    final tvOn = steps.contains(RoutineStep.tvOn);
    final tvOff = steps.contains(RoutineStep.tvOff);
    final lightsOn = steps.contains(RoutineStep.lightsOn);
    final lightsOff = steps.contains(RoutineStep.lightsOff);
    // "The lounge lights on, in winter" is nothing in summer.
    final now = season();
    final lights = [
      for (final l in r.lights)
        if (l.setIn(now)) l,
    ];
    // The house's lights one after another, while the TV and the Art Matrix
    // go at once: all of them on or off first, then what is asked, then the
    // lights set. "The lights off" with "the bedside lamp at 10%" leaves
    // the lamp on; together, Assist's "all off" landed after it and put it
    // out. In the order given too, a scene then a light in it.
    Future<List<String?>> house() async => [
      if ((lightsOn || lightsOff) && assistReady()) await _lights(!lightsOff),
      if (r.ask.isNotEmpty) await _asks(r.ask),
      if ((lights.isNotEmpty || r.otherLightsOff) && assistReady())
        await _setLights(r, lights),
    ];
    final others = Future.wait([
      // Off, if both are ticked: the safer of the two to have done.
      if ((tvOn || tvOff) && tvReady())
        // A set that cannot be reached when it is to go off very likely is
        // off already; nothing to say about it at bedtime.
        _tv(!tvOff, quietIfGone: tvOff),
    ]);
    final art = _artMatrixSteps(steps);
    final lit = house();
    final problems = [...await others, ...await art, ...await lit];
    for (final p in problems.nonNulls) {
      say(p);
    }
    // Asked once the rest is done and said, so nothing the panel says is
    // heard as the answer.
    if (assistReady()) {
      for (final q in r.questions) {
        await _ask(q);
      }
    }
    if (steps.contains(RoutineStep.screenOff)) {
      await Future<void>.delayed(screenDelay);
      await _guard('switch the screen off', screenOff);
    }
  }

  /// A routine's Art Matrix steps — its display, then its sound, one
  /// request after the other — and what to say about them.
  Future<List<String?>> _artMatrixSteps(Set<RoutineStep> steps) async {
    if (!artMatrixReady()) return const [];
    final on = steps.contains(RoutineStep.artMatrixOn);
    final off = steps.contains(RoutineStep.artMatrixOff);
    final mute = steps.contains(RoutineStep.artMatrixMute);
    final unmute = steps.contains(RoutineStep.artMatrixUnmute);
    // As the TV: off if both, and one not answering at bedtime is very
    // likely unplugged, which is off enough. Muted if both, likewise, and
    // one not answering then is quiet enough.
    ArtMatrixResult? switched;
    final display = on || off
        ? await _artMatrix(
            () async => switched = await artMatrix(!off),
            quietIfGone: off,
          )
        : null;
    // Not there for its display, not there for its sound: not asked again,
    // nor said twice.
    if (switched == ArtMatrixResult.unreachable ||
        switched == ArtMatrixResult.notLocal) {
      return [display];
    }
    return [
      display,
      if (mute || unmute) await _artMatrixMuted(mute, quietIfGone: mute),
    ];
  }

  /// [lights] — those of [HomeRoutine.lights] in season — put on as they
  /// say, and with [HomeRoutine.otherLightsOff] every other light that is
  /// on put off; what to say about it if it went wrong. The routine's lights
  /// out of season are not "other": they are left as they are.
  Future<String?> _setLights(HomeRoutine r, List<RoutineLights> lights) async {
    final keep = [for (final l in r.lights) ...l.targets];
    // Which are on is asked before any is switched: the routine's own
    // lights, just put on, are not to be put off again.
    final others = r.otherLightsOff ? await _try(lightsOnBesides(keep)) : null;
    final done = await Future.wait([
      for (final l in lights)
        if (l.targets.isNotEmpty)
          _try(service('light', 'turn_on', l.serviceData)),
      if (others != null && others.isNotEmpty)
        _try(service('light', 'turn_off', {'entity_id': others})),
    ]);
    debugPrint(
      'Home: lights for ${r.name}: ${done.join(', ')}; '
      'off: ${others ?? 'unknown'}',
    );
    if (done.any((d) => d != true) || (r.otherLightsOff && others == null)) {
      return "Home Assistant couldn't set all the lights.";
    }
    return null;
  }

  /// Asks [q], and switches its thing to the answer — and says so. Nothing
  /// said, nothing switched.
  Future<void> _ask(RoutineQuestion q) async {
    final what = q.name.isNotEmpty ? q.name : 'it';
    final bool? on;
    try {
      on = await question(q);
    } catch (e) {
      debugPrint('Home: asking "${q.prompt}": $e');
      return;
    }
    debugPrint('Home: "${q.prompt}": ${on ?? 'no answer'}');
    if (on == null) {
      say('Leaving the $what as it is.');
      return;
    }
    final ok = await _try(
      service('homeassistant', on ? 'turn_on' : 'turn_off', {
        'entity_id': q.entity,
      }),
    );
    final state = on ? 'on' : 'off';
    say(
      ok == true
          ? '${_capital(what)} $state.'
          : "Home Assistant couldn't turn the $what $state.",
    );
  }

  static String _capital(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  /// [f]'s value, or null when it threw.
  static Future<T?> _try<T>(Future<T> f) async {
    try {
      return await f;
    } catch (e) {
      debugPrint('Home: $e');
      return null;
    }
  }

  /// The television switched; what to say about it if it went wrong.
  Future<String?> _tv(bool on, {required bool quietIfGone}) =>
      _tvAsked(on ? 'on' : 'off', () => tv(on), quietIfGone: quietIfGone);

  /// The television asked something by [ask] — [what], for the log — and what
  /// to say about it if it went wrong.
  Future<String?> _tvAsked(
    String what,
    Future<TvSwitch> Function() ask, {
    required bool quietIfGone,
  }) async {
    final TvSwitch result;
    try {
      result = await ask();
    } catch (e) {
      debugPrint('Home: TV: $e');
      return "Couldn't reach the TV.";
    }
    debugPrint('Home: TV $what: ${result.name}');
    return switch (result) {
      TvSwitch.done || TvSwitch.already || TvSwitch.woken => null,
      TvSwitch.unreachable when quietIfGone => null,
      TvSwitch.unreachable => "The TV isn't answering.",
      TvSwitch.unknown =>
        "The TV wouldn't say whether it was on, so I left it.",
      TvSwitch.ignored => "The TV didn't change input.",
      TvSwitch.needsPairing =>
        'The TV needs pairing again: in Settings, under TV.',
      TvSwitch.notSetUp => null,
    };
  }

  /// The Art Matrix switched, set to a brightness, or muted, by [ask]; what
  /// to say about it if it went wrong — [refused] if it would not take it.
  Future<String?> _artMatrix(
    Future<ArtMatrixResult> Function() ask, {
    required bool quietIfGone,
    String refused = "The Art Matrix didn't take that.",
  }) async {
    final ArtMatrixResult result;
    try {
      result = await ask();
    } catch (e) {
      debugPrint('Home: Art Matrix: $e');
      return "Couldn't reach the Art Matrix.";
    }
    debugPrint('Home: Art Matrix: ${result.name}');
    return switch (result) {
      ArtMatrixResult.done || ArtMatrixResult.notSetUp => null,
      ArtMatrixResult.unreachable when quietIfGone => null,
      ArtMatrixResult.unreachable => "The Art Matrix isn't answering.",
      ArtMatrixResult.refused => refused,
      ArtMatrixResult.notLocal =>
        "The Art Matrix's address isn't on your home network.",
    };
  }

  /// Something an add-on brings switched; what it says went wrong.
  Future<String?> _theirs(Switchable s, bool on, String? named) async {
    try {
      return await s.setPower(on, named: named);
    } catch (e) {
      debugPrint('Home: ${s.label}: $e');
      return "Couldn't reach the ${s.label}.";
    }
  }

  /// The lights switched; what to say about it if it went wrong.
  Future<String?> _lights(bool on) async {
    try {
      final answer = await assist(lightsAsk(on));
      debugPrint('Home: lights ${on ? 'on' : 'off'}: $answer');
      return answer == null
          ? "Home Assistant couldn't switch the lights."
          : null;
    } catch (e) {
      debugPrint('Home: lights: $e');
      return "Couldn't reach Home Assistant for the lights.";
    }
  }

  /// Whether [text] — "turn the PC off" — is for something an add-on
  /// switches, which Home Assistant knows nothing of; if so, it is done.
  /// Not the TV or the lights: they are steps of their own, done at the same
  /// time, and two asking the TV would press its power key twice.
  bool _addonAsked(String text) {
    final action = VoiceCommands(
      pageCount: 0,
      pages: const [],
      widgets: const [],
      switchables: switchables(),
    ).resolve(text, guessPages: false);
    if (action is! VoiceSwitch || action.things.isNotEmpty) return false;
    final done = switchThings(const {}, on: action.on, others: action.others);
    if (done != null) debugPrint('Home: "$text": $done');
    return done != null;
  }

  Future<String?> _asks(List<String> asks) async {
    final missed = <String>[];
    for (final text in asks) {
      if (_addonAsked(text) || !assistReady()) continue;
      try {
        final answer = await assist(text);
        debugPrint('Home: "$text": $answer');
        if (answer == null) missed.add(text);
      } catch (e) {
        debugPrint('Home: "$text": $e');
        missed.add(text);
      }
    }
    return missed.isEmpty
        ? null
        : "Home Assistant couldn't do: ${missed.join(', ')}.";
  }

  static Future<void> _guard(String what, Future<void> Function() step) async {
    try {
      await step();
    } catch (e) {
      debugPrint('Home: could not $what: $e');
    }
  }
}
