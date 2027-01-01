import 'package:flutter/foundation.dart' show listEquals;

import '../addons/addon_host.dart';
import '../dashboard/dashboard_model.dart';
import '../dashboard/schedule.dart';
import '../dashboard/widget_registry.dart';
import 'news_mix.dart';
import 'radio_stations.dart';
import 'seven_fm.dart';
import 'routines.dart';
import 'vidaa_client.dart' show TvSource;
import 'wake_word.dart';

/// What the panel was asked to do, out loud.
sealed class VoiceAction {
  const VoiceAction();
}

/// Turn the dashboard to [page] — its number as saved, counted from zero.
class VoiceShowPage extends VoiceAction {
  const VoiceShowPage(this.page);
  final int page;
}

/// Bring a tile close — see `TileSpotlight` — after turning to its [page]:
/// [tile] is the widget's id.
class VoiceLiftTile extends VoiceAction {
  const VoiceLiftTile(this.page, this.tile);
  final int page;
  final String tile;
}

/// The next dashboard page, or the one before: [by] is 1 or -1.
class VoiceTurnPage extends VoiceAction {
  const VoiceTurnPage(this.by);
  final int by;
}

/// Hold the automatic page turn, or let it run again.
class VoicePausePages extends VoiceAction {
  const VoicePausePages(this.paused);
  final bool paused;
}

/// Every dashboard page at once, to choose one from — see `PageOverview`.
/// Put away again with "back", as anything opened is.
class VoiceOverview extends VoiceAction {
  const VoiceOverview();
}

/// Show the camera, or put it away.
class VoiceCamera extends VoiceAction {
  const VoiceCamera(this.open);
  final bool open;
}

/// What can be asked of the music: whatever played last, or the player named.
enum VoiceMusicAsk {
  play,

  /// As [play], but the dashboard's pages when no music was paused: they are
  /// let go with the same word.
  resume,
  pause,
  next,
  previous,
  louder,
  quieter,
  mute,
  unmute,
}

class VoiceMusic extends VoiceAction {
  const VoiceMusic(this.ask, {this.on});
  final VoiceMusicAsk ask;

  /// The [MusicName.id] of the player it was asked of, when one was named.
  final String? on;
}

/// A music player and what it is called.
class MusicName {
  const MusicName(this.id, this.names, {this.speaker = false});
  final String id;
  final List<String> names;

  /// Named for the thing it plays on, "Bedroom TV", which may be asked for
  /// other things than music: only taken for this when music is said too.
  final bool speaker;
}

/// What can be asked of the radio.
enum VoiceRadioAsk { play, stop, next, previous }

/// Tune the radio in, step it along its stations, or stop it.
class VoiceRadio extends VoiceAction {
  const VoiceRadio(this.ask, [this.station]);
  final VoiceRadioAsk ask;

  /// The station as it was said — "radio four" — for [VoiceRadioAsk.play].
  /// Null for whichever was on last.
  final String? station;
}

/// Photos asked for in words — "show me photos of Ellie at the beach" —
/// found in the whole library: [asked] is what was said after the asking,
/// "ellie at the beach", read by `PhotoQuery` once the people and places
/// Immich knows are to hand. With [slideshow], shown as one.
class VoiceFindPhotos extends VoiceAction {
  const VoiceFindPhotos(this.asked, {this.slideshow = false});
  final String asked;
  final bool slideshow;
}

/// A recipe to cook from, by what it is called — "let's cook the
/// chasseur" — among those cooked here before; with no [name], the book of
/// them all.
class VoiceCook extends VoiceAction {
  const VoiceCook([this.name]);
  final String? name;
}

/// What in the house can be switched by name, with no room said.
enum HomeThing {
  /// The television in Settings → TV.
  tv,

  /// Every light Home Assistant's Assist can see.
  lights,

  /// The Art Matrix LED display in Settings → Art Matrix: "the Art Matrix",
  /// or "Arty".
  artMatrix,
}

/// Switch [things] on, or off: "turn the TV off", "lights on", "turn off
/// the TV and the lights". Only ever the whole of them: a room or a name
/// said with them — "the bedroom lights" — is left to Home Assistant.
class VoiceSwitch extends VoiceAction {
  const VoiceSwitch(this.things, {required this.on, this.others = const {}});
  final Set<HomeThing> things;
  final bool on;

  /// What add-ons switch ([Switchable]s), by id, that was said too — each
  /// with the name of the one said, as the voice hears it ("omarchy"), or
  /// null for it with no name: "the PC".
  final Map<String, String?> others;
}

/// Open an app on the box plugged into the television: [app] is its package
/// name, [name] what it was called.
class VoiceTvApp extends VoiceAction {
  const VoiceTvApp(this.name, this.app);
  final String name;
  final String app;
}

/// Put the television on [input], switching it on first if it is off.
class VoiceTvInput extends VoiceAction {
  const VoiceTvInput(this.input);
  final TvSource input;
}

/// The Art Matrix's display to [level] percent, 1 to 100, which puts it on
/// as well: "Art Matrix brightness 40", "set the Art Matrix to forty
/// percent".
class VoiceArtMatrixBrightness extends VoiceAction {
  const VoiceArtMatrixBrightness(this.level);
  final int level;
}

/// The Art Matrix's sound [muted], or unmuted to the volume it had: "mute
/// the Art Matrix", "silence Arty", "turn the Art Matrix sound back on".
/// Only ever with the Art Matrix named: "mute" on its own is the music's.
class VoiceArtMatrixMute extends VoiceAction {
  const VoiceArtMatrixMute(this.muted);
  final bool muted;
}

/// One of the routines in the config, by what sets it off: "I'm going to
/// bed".
class VoiceRoutine extends VoiceAction {
  const VoiceRoutine(this.routine);
  final HomeRoutine routine;
}

/// What the panel can tell you out loud: see [VoiceTell].
enum TellTopic { weather, temperature, headlines }

/// Something asked about, to be answered out loud: "what's the weather",
/// "read me the headlines", "how cold is it". Asked to *show* it, it is the
/// page or the forecast instead.
class VoiceTell extends VoiceAction {
  const VoiceTell(this.topic, {this.day = 0, this.about = ''});
  final TellTopic topic;

  /// How many days ahead: 0 for today, 1 for tomorrow.
  final int day;

  /// The News tile's topic the headlines are to be from, as it is named
  /// there; empty for all of them.
  final String about;
}

/// Up, up, down, down, left, right, left, right, B, A.
class VoiceKonami extends VoiceAction {
  const VoiceKonami();
}

/// The commands that need nothing said after them.
/// Somewhere to go, or something to put up over where you are. [today] is
/// the day at a glance, read out — see `showDayBrief`.
enum VoicePlace { back, photos, dashboard, remote, forecast, today }

class VoiceGo extends VoiceAction {
  const VoiceGo(this.place);
  final VoicePlace place;
}

/// Works out what was meant by something said to the panel.
///
/// Pure: words in, an action out, so every phrase can be tested without a
/// microphone. The listener only hears; what the words mean is decided here,
/// against the dashboard as it is now — its page names and the widgets on
/// each page — so the vocabulary follows the dashboard as it is edited.
///
/// British English only, for now: widgets are matched by the names they
/// have in the source language, whatever language the panel is showing.
///
/// Deliberately not here: the Locked Folder, and Settings. Neither is for
/// whoever happens to be speaking in the room.
class VoiceCommands {
  VoiceCommands({
    required this.pageCount,
    required this.pages,
    required this.widgets,
    String? Function(String type)? nameOf,
    DateTime? now,
    WakeWord? wake,
    this.routines = const [],
    this.switchables = const [],
    this.players = const [],
    this.tvInputs = const [],
    this.tvApps = const {},
    this.tvBox = '',
  }) : wake = wake ?? WakeWord(),
       _nameOf = nameOf ?? ((type) => WidgetRegistry.find(type)?.name),
       _now = now ?? DateTime.now();

  factory VoiceCommands.of(
    DashboardSettings settings, {
    DateTime? now,
    WakeWord? wake,
    List<HomeRoutine> routines = const [],
    List<Switchable> switchables = const [],
    List<MusicName> players = const [],
    List<TvSource> tvInputs = const [],
    Map<String, String> tvApps = const {},
    String tvBox = '',
  }) => VoiceCommands(
    pageCount: settings.pageCount,
    pages: settings.pages,
    widgets: settings.everyWidget,
    now: now,
    wake: wake,
    routines: routines,
    switchables: switchables,
    players: players,
    tvInputs: tvInputs,
    tvApps: tvApps,
    tvBox: tvBox,
  );

  final int pageCount;
  final List<DashboardPage> pages;
  final List<DashboardWidgetConfig> widgets;

  /// What "I'm going to bed" and the like set off — see [HomeRoutine].
  final List<HomeRoutine> routines;

  /// What the add-ons bring for "turn … on/off" to name: the PC.
  final List<Switchable> switchables;

  /// The music players there are, for "pause Spotify" to name.
  final List<MusicName> players;

  /// The television's inputs, for "switch the TV to HDMI 2" to name: none
  /// without a television in Settings.
  final List<TvSource> tvInputs;

  /// The apps on the box plugged into the television, by what they are
  /// called: see `TvAppSettings.names`.
  final Map<String, String> tvApps;

  /// What the television calls that box: "Bedroom TV".
  final String tvBox;

  /// The words that wake the panel, to be passed over in what was said.
  final WakeWord wake;
  final String? Function(String type) _nameOf;
  final DateTime _now;

  /// Other things a widget is called, by type. Its own name, and any part
  /// of it, already work: "fuel" finds Fuel prices without being listed.
  static const Map<String, List<String>> aliases = {
    'youtube': ['videos'],
    'floatplane': ['videos', 'float plane'],
    'nebula': ['videos'],
    'stocks': ['shares', 'markets', 'stock market'],
    'crypto': ['bitcoin', 'cryptocurrency'],
    'spotify': ['music', 'spotify'],
    'radio': ['wireless', 'stations'],
    'news': ['headlines'],
    'calendar': ['diary', 'events'],
    'immich': ['pictures'],
    'servers': ['home lab'],
    'services': ['home lab'],
    'certs': ['certs'],
    'github': ['git hub'],
    'omarchy': ['shortcuts', 'keyboard shortcuts'],
    'grid_carbon': ['carbon intensity', 'grid'],
    'ha_energy': ['energy', 'power', 'meter', 'bright', 'smart meter'],
    'fuel': ['petrol', 'diesel'],
    'planes': ['flights', 'aircraft', 'aeroplanes'],
    'trains': ['travel', 'railway'],
    'transit': ['travel'],
    'tfl_arrivals': ['travel', 'tube', 'buses', 'underground'],
    'tfl_lines': ['travel', 'tube', 'underground'],
    'railcam': ['rail cam', 'railway camera'],
    'traffic_cams': ['traffic cams'],
    'bins': ['bins', 'rubbish', 'recycling'],
    'parcels': ['parcel', 'packages', 'deliveries', 'delivery', 'post'],
    'sun_moon': ['sunrise', 'sunset'],
    'air_quality': ['air quality'],
    'meals': ['meals', 'dinner', 'menu'],
    'timers': ['timer'],
    'tv': ['television', 'telly'],
    'unifi_health': ['network', 'unifi', 'wifi'],
    'unifi_presence': ['network', 'unifi'],
    'unifi_devices': ['network', 'wifi'],
    'unifi_clients': ['unifi', 'wifi'],
    'unifi_throughput': ['network', 'unifi', 'internet'],
    'unifi_isp': ['network', 'unifi', 'internet'],
    'speedtest': ['internet'],
    'homey': ['smart home'],
    'homey_room': ['smart home'],
    'homey_house': ['smart home'],
    'homey_lights': ['smart home'],
    'home_assistant': ['smart home'],
    'ha_bridge': ['bridge', 'console', 'lcars', 'rooms'],
  };

  static const _konami = 'up up down down left right left right';

  /// Words that ask for a tile brought close rather than its page: "the
  /// news closer", "zoom in on the calendar", "make the weather bigger".
  static const _closer = {
    'closer', 'bigger', 'larger', 'enlarge', 'zoom', 'magnify', 'expand', //
  };

  /// What comes with them and means nothing more: "zoom in", "make it
  /// bigger", "up close".
  static const _closerFiller = {'in', 'into', 'make', 'up', 'close', 'it'};

  /// Words that ask without saying what for.
  static const _asking = {
    'show', 'open', 'go', 'switch', 'display', 'see', 'view', 'bring', //
    'give', 'take', 'put', 'turn', 'get', 'find', 'load', 'want', 'like',
  };

  /// Words that carry nothing: "show me the stocks, please".
  static const _filler = {
    'the', 'a', 'an', 'my', 'me', 'us', 'our', 'please', 'to', 'of', 'on', //
    'and', 'for', 'with', 'i', 'id', 'would', 'can', 'could', 'you',
    'widget', 'widgets', 'tile', 'tiles', 'screen', 'panel', 'now', 'over',
  };

  static const _numbers = {
    'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, //
    'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11, 'twelve': 12,
    'first': 1, 'second': 2, 'third': 3, 'fourth': 4, 'fifth': 5, 'sixth': 6,
    'seventh': 7, 'eighth': 8, 'ninth': 9, 'tenth': 10, 'eleventh': 11,
    'twelfth': 12,
    // What a recogniser makes of them often enough to be worth knowing.
    'won': 1, 'too': 2, 'for': 4, 'ate': 8,
  };

  /// What is said, less the asking, to what it does. Looked up before any
  /// page or widget, so "photos" is always the albums and never a Photo tile.
  static const Map<String, VoiceAction> _fixed = {
    'next': VoiceTurnPage(1),
    'next page': VoiceTurnPage(1),
    'next one': VoiceTurnPage(1),
    'forward': VoiceTurnPage(1),
    'forwards': VoiceTurnPage(1),
    'page forward': VoiceTurnPage(1),
    'previous': VoiceTurnPage(-1),
    'previous page': VoiceTurnPage(-1),
    'previous one': VoiceTurnPage(-1),
    'last page': VoiceTurnPage(-1),
    'page back': VoiceTurnPage(-1),
    'back page': VoiceTurnPage(-1),
    'back one': VoiceTurnPage(-1),
    'back one page': VoiceTurnPage(-1),
    'backwards': VoiceTurnPage(-1),
    // Every page at once. "Show me all the pages" is "all pages" by the
    // time the asking and the filler are gone.
    'all pages': VoiceOverview(),
    'every page': VoiceOverview(),
    'overview': VoiceOverview(),
    'page overview': VoiceOverview(),
    'zoom out': VoiceOverview(),
    'back': VoiceGo(VoicePlace.back),
    'close': VoiceGo(VoicePlace.back),
    'close that': VoiceGo(VoicePlace.back),
    'close it': VoiceGo(VoicePlace.back),
    'close this': VoiceGo(VoicePlace.back),
    'exit': VoiceGo(VoicePlace.back),
    'photos': VoiceGo(VoicePlace.photos),
    'photographs': VoiceGo(VoicePlace.photos),
    'albums': VoiceGo(VoicePlace.photos),
    'photo albums': VoiceGo(VoicePlace.photos),
    'home': VoiceGo(VoicePlace.photos),
    'dashboard': VoiceGo(VoicePlace.dashboard),
    'remote': VoiceGo(VoicePlace.remote),
    'remote control': VoiceGo(VoicePlace.remote),
    'remote panel': VoiceGo(VoicePlace.remote),
    'tv remote': VoiceGo(VoicePlace.remote),
    'television remote': VoiceGo(VoicePlace.remote),
    'forecast': VoiceGo(VoicePlace.forecast),
    'weather forecast': VoiceGo(VoicePlace.forecast),
    // The day at a glance, read out. As heard less the asking and the
    // filler: "what's my day" is "whats day", "what's on today" "whats
    // today".
    'day': VoiceGo(VoicePlace.today),
    'today': VoiceGo(VoicePlace.today),
    'whats day': VoiceGo(VoicePlace.today),
    'whats today': VoiceGo(VoicePlace.today),
    'what is today': VoiceGo(VoicePlace.today),
    'whats happening today': VoiceGo(VoicePlace.today),
    'what is happening today': VoiceGo(VoicePlace.today),
    'whats plan': VoiceGo(VoicePlace.today),
    'whats plan today': VoiceGo(VoicePlace.today),
    'hows day looking': VoiceGo(VoicePlace.today),
    'how is day looking': VoiceGo(VoicePlace.today),
    'hows day': VoiceGo(VoicePlace.today),
    'whats day looking': VoiceGo(VoicePlace.today),
    'what is day looking': VoiceGo(VoicePlace.today),
    'what is day': VoiceGo(VoicePlace.today),
    'whats day look': VoiceGo(VoicePlace.today),
    'plan today': VoiceGo(VoicePlace.today),
    'day ahead': VoiceGo(VoicePlace.today),
    'briefing': VoiceGo(VoicePlace.today),
    'brief': VoiceGo(VoicePlace.today),
    'daily briefing': VoiceGo(VoicePlace.today),
    'morning briefing': VoiceGo(VoicePlace.today),
    'rundown': VoiceGo(VoicePlace.today),
    'run down': VoiceGo(VoicePlace.today),
    'good morning': VoiceGo(VoicePlace.today),
    // The music. "Play", "pause", "stop" and "skip" on their own are the
    // music's; the pages are held and let go with "hold" and "resume".
    // The radio, by name; a station by its own name is "play" and the name,
    // worked out in _resolve.
    'play radio': VoiceRadio(VoiceRadioAsk.play),
    'start radio': VoiceRadio(VoiceRadioAsk.play),
    'listen radio': VoiceRadio(VoiceRadioAsk.play),
    'stop radio': VoiceRadio(VoiceRadioAsk.stop),
    'radio off': VoiceRadio(VoiceRadioAsk.stop),
    'off radio': VoiceRadio(VoiceRadioAsk.stop),
    'pause radio': VoiceRadio(VoiceRadioAsk.stop),
    'resume radio': VoiceRadio(VoiceRadioAsk.play),
    'next station': VoiceRadio(VoiceRadioAsk.next),
    'change station': VoiceRadio(VoiceRadioAsk.next),
    'previous station': VoiceRadio(VoiceRadioAsk.previous),
    'last station': VoiceRadio(VoiceRadioAsk.previous),
    'station before': VoiceRadio(VoiceRadioAsk.previous),
    'play': VoiceMusic(VoiceMusicAsk.play),
    'play music': VoiceMusic(VoiceMusicAsk.play),
    'play spotify': VoiceMusic(VoiceMusicAsk.play),
    'play song': VoiceMusic(VoiceMusicAsk.play),
    'play something': VoiceMusic(VoiceMusicAsk.play),
    'resume music': VoiceMusic(VoiceMusicAsk.play),
    'start music': VoiceMusic(VoiceMusicAsk.play),
    'unpause': VoiceMusic(VoiceMusicAsk.play),
    'pause': VoiceMusic(VoiceMusicAsk.pause),
    'pause music': VoiceMusic(VoiceMusicAsk.pause),
    'pause spotify': VoiceMusic(VoiceMusicAsk.pause),
    'pause song': VoiceMusic(VoiceMusicAsk.pause),
    'pause it': VoiceMusic(VoiceMusicAsk.pause),
    'stop': VoiceMusic(VoiceMusicAsk.pause),
    'stop music': VoiceMusic(VoiceMusicAsk.pause),
    'stop spotify': VoiceMusic(VoiceMusicAsk.pause),
    'stop playing': VoiceMusic(VoiceMusicAsk.pause),
    'stop it': VoiceMusic(VoiceMusicAsk.pause),
    'skip': VoiceMusic(VoiceMusicAsk.next),
    'skip this': VoiceMusic(VoiceMusicAsk.next),
    'skip it': VoiceMusic(VoiceMusicAsk.next),
    'skip song': VoiceMusic(VoiceMusicAsk.next),
    'skip track': VoiceMusic(VoiceMusicAsk.next),
    'skip this one': VoiceMusic(VoiceMusicAsk.next),
    'skip this song': VoiceMusic(VoiceMusicAsk.next),
    'skip this track': VoiceMusic(VoiceMusicAsk.next),
    'next song': VoiceMusic(VoiceMusicAsk.next),
    'next track': VoiceMusic(VoiceMusicAsk.next),
    'next tune': VoiceMusic(VoiceMusicAsk.next),
    'previous song': VoiceMusic(VoiceMusicAsk.previous),
    'previous track': VoiceMusic(VoiceMusicAsk.previous),
    'last song': VoiceMusic(VoiceMusicAsk.previous),
    'last track': VoiceMusic(VoiceMusicAsk.previous),
    'skip back': VoiceMusic(VoiceMusicAsk.previous),
    'song before': VoiceMusic(VoiceMusicAsk.previous),
    'volume up': VoiceMusic(VoiceMusicAsk.louder),
    'it up': VoiceMusic(VoiceMusicAsk.louder),
    'music up': VoiceMusic(VoiceMusicAsk.louder),
    'louder': VoiceMusic(VoiceMusicAsk.louder),
    'volume down': VoiceMusic(VoiceMusicAsk.quieter),
    'it down': VoiceMusic(VoiceMusicAsk.quieter),
    'music down': VoiceMusic(VoiceMusicAsk.quieter),
    'quieter': VoiceMusic(VoiceMusicAsk.quieter),
    'mute': VoiceMusic(VoiceMusicAsk.mute),
    'mute music': VoiceMusic(VoiceMusicAsk.mute),
    'mute it': VoiceMusic(VoiceMusicAsk.mute),
    'unmute': VoiceMusic(VoiceMusicAsk.unmute),
    'unmute music': VoiceMusic(VoiceMusicAsk.unmute),
    'unmute it': VoiceMusic(VoiceMusicAsk.unmute),
    'pause pages': VoicePausePages(true),
    'hold': VoicePausePages(true),
    'hold page': VoicePausePages(true),
    'hold this page': VoicePausePages(true),
    'stay here': VoicePausePages(true),
    'stay this page': VoicePausePages(true),
    'stop turning': VoicePausePages(true),
    'resume': VoiceMusic(VoiceMusicAsk.resume),
    'resume pages': VoicePausePages(false),
    'carry': VoicePausePages(false),
    'continue': VoicePausePages(false),
    'start turning': VoicePausePages(false),
    'camera': VoiceCamera(true),
    'hide camera': VoiceCamera(false),
    'close camera': VoiceCamera(false),
  };

  /// [heard] as words: lower case, no punctuation, "&" spoken as "and".
  static List<String> words(String heard) => heard
      .toLowerCase()
      .replaceAll('&', ' and ')
      .replaceAll(RegExp('[’\']'), '')
      .replaceAll(RegExp('[^a-z0-9]+'), ' ')
      .trim()
      .split(' ')
      .where((w) => w.isNotEmpty)
      .toList();

  /// The words of [text] that say what is meant.
  static List<String> _meaning(String text) => [
    for (final w in words(text))
      if (!_filler.contains(w) && w != 'page' && w != 'pages') w,
  ];

  /// [heard] without the wake words in front, for something that wants
  /// only the request — Home Assistant's Assist, which would make nothing
  /// of "hey canvas turn on the lamp". As the listener finds them — see
  /// [WakeWord.ends]; "hey canvas" unless [wake] says otherwise.
  /// Heard without them — said after a pause — it is all request. The rest
  /// is left as it was heard, "what's" and all: Assist reads it as written.
  static String afterWake(String heard, {WakeWord? wake}) {
    var ends = (wake ?? WakeWord()).ends(heard);
    // As many of the words as heard as make up the wake words.
    final heardAs = heard.trim().split(RegExp(r'\s+'));
    var dropped = 0;
    while (ends > 0 && dropped < heardAs.length) {
      ends -= words(heardAs[dropped++]).length;
    }
    return heardAs
        .sublist(dropped)
        .join(' ')
        .replaceFirst(RegExp(r'^[^A-Za-z0-9]+'), '');
  }

  /// What [heard] asks for, or null when it asks for nothing known.
  ///
  /// The listener passes the wake words on with the rest, and what a
  /// recogniser makes of "hey canvas" can be anything — "hacambus", once.
  /// So when the whole of it means nothing, the start is given up a word at
  /// a time: the command is whatever the end of it says.
  ///
  /// With [guessPages] false, nothing is taken for a page or a tile by its
  /// name: what is left is for the add-ons to hear first ("take notes" is
  /// the Note taker's, not the Notes page), and asked again after.
  VoiceAction? resolve(String heard, {bool guessPages = true}) {
    final said = words(heard);
    // The directions are enough: "B, A" is two letters, and a recogniser
    // makes "be a", "bee hay" or nothing of them.
    if (said.join(' ').contains(_konami)) return const VoiceKonami();
    final request = words(afterWake(heard, wake: wake));
    final home = _homeOf(request);
    if (home != null) return home;
    final pages = guessPages && !_forElsewhere(request);
    for (var from = 0; from < said.length; from++) {
      final action = _resolve(said.sublist(from), pages: pages);
      if (action != null) return action;
    }
    return null;
  }

  /// A routine, or the TV or the lights switched, in [request]: what was
  /// said after the wake words.
  ///
  /// On the request as a whole, never on what is left of it with words
  /// given up from the front, as [resolve] does for pages: "bedroom TV off",
  /// said after a pause, would end as "TV off" and switch the other
  /// television. The listener passes nothing on without the wake words
  /// made out, so there is no misheard "hey canvas" to give up here.
  VoiceAction? _homeOf(List<String> request) {
    var said = request;
    while (said.isNotEmpty && wake.isWakeWord(said.first)) {
      said = said.sublist(1);
    }
    if (said.isEmpty) return null;
    for (final routine in routines) {
      if (routine.answersTo(said, words)) return VoiceRoutine(routine);
    }
    final level = _artMatrixLevelOf(said);
    if (level != null) return level;
    final mute = _artMatrixMuteOf(said);
    if (mute != null) return mute;
    said = _tvNamed(said);
    return _tvAppOf(said) ??
        _tvInputOf(said) ??
        _switchOf(said, switchables: switchables) ??
        _tellOf(said);
  }

  static const _tellWords = {
    'weather': TellTopic.weather, 'forecast': TellTopic.weather, //
    'rain': TellTopic.weather, 'raining': TellTopic.weather,
    'temperature': TellTopic.temperature, 'temp': TellTopic.temperature,
    'hot': TellTopic.temperature, 'cold': TellTopic.temperature,
    'warm': TellTopic.temperature,
    'headlines': TellTopic.headlines, 'headline': TellTopic.headlines,
    'news': TellTopic.headlines,
  };

  /// Those that ask by themselves, with nothing said around them. "News" and
  /// "forecast" alone go to where those are shown, as they always have.
  static const _tellAlone = {'weather', 'temperature', 'temp', 'headlines'};

  /// What asks for it to be told, not shown.
  static const _tellAsking = {
    'what', 'whats', 'how', 'hows', 'is', 'will', 'tell', 'read', 'say', //
    'give', 'hear', 'any',
  };

  /// What may come with it and changes nothing. Anything else said — a room,
  /// "indoors", another town — makes it Home Assistant's to answer.
  static const _tellLoose = {
    ..._tellAsking, 'like', 'it', 'its', 'be', 'going', 'gonna', 'out', //
    'outside', 'aloud', 'loud', 'today', 'todays', 'tonight', 'this',
    'morning', 'afternoon', 'evening', 'current', 'currently', 'right',
    'latest', 'main', 'top', 'in', 'are', 'there', 'let', 'about', 'do',
    'looking', 'at', 'moment', 'from', 'get',
  };

  static const _weekdays = [
    'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', //
    'sunday',
  ];

  /// The weather, the temperature or the headlines, asked for in [said] and
  /// nothing else with it.
  VoiceTell? _tellOf(List<String> said) {
    TellTopic? topic;
    var alone = false;
    var asking = false;
    var day = 0;
    final rest = <String>[];
    for (final w in said) {
      final about = _tellWords[w];
      final weekday = _weekdays.indexOf(w.replaceFirst(RegExp(r's$'), ''));
      if (about != null) {
        // "News headlines", "weather forecast"; but not two things.
        if (topic != null && topic != about) return null;
        topic = about;
        alone = alone || _tellAlone.contains(w);
      } else if (w == 'tomorrow' || w == 'tomorrows') {
        day = 1;
      } else if (weekday >= 0) {
        day = (weekday + 1 - _now.weekday) % 7;
      } else if (_tellLoose.contains(w)) {
        asking = asking || _tellAsking.contains(w);
      } else if (!_filler.contains(w)) {
        rest.add(w);
      }
    }
    if (topic == null) return null;
    // "Weather forecast" on its own is the full-screen one, by its name.
    if (!asking && (!alone || said.contains('forecast'))) return null;
    if (rest.isEmpty) return VoiceTell(topic, day: day);
    if (topic != TellTopic.headlines) return null;
    // "The tech headlines": a topic of the News tile's, by its name.
    for (final name in _newsTopics()) {
      if (words(name).join(' ') == rest.join(' ')) {
        return VoiceTell(topic, about: name);
      }
    }
    return null;
  }

  Iterable<String> _newsTopics() => {
    for (final w in widgets)
      if (w.type == 'news')
        for (final s in NewsSource.listedIn(w.options))
          if (s.topic.isNotEmpty) s.topic,
  };

  static const _tvWords = {'tv', 'television', 'telly', 'tele', 'telley'};
  static const _lightWords = {'light', 'lights'};

  /// [said] with the television's other names as "tv" — "the smart TV", "the
  /// Hisense", which a recogniser may make "high sense" — and what it may
  /// make of "HDMI 2" and "AV" put right.
  static List<String> _tvNamed(List<String> said) => said
      .join(' ')
      .replaceAll(
        RegExp(r'\b(hi|high|hy) ?(sense|sence|sens)\b|\bhissense\b'),
        'hisense',
      )
      .replaceAllMapped(
        RegExp(r'\b(?:smart |hisense )+(tv|television|telly|tele|telley)\b'),
        (m) => m[1]!,
      )
      .replaceAll(RegExp(r'\bhisense\b'), 'tv')
      .replaceAllMapped(
        RegExp(r'\bh ?d ?m ?i(?: ?([0-9]))?\b'),
        (m) => 'hdmi ${m[1] ?? ''}'.trim(),
      )
      .replaceAll(RegExp(r'\ba v\b'), 'av')
      .split(' ');

  /// Words that open an app, and nothing else here.
  static const _appOpening = {'open', 'launch', 'load', 'run', 'app'};

  /// What else may ask for one: "watch HBO Max", "put HBO Max on".
  static const _appAsking = {
    'watch',
    'play',
    'start',
    'put',
    'turn',
    'switch',
    'go',
    'show',
    'bring',
  };

  /// "Open HBO Max", "put YouTube on the TV", "watch All Media on the
  /// bedroom TV": one of [tvApps]. Names are compared run together, as a
  /// recogniser may part them: "all media", "H B O Max".
  ///
  /// YouTube needs the TV said with it, as the panel plays that itself. An
  /// app called "My TV" needs "open" or "app": "turn my TV on" is the
  /// television. Null for anything else said with one.
  VoiceTvApp? _tvAppOf(List<String> said) {
    if (tvApps.isEmpty) return null;
    final box = {...words(tvBox), 'google'};
    bool loose(String w) =>
        _asking.contains(w) ||
        _filler.contains(w) ||
        _tvWords.contains(w) ||
        _appOpening.contains(w) ||
        _appAsking.contains(w) ||
        const {'up', 'in', 'onto'}.contains(w) ||
        box.contains(w);
    (VoiceTvApp, int)? best;
    for (final MapEntry(key: name, value: app) in tvApps.entries) {
      final want = words(name).join();
      if (want.isEmpty) continue;
      final tvLike =
          _tvNamed(
            words(name),
          ).every((w) => _tvWords.contains(w) || _filler.contains(w)) ||
          RegExp(r'^my(tv|telly|television)$').hasMatch(want);
      for (var i = 0; i < said.length; i++) {
        for (var end = i + 1; end <= said.length; end++) {
          final got = said.sublist(i, end).join();
          if (got.length > want.length) break;
          if (got != want) continue;
          final rest = [...said.take(i), ...said.skip(end)];
          if (!rest.every(loose)) continue;
          final onTv = rest.any(_tvWords.contains);
          final opening = rest.any(_appOpening.contains);
          final ok = tvLike
              ? opening
              : onTv ||
                    (want != 'youtube' &&
                        (opening || rest.any(_appAsking.contains)));
          if (ok && (best == null || want.length > best.$2)) {
            best = (VoiceTvApp(name, app), want.length);
          }
        }
      }
    }
    return best?.$1;
  }

  static const _inputWords = {'input', 'inputs', 'source', 'sources'};

  /// What may come with an input's name, besides the asking and the filler.
  static const _inputLoose = {
    'change', 'set', 'select', 'choose', 'use', 'swap', 'flip', 'watch', //
    'onto', 'in', 'back', 'it', 'port', 'number', 'socket',
  };

  /// An input's number, as it may be heard after "HDMI".
  static const _inputNumbers = {
    '1': 1, 'one': 1, 'won': 1, //
    '2': 2, 'two': 2, 'to': 2, 'too': 2,
    '3': 3, 'three': 3, 'free': 3, 'tree': 3,
    '4': 4, 'four': 4, 'for': 4,
    '5': 5, 'five': 5,
  };

  /// What the aerial's own input, only "TV" to the set, is called.
  static const _liveTv = {
    'live tv', 'live television', 'aerial', 'antenna', 'tuner', 'freeview', //
  };

  /// "Switch the TV to HDMI 2", "HDMI one", "change the input to the
  /// PlayStation": the television put on one of [tvInputs]. An input's name
  /// alone is not enough, as the device on it may be asked for other things:
  /// "turn the bedroom TV on". "Change the TV input", with none named, is the
  /// remote, which has them all. Null for anything else said with it.
  VoiceAction? _tvInputOf(List<String> said) {
    if (tvInputs.isEmpty) return null;
    bool loose(List<String> rest) => rest.every(
      (w) =>
          _asking.contains(w) ||
          _filler.contains(w) ||
          _tvWords.contains(w) ||
          _inputWords.contains(w) ||
          _inputLoose.contains(w),
    );
    final hdmi = said.indexOf('hdmi');
    if (hdmi >= 0) {
      var at = hdmi + 1;
      while (at < said.length &&
          const {'input', 'port', 'number', 'socket'}.contains(said[at])) {
        at++;
      }
      final number = at < said.length ? _inputNumbers[said[at]] : null;
      if (number == null) return null;
      if (!loose([...said.take(hdmi), ...said.skip(at + 1)])) return null;
      for (final input in tvInputs) {
        if (words(input.name).join() == 'hdmi$number') {
          return VoiceTvInput(input);
        }
      }
      return null;
    }

    // The longest name said: "PlayStation 5" before "PlayStation".
    (TvSource, int)? best;
    for (final input in tvInputs) {
      final live = _tvWords.contains(input.name.trim().toLowerCase());
      for (final name in {
        if (live) ..._liveTv else input.name,
        input.deviceName,
      }) {
        final want = _tvNamed(words(name));
        // Not a name that is only "tv" or "HDMI 1": those are read above.
        if (want.join().isEmpty || loose(want) || want.first == 'hdmi') {
          continue;
        }
        for (var i = 0; i + want.length <= said.length; i++) {
          final end = i + want.length;
          if (!listEquals(said.sublist(i, end), want)) continue;
          final before = said.sublist(0, i);
          final rest = [...before, ...said.sublist(end)];
          if (!loose(rest)) continue;
          if (!(live && _liveTv.contains(name))) {
            bool ofTv(String w) =>
                _tvWords.contains(w) || _inputWords.contains(w);
            if (!rest.any(ofTv)) continue;
            while (before.isNotEmpty &&
                const {'the', 'my', 'a'}.contains(before.last)) {
              before.removeLast();
            }
            final joined =
                before.isNotEmpty &&
                (const {'to', 'onto'}.contains(before.last) ||
                    _inputWords.contains(before.last) ||
                    // "Put the TV on the PlayStation", but not "turn on the
                    // bedroom TV and the TV".
                    (before.last == 'on' && before.any(ofTv)));
            final named = end < said.length && _inputWords.contains(said[end]);
            if (!joined && !named) continue;
          }
          if (best == null || want.length > best.$2) {
            best = (input, want.length);
          }
        }
      }
    }
    if (best != null) return VoiceTvInput(best.$1);
    return said.any(_inputWords.contains) && loose(said)
        ? const VoiceGo(VoicePlace.remote)
        : null;
  }

  /// The Art Matrix by name: "art matrix", made one word by
  /// [_artMatrixJoined], and "Arty", its name on the network, as a
  /// recogniser may spell it. "Art" or "matrix" on its own is neither.
  static const _artMatrixWords = {'artmatrix', 'arty', 'artie', 'artys'};

  /// What may come with them in a switching, besides the asking and the
  /// filler: "power off the TV", "shut all the lights off in the house".
  ///
  /// Not "upstairs" or "downstairs": "the lights upstairs" are some of them,
  /// and Home Assistant knows which floor is which. Taken as all of them, as
  /// they once were, they switched off every light in the house.
  static const _switchLoose = {
    'all', 'every', 'both', 'power', 'shut', 'in', 'house', 'everywhere', //
    'whole', 'home', 'them', 'it',
  };

  /// "Turn the TV off", "lights on", "switch off the telly and the lights":
  /// the TV, the lights or both, on or off. Null for anything else said
  /// with them — a room, a name, a number — which is Home Assistant's to
  /// make sense of: "turn off the lounge lights", "the TV volume up".
  static VoiceSwitch? _switchOf(
    List<String> said, {
    List<Switchable> switchables = const [],
  }) {
    // "P C", as a recogniser may spell it out.
    said = [
      for (var i = 0; i < said.length; i++)
        if (said[i] == 'p' && i + 1 < said.length && said[i + 1] == 'c')
          'pc'
        else if (!(said[i] == 'c' && i > 0 && said[i - 1] == 'p'))
          said[i],
    ];
    said = _artMatrixJoined(said);
    // Each one's own name, word by word — "the omarchy PC" — by its
    // switchable's id and the name as heard.
    final named = <(String, String), Set<String>>{
      for (final s in switchables)
        for (final n in s.names)
          if (words(n).isNotEmpty) (s.id, words(n).join(' ')): words(n).toSet(),
    };
    final nameWords = <String>{};
    // The switchables said by a word of their own: "the PC".
    final saidOthers = <String>{};
    final on = said.contains('on');
    // "Lights out", "kill the lights".
    final off = said.any(const {'off', 'out', 'kill'}.contains);
    if (on == off) return null;
    final things = <HomeThing>{};
    for (final w in said) {
      final other = switchables.where((s) => s.words.contains(w)).firstOrNull;
      if (_tvWords.contains(w)) {
        things.add(HomeThing.tv);
      } else if (_lightWords.contains(w)) {
        things.add(HomeThing.lights);
      } else if (_artMatrixWords.contains(w)) {
        things.add(HomeThing.artMatrix);
      } else if (other != null) {
        saidOthers.add(other.id);
      } else if (named.values.any((name) => name.contains(w))) {
        nameWords.add(w);
      } else if (!const {'on', 'off', 'out', 'kill'}.contains(w) &&
          !_asking.contains(w) &&
          !_filler.contains(w) &&
          !_switchLoose.contains(w)) {
        return null;
      }
    }
    // The one the most of whose name was said: "the kids laptop" is the
    // kids', not whichever laptop's name came first. Two as good — "the
    // laptop", with two — is neither, rather than a guess at one.
    (String, String)? picked;
    if (nameWords.isNotEmpty) {
      var best = 0;
      var tied = false;
      for (final MapEntry(:key, :value) in named.entries) {
        final heard = value.intersection(nameWords).length;
        if (heard > best) {
          best = heard;
          picked = key;
          tied = false;
        } else if (heard == best) {
          tied = true;
        }
      }
      if (tied) return null;
    }
    // A name made of the switchable's own words — a computer called
    // "Desktop" — counts when the whole of it was said: "turn the desktop
    // off" is that one, not whichever was heard from last. Part of a name
    // does not: "the computer" is not the "Kids Computer" for that.
    if (picked == null) {
      final whole = [
        for (final MapEntry(:key, :value) in named.entries)
          if (saidOthers.contains(key.$1) && value.every(said.contains))
            (key, value.length),
      ]..sort((a, b) => b.$2.compareTo(a.$2));
      if (whole.isNotEmpty &&
          (whole.length == 1 || whole[0].$2 > whole[1].$2)) {
        picked = whole.first.$1;
      }
    }
    // A name with something else, and not its own word ("PC"): a name like
    // any other — "the office lights" — for Home Assistant.
    if (picked != null &&
        !saidOthers.contains(picked.$1) &&
        (things.isNotEmpty || saidOthers.isNotEmpty)) {
      return null;
    }
    final others = <String, String?>{
      for (final id in saidOthers) id: null,
      if (picked != null) picked.$1: picked.$2,
    };
    return things.isEmpty && others.isEmpty
        ? null
        : VoiceSwitch(things, on: on, others: others);
  }

  /// [said] with "art matrix" — "art matrix's" too — as the one word
  /// "artmatrix".
  static List<String> _artMatrixJoined(List<String> said) {
    bool matrix(String w) => w == 'matrix' || w == 'matrixs';
    bool art(String w) => _artHeard.contains(w);
    return [
      for (var i = 0; i < said.length; i++)
        if (art(said[i]) && i + 1 < said.length && matrix(said[i + 1]))
          'artmatrix'
        else if (!(matrix(said[i]) && i > 0 && art(said[i - 1])))
          said[i],
    ];
  }

  /// "Art", and what it was heard as before "matrix" at the panel: "the R
  /// matrix", "the old matrix", "the arm matrix".
  static const _artHeard = {'art', 'r', 'arm', 'old'};

  /// Words that say a level is wanted, not some other number.
  static const _levelSaid = {
    'brightness', 'bright', 'level', 'percent', 'cent', 'set', 'dim', //
    'brighten',
  };

  /// What may come with the Art Matrix and a level, besides the asking and
  /// the filler: "set the Art Matrix brightness to 40 per cent", "Arty up
  /// to eighty".
  static const _levelLoose = {
    ..._levelSaid, 'per', 'change', 'make', 'at', 'up', 'down', //
  };

  /// "Art Matrix brightness 40", "set the Art Matrix to forty percent": the
  /// Art Matrix and one level, 1 to 100, with nothing else said — another
  /// thing, "off", a room. Null otherwise, for [_switchOf] or Home Assistant.
  /// A number said only after "to" or "at" needs nothing more to be a level:
  /// "turn the Art Matrix to 40".
  static VoiceArtMatrixBrightness? _artMatrixLevelOf(List<String> said) {
    said = _artMatrixJoined(said);
    if (!said.any(_artMatrixWords.contains)) return null;
    int? level;
    var at = -1;
    for (var i = 0; i < said.length; i++) {
      if (!_isLevelWord(said[i])) continue;
      // Two numbers: no telling which is meant.
      if (level != null) return null;
      var end = i;
      while (end + 1 < said.length && _isLevelWord(said[end + 1])) {
        end++;
      }
      level = _spokenLevel(said.sublist(i, end + 1));
      if (level == null) return null;
      at = i;
      i = end;
    }
    if (level == null) return null;
    final asked =
        said.any(_levelSaid.contains) ||
        (at > 0 && (said[at - 1] == 'to' || said[at - 1] == 'at'));
    if (!asked) return null;
    for (final w in said) {
      if (!_artMatrixWords.contains(w) &&
          !_isLevelWord(w) &&
          !_levelLoose.contains(w) &&
          !_asking.contains(w) &&
          !_filler.contains(w)) {
        return null;
      }
    }
    return VoiceArtMatrixBrightness(level.clamp(1, 100));
  }

  /// Words that ask for the Art Matrix's sound muted: "mute Arty", "silence
  /// the Art Matrix", "Art Matrix, be quiet". Not "quieter", which is the
  /// music turned down.
  static const _muteSaid = {'mute', 'silence', 'quiet'};

  /// Its sound, said so that "off" and "on" are the sound's and not the
  /// display's: "turn the Art Matrix sound off", "Arty's sound back on".
  static const _soundWords = {'sound', 'sounds', 'audio', 'noise'};

  /// What may come with them, besides the asking and the filler: "turn the
  /// Art Matrix's sound back on again", "make Arty be quiet".
  static const _muteLoose = {'back', 'again', 'be', 'make', 'its', 'it'};

  /// "Mute the Art Matrix", "unmute Arty", "turn the Art Matrix sound off",
  /// "turn the Art Matrix's sound back on": its sound muted, or unmuted.
  /// Only with the Art Matrix named and nothing else said — another thing,
  /// a room, a number — so "mute" alone is still the music's and "mute the
  /// TV" is Home Assistant's. "Off" and "on" only with its sound said:
  /// "turn the Art Matrix off" is its display, for [_switchOf]. Null
  /// otherwise.
  static VoiceArtMatrixMute? _artMatrixMuteOf(List<String> said) {
    said = _artMatrixJoined(said);
    // "Un mute", as a recogniser may hear it.
    said = [
      for (var i = 0; i < said.length; i++)
        if (said[i] == 'un' && i + 1 < said.length && said[i + 1] == 'mute')
          'unmute'
        else if (!(said[i] == 'mute' && i > 0 && said[i - 1] == 'un'))
          said[i],
    ];
    if (!said.any(_artMatrixWords.contains)) return null;
    // More than the sound asked for: "turn on the Art Matrix and its
    // sound", "the Art Matrix on with sound" — the display too.
    if (said.contains('and') || said.contains('with')) return null;
    final mute = said.any(_muteSaid.contains);
    final unmute = said.contains('unmute');
    final off = said.contains('off');
    final bool muted;
    if (mute || unmute) {
      // Both, or "mute off": no telling which is meant.
      if (mute == unmute || off) return null;
      muted = mute;
    } else if (said.any(_soundWords.contains)) {
      // "Turn the sound off on the Art Matrix": with "off", an "on" just
      // before its name says where, not what.
      bool where(int i) {
        var next = i + 1;
        while (next < said.length && said[next] == 'the') {
          next++;
        }
        return off &&
            next < said.length &&
            _artMatrixWords.contains(said[next]);
      }

      final on = [
        for (var i = 0; i < said.length; i++)
          if (said[i] == 'on' && !where(i)) i,
      ].isNotEmpty;
      if (on == off) return null;
      muted = off;
    } else {
      return null;
    }
    for (final w in said) {
      if (!_artMatrixWords.contains(w) &&
          !_muteSaid.contains(w) &&
          w != 'unmute' &&
          !_soundWords.contains(w) &&
          w != 'off' &&
          !_muteLoose.contains(w) &&
          !_asking.contains(w) &&
          !_filler.contains(w)) {
        return null;
      }
    }
    return VoiceArtMatrixMute(muted);
  }

  /// Numbers as said, for a level — as `PhotoQuery` has them for a year.
  static const _levelOnes = {
    'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, //
    'seven': 7, 'eight': 8, 'nine': 9,
  };

  static const _levelTeens = {
    'ten': 10, 'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14, //
    'fifteen': 15, 'sixteen': 16, 'seventeen': 17, 'eighteen': 18,
    'nineteen': 19,
  };

  static const _levelTens = {
    'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50, 'sixty': 60, //
    'seventy': 70, 'eighty': 80, 'ninety': 90,
  };

  static bool _isLevelWord(String w) =>
      int.tryParse(w) != null ||
      _levelOnes.containsKey(w) ||
      _levelTeens.containsKey(w) ||
      _levelTens.containsKey(w) ||
      w == 'hundred';

  /// The number [said] is — "40", "forty", "forty five", "one hundred" —
  /// or null for words that make no one number: "two forty".
  static int? _spokenLevel(List<String> said) {
    if (said.length == 1) {
      final w = said.single;
      return int.tryParse(w) ??
          _levelOnes[w] ??
          _levelTeens[w] ??
          _levelTens[w] ??
          (w == 'hundred' ? 100 : null);
    }
    if (said.length == 2) {
      final tens = _levelTens[said[0]];
      final ones = _levelOnes[said[1]];
      if (tens != null && ones != null) return tens + ones;
      if (said[0] == 'one' && said[1] == 'hundred') return 100;
    }
    return null;
  }

  /// Words that start a question: "what's the weather" is asked, not a
  /// request for the page the weather is on.
  static const _questions = {
    'what', 'whats', 'how', 'hows', 'is', 'are', 'who', 'whos', 'where', //
    'when', 'why', 'will', 'does', 'do', 'did', 'tell',
  };

  /// Words that switch something: "lounge one off", "dim the lamp".
  static const _switching = {
    'off', 'set', 'dim', 'brighten', 'lock', 'unlock', 'add', //
  };

  /// Whether [said], without the wake words, is a question or a switching
  /// of something — for Home Assistant, should the panel have no command
  /// of its own by those words. Such a thing is never taken for a page,
  /// which any word of it might otherwise name: "what's the weather" is
  /// not the weather widget's page.
  static bool _forElsewhere(List<String> said) {
    if (said.isEmpty) return false;
    if (_questions.contains(said.first)) return true;
    if (said.any(_switching.contains)) return true;
    // "Turn the lounge lights", with no on or off, and "lounge lights on":
    // a light is never a page, though "lights" sounds like "flights". But
    // "turn to the lights" asks for one.
    if (said.any(_lightWords.contains)) {
      final verb = said.indexWhere(const {'turn', 'switch'}.contains);
      if (verb < 0
          ? said.last == 'on'
          : said.elementAtOrNull(verb + 1) != 'to') {
        return true;
      }
    }
    // "Turn the lamp on", "switch on the fan" — but not "switch to the
    // stocks" or "turn to page three", which are the panel's.
    return (said.first == 'turn' || said.first == 'switch') &&
        (said.last == 'on' || (said.length > 1 && said[1] == 'on'));
  }

  /// [heard] as Home Assistant's Assist should have it: without the wake
  /// words, and with what "turn" is most often misheard as at the start
  /// put right — "term lounge one off".
  static String forAssist(String heard, {WakeWord? wake}) {
    final request = afterWake(heard, wake: wake);
    return request.replaceFirst(
      RegExp(r'^(term|tern|turned|tum|tom)\b', caseSensitive: false),
      'turn',
    );
  }

  VoiceAction? _resolve(List<String> said, {bool pages = true}) {
    // The wake words themselves, heard as themselves.
    while (said.isNotEmpty && wake.isWakeWord(said.first)) {
      said = said.sublist(1);
    }
    final numbered = _numberedPage(said);
    if (numbered != null) return numbered;

    final asked = [
      for (final w in said)
        if (!_asking.contains(w) && !_filler.contains(w)) w,
    ];
    final named = _namedMusic(said);
    if (named != null) return named;
    if (asked.isEmpty) return null;
    final fixed =
        _fixed[asked.join(' ')] ??
        // "Play some music."
        _fixed[asked.where((w) => w != 'some').join(' ')] ??
        _fixed[asked.where((w) => w != 'page' && w != 'pages').join(' ')];
    if (fixed != null) return fixed;

    // "Photos of the beach", "a slideshow of Ellie": anything said with
    // photos is looked for in them, before it can be a page.
    final photos = _photosOf(said);
    if (photos != null) return photos;

    // "Let's cook the chasseur", "the pancake recipe", "recipes".
    final cook = _cookOf(said);
    if (cook != null) return cook;

    // "Turn the radio on": "on" is filler everywhere else.
    if (asked.length == 1 && asked.single == 'radio' && said.contains('on')) {
      return const VoiceRadio(VoiceRadioAsk.play);
    }
    // "Play Radio 4", "listen to six music" — but only a station there is:
    // "play the news" is still the news page.
    // "Resume StreamingSoundtracks" and "put Radio 4 on" are the same, and
    // "stop Radio 4" the radio off.
    final starts = _starts.contains(asked.first);
    if ((starts || _stops.contains(asked.first)) && asked.length > 1) {
      final name = asked.skip(1).where((w) => w != 'some').join(' ');
      if (stationFor(name) != null) {
        return starts
            ? VoiceRadio(VoiceRadioAsk.play, name)
            : const VoiceRadio(VoiceRadioAsk.stop);
      }
    }
    final whole = asked.where((w) => w != 'off' && w != 'some').join(' ');
    if ((said.first == 'put' || said.first == 'turn') &&
        stationFor(whole, whole: true) != null) {
      if (asked.contains('off')) return const VoiceRadio(VoiceRadioAsk.stop);
      if (said.contains('on')) return VoiceRadio(VoiceRadioAsk.play, whole);
    }

    if (!pages) return null;
    // "Bring the news closer", "the calendar up close": the tile, not only
    // its page. Said of nothing on the dashboard, it is left to be a page
    // or to go to Home Assistant, as it was before.
    final upClose = _closer.any(asked.contains) || _saidUpClose(asked);
    if (upClose) {
      final tile = _tileFor([
        for (final w in asked)
          if (!_closer.contains(w) &&
              !_closerFiller.contains(w) &&
              w != 'page' &&
              w != 'pages')
            w,
      ]);
      if (tile != null) return VoiceLiftTile(tile.page, tile.id);
    }
    final page = _pageFor(asked.where((w) => w != 'page' && w != 'pages'));
    return page == null ? null : VoiceShowPage(page);
  }

  /// Words that say photos are wanted.
  static const _photoWords = {
    'photo', 'photos', 'photograph', 'photographs', 'picture', 'pictures', //
    'pic', 'pics', 'snaps', 'snapshots', 'slideshow',
  };

  /// Photos asked for by what is in them, who, where or when: what was
  /// said around the word "photos", less the asking before it. Null when
  /// nothing is said but photos — "show the photos" is the albums — or
  /// when a tile is to be brought closer: "the photo bigger".
  static VoiceFindPhotos? _photosOf(List<String> said) {
    // "Slide show", as recognisers often hear it.
    final words = <String>[];
    for (final w in said) {
      if (w == 'show' && words.isNotEmpty && words.last == 'slide') {
        words.last = 'slideshow';
      } else {
        words.add(w);
      }
    }
    final at = words.indexWhere(_photoWords.contains);
    if (at < 0 || words.any(_closer.contains)) return null;
    // Before the word, only what follows the asking: "show me beach
    // photos" is the beach.
    var from = 0;
    for (var i = 0; i < at; i++) {
      if (_asking.contains(words[i]) || words[i] == 'play') from = i + 1;
    }
    while (from < at && _filler.contains(words[from])) {
      from++;
    }
    final asked = [...words.sublist(from, at), ...words.sublist(at + 1)];
    final meant = [
      for (final w in asked)
        if (!_filler.contains(w) &&
            !_asking.contains(w) &&
            !_photoWords.contains(w) &&
            !_photoLoose.contains(w))
          w,
    ];
    if (meant.isEmpty) return null;
    return VoiceFindPhotos(
      asked.join(' '),
      slideshow: words.contains('slideshow'),
    );
  }

  /// Words that say a recipe is wanted.
  static const _cookWords = {
    'cook', 'cooking', 'recipe', 'recipes', 'cookbook', 'cookery', //
  };

  /// What comes with them and says nothing about which: "let's cook
  /// something", "what can I cook".
  static const _cookLoose = {
    'lets', 'let', 'book', 'something', 'what', 'whats', 'can', 'could', //
    'shall', 'should', 'we', 'i', 'tonight', 'today', 'again', 'some', 'all',
    'saved', 'list', 'them', 'up', 'start', 'is', 'are', 'there', 'do', 'have',
  };

  /// A recipe asked for by name, or the book of them. Not "stop cooking",
  /// which an open recipe hears for itself.
  static VoiceCook? _cookOf(List<String> said) {
    if (!said.any(_cookWords.contains)) return null;
    if (said.any(
      const {'stop', 'close', 'exit', 'done', 'finished', 'timer'}.contains,
    )) {
      return null;
    }
    final name = [
      for (final w in said)
        if (!_cookWords.contains(w) &&
            !_cookLoose.contains(w) &&
            !_asking.contains(w) &&
            !_filler.contains(w))
          w,
    ];
    return VoiceCook(name.isEmpty ? null : name.join(' '));
  }

  /// What says nothing about which photos: "all the photos from...".
  static const _photoLoose = {
    'all', 'some', 'any', 'from', 'in', 'at', 'taken', 'by', 'start', //
    'play', 'videos', 'video', 'album', 'albums',
  };

  /// "Up close" or "close up", together, in [asked]: "close" on its own is
  /// "back".
  static bool _saidUpClose(List<String> asked) {
    for (var i = 0; i + 1 < asked.length; i++) {
      final pair = {asked[i], asked[i + 1]};
      if (pair.contains('up') && pair.contains('close')) return true;
    }
    return false;
  }

  /// "Page three", "the third page", "page number 3".
  VoiceAction? _numberedPage(List<String> said) {
    if (!said.contains('page')) return null;
    final rest = [
      for (final w in said)
        if (w != 'page' && w != 'number' && !_asking.contains(w))
          // "For" is filler, and also what "four" is often heard as.
          if (!_filler.contains(w) || _numbers.containsKey(w)) w,
    ];
    if (rest.length != 1) return null;
    final n = int.tryParse(rest.single) ?? _numbers[rest.single];
    if (n == null || n < 1 || n > pageCount) return null;
    return VoiceShowPage(n - 1);
  }

  /// Everything a page answers to: its name, and its widgets' names.
  Iterable<(int, List<String>)> _answersTo() sync* {
    final showing = visiblePages(pageCount, pages, _now).toSet();
    for (final (i, page) in pages.indexed) {
      if (!showing.contains(i)) continue;
      final name = _meaning(page.name);
      if (name.isNotEmpty) yield (i, name);
    }
    for (final w in widgets) {
      if (!showing.contains(w.page)) continue;
      for (final name in _namesOf(w)) {
        yield (w.page, name);
      }
    }
  }

  /// What [w] answers to: its name, its type, and its other names.
  Iterable<List<String>> _namesOf(DashboardWidgetConfig w) sync* {
    for (final phrase in [
      ?_nameOf(w.type),
      w.type.replaceAll('_', ' '),
      ...?aliases[w.type],
    ]) {
      final name = _meaning(phrase);
      if (name.isNotEmpty) yield name;
    }
  }

  /// The widget on a page showing now that answers best to [asked]; the
  /// earliest, by page and then by place in the list, between equals.
  DashboardWidgetConfig? _tileFor(Iterable<String> asked) {
    final want = asked.map(_stem).toList();
    if (want.isEmpty) return null;
    final showing = visiblePages(pageCount, pages, _now).toSet();
    DashboardWidgetConfig? best;
    var bestScore = 0;
    for (final w in widgets) {
      if (!showing.contains(w.page)) continue;
      for (final name in _namesOf(w)) {
        final score = _score(want, name.map(_stem).toList());
        if (score > bestScore ||
            (score == bestScore && score > 0 && w.page < best!.page)) {
          best = w;
          bestScore = score;
        }
      }
    }
    return best;
  }

  static const _starts = {'play', 'listen', 'start', 'resume', 'tune'};
  static const _stops = {'stop', 'pause'};

  /// Said with a player's name, what each asks of it. The rest of what can
  /// be said of music is in [_fixed].
  static const _ofPlayer = {
    'resume': VoiceMusicAsk.play,
    'start': VoiceMusicAsk.play,
    'continue': VoiceMusicAsk.play,
    'carry': VoiceMusicAsk.play,
    'listen': VoiceMusicAsk.play,
    'listen music': VoiceMusicAsk.play,
    'resume song': VoiceMusicAsk.play,
    'off': VoiceMusicAsk.pause,
    'music off': VoiceMusicAsk.pause,
    'off music': VoiceMusicAsk.pause,
    'next': VoiceMusicAsk.next,
    'previous': VoiceMusicAsk.previous,
    'back': VoiceMusicAsk.previous,
    'up': VoiceMusicAsk.louder,
    'down': VoiceMusicAsk.quieter,
  };

  /// "Play some music on Music Assistant", "pause Spotify", "skip this song
  /// on the phone", "play music on the bedroom TV": what is asked of the
  /// player named. Null when none is, or nothing a player does is asked.
  VoiceMusic? _namedMusic(List<String> said) {
    var rest = said;
    MusicName? service, speaker;
    for (final player in players) {
      if ((player.speaker ? speaker : service) != null) continue;
      for (final name in player.names) {
        final without = _without(rest, words(name));
        if (without == null) continue;
        rest = without;
        player.speaker ? speaker = player : service = player;
        break;
      }
    }
    final on = speaker ?? service;
    if (on == null) return null;
    const music = {'music', 'song', 'songs', 'track', 'tune', 'volume'};
    if (service == null && !rest.any(music.contains)) return null;
    final asked = [
      for (final w in rest)
        if (!_asking.contains(w) &&
            !_filler.contains(w) &&
            w != 'some' &&
            w != 'playing')
          w,
    ].join(' ');
    // "Turn Spotify on", "put some music on on Spotify".
    final switched =
        rest.contains('on') && (rest.contains('turn') || rest.contains('put'));
    final ask = (asked.isEmpty || asked == 'music') && switched
        ? VoiceMusicAsk.play
        : _ofPlayer[asked] ??
              switch (_fixed[asked]) {
                VoiceMusic(:final ask) => ask,
                _ => null,
              };
    return ask == null ? null : VoiceMusic(ask, on: on.id);
  }

  /// [said] less [name] and what joins it on — "on the" — or null when it is
  /// not in there.
  static List<String>? _without(List<String> said, List<String> name) {
    if (name.isEmpty) return null;
    for (var at = 0; at + name.length <= said.length; at++) {
      if (!listEquals(said.sublist(at, at + name.length), name)) continue;
      var from = at;
      bool before(Set<String> joins) =>
          from > 0 && joins.contains(said[from - 1]);
      while (before(const {'the', 'my', 'our'})) {
        from--;
      }
      // The "on" of "turn on Spotify" is what is asked, not a join.
      if (before(const {'on', 'in', 'from', 'with', 'using', 'via', 'to'}) &&
          !(from == 2 && (said.first == 'turn' || said.first == 'put'))) {
        from--;
      }
      return [...said.sublist(0, from), ...said.sublist(at + name.length)];
    }
    return null;
  }

  /// The stations of the dashboard's Radio tiles, in order.
  List<RadioStation> get radioStationsHere => [
    for (final w in widgets)
      if (w.type == 'radio') ...radioStationsFrom(w.options['stations']),
  ];

  /// The station [said] names: one of the Radio tiles' first, by any part
  /// of its name, then any in the catalogue by the whole of it — or "play
  /// the news" would be NPR News.
  /// StreamingSoundtracks and its sisters are always there to ask for, as
  /// their own tile plays them. With [whole], only a name said in full.
  RadioStation? stationFor(String said, {bool whole = false}) =>
      matchRadioStation(said, radioStationsHere, whole: whole) ??
      sevenStationNamed(said)?.radio ??
      matchRadioStation(said, radioStations, whole: true);

  /// Every phrase the dashboard answers to as it stands — for a listener
  /// that does better when told what it might hear.
  List<String> get phrases => {
    for (final (_, name) in _answersTo()) name.join(' '),
    ..._fixed.keys,
    for (final r in routines) ...r.phrases.map((p) => words(p).join(' ')),
  }.toList();

  /// The page that answers best to [asked]; the earliest, between equals.
  int? _pageFor(Iterable<String> asked) {
    final want = asked.map(_stem).toList();
    if (want.isEmpty) return null;
    int? best;
    var bestScore = 0;
    for (final (page, name) in _answersTo()) {
      final score = _score(want, name.map(_stem).toList());
      if (score > bestScore ||
          (score == bestScore && score > 0 && page < best!)) {
        best = page;
        bestScore = score;
      }
    }
    return best;
  }

  /// How well [want] names [name]: 4 said exactly, 3 said in part ("fuel"
  /// for Fuel prices), and one less for either when a word was only nearly
  /// right — recognisers mishear, and people misremember. 0 is no match.
  static int _score(List<String> want, List<String> name) {
    var near = false;
    for (final w in want) {
      if (name.contains(w)) continue;
      if (!name.any((n) => _nearly(w, n))) return 0;
      near = true;
    }
    final whole = want.length == name.length;
    return (whole ? 4 : 3) - (near ? 1 : 0);
  }

  /// Plurals said either way: "stock" and "stocks", "video" and "videos".
  static String _stem(String w) =>
      w.length > 3 && w.endsWith('s') && !w.endsWith('ss')
      ? w.substring(0, w.length - 1)
      : w;

  /// Whether [a] is [b] but for one slip — a letter wrong, missing, added
  /// or swapped with its neighbour. Only for words long enough that one
  /// letter is not most of the word.
  static bool _nearly(String a, String b) {
    if (a.length < 5 || b.length < 5) return false;
    if ((a.length - b.length).abs() > 1) return false;
    if (a.length == b.length) {
      final wrong = [
        for (var i = 0; i < a.length; i++)
          if (a[i] != b[i]) i,
      ];
      if (wrong.length == 1) return true;
      return wrong.length == 2 &&
          wrong[1] == wrong[0] + 1 &&
          a[wrong[0]] == b[wrong[1]] &&
          a[wrong[1]] == b[wrong[0]];
    }
    final long = a.length > b.length ? a : b;
    final short = a.length > b.length ? b : a;
    for (var i = 0; i < long.length; i++) {
      if (long.substring(0, i) + long.substring(i + 1) == short) return true;
    }
    return false;
  }
}
