import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';

import 'config/app_config.dart' show ShareInboxSettings;
import 'models/immich_models.dart';
import 'dashboard/live_preview.dart';
import 'dashboard/photo_backdrop.dart';
import 'dashboard/tile_renderer.dart';
import 'services/air_quality_service.dart';
import 'services/brightness_service.dart';
import 'services/main_volume_service.dart';
import 'services/bins_service.dart';
import 'services/carbon_service.dart';
import 'services/markets_service.dart';
import 'services/seven_fm.dart';
import 'services/tfl_service.dart';
import 'services/transitous_service.dart';
import 'services/planes_service.dart';
import 'services/tides_service.dart';
import 'services/traffic_cams_service.dart';
import 'services/fuel_service.dart';
import 'services/reminders_service.dart';
import 'services/chores_service.dart';
import 'services/govee_service.dart';
import 'services/addons.dart';
import 'services/app_updates.dart';
import 'services/code_widgets.dart';
import 'services/custom_widgets.dart';
import 'services/glowmarkt_service.dart';
import 'services/home_assistant_service.dart';
import 'services/art_matrix_service.dart';
import 'addons/addon_abilities.dart';
import 'addons/addon_starter.dart';
import 'addons/built_in.dart';
import 'services/device_channel.dart';
import 'services/home_control.dart';
import 'services/spoken_names.dart';
import 'services/homey_service.dart';
import 'services/radio_service.dart';
import 'services/radio_stations.dart';
import 'services/railcam_service.dart';
import 'services/rain_service.dart';
import 'services/notes_service.dart';
import 'services/shopping_service.dart';
import 'services/parcels_service.dart';
import 'services/timer_service.dart';
import 'services/timer_sounds.dart';
import 'dashboard/widgets/widgets.dart';
import 'services/audio_levels_service.dart';
import 'services/background_pause.dart';
import 'services/kiosk_browser.dart';
import 'services/kiosk_control_service.dart';
import 'services/kitchen.dart';
import 'services/floatplane_site.dart';
import 'services/nebula_site.dart';
import 'services/video_link.dart';
import 'services/video_player_service.dart';
import 'services/youtube_site.dart';
import 'services/yt_dlp.dart';
import 'services/camera_service.dart';
import 'services/article_reader.dart';
import 'services/config_service.dart';
import 'services/playback_source.dart';
import 'services/dashboard_service.dart';
import 'services/feed_service.dart';
import 'services/immich_service.dart';
import 'services/indoor_sensor_service.dart';
import 'services/link_outbox.dart';
import 'services/locked_folder_service.dart';
import 'services/media_cache.dart';
import 'services/meeting_recorder.dart';
import 'services/now_playing_service.dart';
import 'services/panel_link.dart';
import 'services/screen_idle_service.dart';
import 'services/routines.dart';
import 'services/voice_commands.dart';
import 'services/voice_service.dart';
import 'widgets/voice_indicator.dart';
import 'widgets/konami_overlay.dart';
import 'services/screen_state.dart';
import 'services/share_inbox_service.dart';
import 'services/social_notifier.dart';
import 'services/spoken_answers.dart';
import 'services/spotify_service.dart';
import 'services/lan_speedtest_service.dart';
import 'services/speedtest_service.dart';
import 'services/tts_service.dart';
import 'services/tv_service.dart';
import 'services/unifi_service.dart';
import 'services/weather_service.dart';
import 'widgets/module_bar.dart' show openLockedFolder;
import 'screens/about_screen.dart';
import 'screens/cook_screen.dart';
import 'dashboard/photos_tile.dart';
import 'screens/dashboard_screen.dart';
import 'dashboard/widgets/day_brief_sheet.dart';
import 'dashboard/widgets/weather_forecast_sheet.dart';
import 'dashboard/widgets/tv_remote_sheet.dart';
import 'dashboard/widgets/parcels_view.dart'
    show parcelDueNow, parcelName, parcelStage;
import 'screens/gallery_screen.dart';
import 'screens/locked_folder_screen.dart';
import 'screens/photo_search_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/slideshow_screen.dart';
import 'screens/video_player_screen.dart';
import 'widgets/camera_overlay.dart';
import 'widgets/incoming_share_overlay.dart';
import 'widgets/reading_bar.dart';
import 'widgets/multi_finger_gestures.dart';
import 'widgets/on_screen_keyboard.dart';
import 'widgets/now_playing_overlay.dart';
import 'widgets/video_overlay.dart';
import 'app_paths.dart';
import 'l10n/l10n.dart';
import 'theme.dart';
import 'dashboard/dashboard_theme.dart';
import 'look.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  // Before anything reads its settings: the project was ImmichKioskPi, and
  // its folders move to their new names on the first start after that.
  await AppPaths.migrate();
  // Big in-memory image budget — the Pi has 8 GB and revisited photos should
  // redisplay with no decode cost.
  HomeCanvasCache.configureImageCache();

  final config = ConfigService();
  await config.load();
  // Before anything is drawn, so the first frame is in the right language.
  await L10n.instance.use(config.config.language);

  final weather = WeatherService(config);
  unawaited(weather.refresh());

  // Indoor temperature, read from Home Assistant rather than scanned for.
  final indoor = IndoorSensorService();
  unawaited(indoor.start(config.config.homeAssistant));

  // Whether the screen is lit. While it is dark the kiosk rests: no
  // animation, no photo decoding, no polling for the screen's sake.
  final screen = ScreenState()..start();

  // Reads what the paired phone is playing over Bluetooth AVRCP.
  final nowPlaying = NowPlayingService()
    ..screen = screen
    ..preferAudioRouted = config.config.nowPlaying.playAudioHere;
  unawaited(nowPlaying.start());

  // Full playback control for a Spotify Premium account via the Web API,
  // shown in preference to the AVRCP source above whenever it has something
  // to show. A no-op until the one-time login is done in Settings.
  final spotify = SpotifyService(config)..screen = screen;
  unawaited(spotify.start());
  // Music starting over Bluetooth is often Spotify, on the phone or a Mac:
  // Spotify is asked at once, rather than at its next, slower poll.
  var bluetoothPlaying = false;
  nowPlaying.addListener(() {
    final playing = nowPlaying.now.isPlaying;
    if (playing && !bluetoothPlaying) spotify.nudge();
    bluetoothPlaying = playing;
  });

  // Internet radio for the Radio widget. Music already playing is paused
  // rather than talked over.
  final radio = RadioService(
    file: p.join(AppPaths.config, 'radio.json'),
    onStart: () {
      for (final PlaybackSource p in [spotify, nowPlaying]) {
        if (p.available && p.now.isPlaying) unawaited(p.playPause());
      }
    },
  );
  unawaited(radio.load());

  // Lets the companion phone app share a photo/GIF/video/link/note to the
  // kiosk directly — no separate relay, just a small HTTP listener here.
  // Reads shared notes aloud. Built here and handed over rather than owned by
  // the inbox, so speech being unavailable is not the inbox's problem.
  final speech = TtsService();

  // Links and commands for a phone or computer, which collect them from
  // the panel's port.
  final outbox = LinkOutbox(
    senders: () => config.config.shareInbox.senderTokens.map((t) => t.name),
  );
  unawaited(outbox.load());

  // What add-ons bring beyond their widgets. They start once the app's
  // services are there to be found, under the providers below.
  final abilities = AddonAbilities()..provide<DeviceChannel>(outbox);

  // The port paired devices talk to, open while something uses it.
  final panelLink = PanelLink(config, outbox: outbox);

  final shareInbox = ShareInboxService(config, link: panelLink)
    ..speech = speech;
  unawaited(shareInbox.start().whenComplete(panelLink.start));

  // Reads a news article aloud, pausing whatever is playing while it does
  // and carrying it on afterwards — only if it was playing to begin with.
  PlaybackSource? pausedForReading;
  // The radio has no pause, so it is stopped and tuned in again after.
  RadioStation? radioForReading;
  final reader = ArticleReader(
    output: PiperSpeechOutput(speech),
    voiceFor: speech.voiceFor,
    voiceId: speech.voiceId,
    // Nothing while Do Not Disturb is on — read at, not paused: turning it
    // off mid-article brings the voice straight back.
    volume: () => config.config.shareInbox.readerOut,
    onStart: () {
      if (radio.playing) {
        radioForReading = radio.station;
        unawaited(radio.stop());
        return;
      }
      for (final PlaybackSource p in [spotify, nowPlaying]) {
        if (p.available && p.now.isPlaying) {
          pausedForReading = p;
          unawaited(p.playPause());
          return;
        }
      }
    },
    onEnd: () {
      final station = radioForReading;
      radioForReading = null;
      if (station != null) unawaited(radio.play(station));
      final p = pausedForReading;
      pausedForReading = null;
      if (p != null && p.available && !p.now.isPlaying) {
        unawaited(p.playPause());
      }
    },
  );

  // Widget types have to be registered before anything reads the dashboard:
  // the editor's palette and each widget's settings form are both generated
  // from the registry.
  registerBuiltInWidgets();
  // The albums were the first screen before 2.0; a panel that had them is
  // given them as a tile, once.
  if (offerAlbumsTile(
    config.config.dashboard,
    immichConnected: config.isConfigured,
  )) {
    await config.save();
  }

  // Feeds for the dashboard's calendar and news widgets, shared by URL so two
  // widgets on the same feed cost one fetch.
  final feeds = FeedService()..start();

  // One instance, shared with the provider below rather than created twice:
  // it holds the album and asset caches, and a second copy would warm its own
  // from scratch.
  final immich = ImmichService(config);

  // Reads the UniFi console for the network widgets. One service, one poll,
  // five widgets — none of them should cost their own round trip.
  final unifi = UnifiService(config);
  unawaited(unifi.start());

  final dashboard = DashboardService(
    config,
    // Resolved on each request so the editor's preview reflects the moment
    // it was asked for.
    previewData: () => PreviewData(
      weather: weather,
      feeds: feeds,
      playback: spotify.available ? spotify : nowPlaying,
    ),
    // For the Immich widget's album picker. Cached by the service it calls,
    // so opening the editor does not hammer the server.
    albums: () async => {
      for (final a in await immich.getAlbums()) a.id: a.name,
    },
  );
  unawaited(dashboard.start());
  // Add-ons' pages, on the editor's web address.
  dashboard.addonPages = abilities.page;
  abilities.webAddress = () => dashboard.webAddress;

  // A browser signing in to the editor's pages: the code it is to type goes
  // up as one of the panel's own cards, in front of any waiting, and comes
  // down once it is used, used up or has run out.
  SharedItem? signInCard;
  void takeDownSignInCode() {
    final card = signInCard;
    signInCard = null;
    if (card != null) shareInbox.withdraw(card);
  }

  dashboard.signIn
    ..showCode = (code) {
      takeDownSignInCode();
      final shown = '${code.substring(0, 3)} ${code.substring(3)}';
      signInCard = shareInbox.notice(
        from: tr('dashboard.signInCode', 'Sign-in code {code}', {
          'code': shown,
        }),
        title: tr(
          'dashboard.signInCodeFor',
          'For the dashboard editor, for two minutes',
        ),
        text: tr(
          'dashboard.signInCodeAsked',
          'A browser asked to sign in to the dashboard editor. If it is '
              'yours, type {code} into it within two minutes. If not, leave '
              'it: nothing gets in without the code.',
          {'code': shown},
        ),
        first: true,
      );
    }
    ..hideCode = takeDownSignInCode;

  // Switches the panel off by itself when nothing's playing and no
  // slideshow is running — see ScreenIdleService for why the switching
  // itself is left to the host-side screen_control.py service.
  final screenIdle = ScreenIdleService(config, [spotify, nowPlaying])..start();

  // YouTube, Floatplane and Nebula, played by the kiosk itself: sent from
  // the phone, opened from the news, or picked on the dashboard. yt-dlp
  // finds the streams; each site holds its sign-in and its feed.
  final ytDlp = YtDlp();
  final youtube = YouTubeSite(config, ytDlp);
  final floatplane = FloatplaneSite(config, ytDlp);
  final nebula = NebulaSite(config, ytDlp);
  final sites = [youtube, floatplane, nebula];
  // The sign-ins are checked once yt-dlp is known to be there to check them.
  unawaited(
    ytDlp.start().then((_) {
      for (final site in sites) {
        site.start();
      }
    }),
  );
  // Music playing already is paused rather than talked over, and a video
  // playing keeps the screen on.
  final player = VideoPlayerService(config, ytDlp, sites)
    ..onStart = () {
      unawaited(radio.stop());
      for (final PlaybackSource p in [spotify, nowPlaying]) {
        if (p.available && p.now.isPlaying) unawaited(p.playPause());
      }
    }
    ..start();
  screenIdle.videoPlaying = () => player.playing;
  // The radio too, which plays on the panel with nobody looking at it.
  screenIdle.radioPlaying = () => radio.playing;
  // Their sign-in pages, for signing in from a computer instead of the panel.
  dashboard.videoSites = sites;

  // Railcam's cameras, picked in the editor and watched through the same
  // player. Its pages name their streams, so yt-dlp is only asked about
  // the cameras YouTube carries.
  final railcam = RailcamService();
  dashboard.railcams = railcam.choices;
  // The Radio widget's dropdown of stations that come with the app.
  dashboard.extraLists['radioStations'] = () async => radioStationChoices();
  player.finders['railcam'] = (link, height) => railcam.find(
    link,
    maxHeight: height,
    youtube: (yt) => player.resolve(yt, maxHeight: height),
  );

  // Programs that cannot be seen behind a full-screen video — the desktop's
  // taskbar, the TV remote app — are paused for its length, leaving the CPU
  // to the video. Carried on at start-up too, in case the kiosk stopped
  // mid-video with them paused. Chained, so a video going full screen and
  // straight back to picture-in-picture cannot leave them stopped.
  //
  // The kiosk comes to the front first: sent from the phone or by voice
  // while the TV remote app was up, the video played behind it, and the
  // remote, paused, was all there was to see.
  final background = BackgroundPause();
  var backgroundChange = background.resume(all: true);
  var coveredByVideo = false;
  player.addListener(() {
    final covered = player.view == VideoView.full;
    if (covered == coveredByVideo) return;
    coveredByVideo = covered;
    backgroundChange = backgroundChange.then((_) async {
      if (!covered) return background.resume();
      await KioskBrowser.focusKiosk();
      await background.pause();
    });
  });

  // The backlight as it was left in Settings or the editor, rather than
  // whatever systemd restored — which after a shutdown while asleep is 1.
  final brightness = BrightnessService(config);
  unawaited(brightness.start());
  dashboard.brightness = brightness;

  // A share arriving is worth waking the panel for — unless Do Not Disturb is
  // on, which the screen service checks for itself.
  shareInbox.onItemArrived = screenIdle.wakeForNotification;

  // The household notes board. Text shared from the phone app goes on it as
  // well as popping up; the editor server has a page for posting to it.
  final notes = NotesService();
  unawaited(notes.load());

  // Reminders shared from the phone app: text that reads as one — "remind
  // me to…", "don't forget…" — goes on the Reminders list rather than the
  // Notes board, and is said aloud when it falls due.
  final reminders = RemindersService();
  unawaited(reminders.load());
  reminders
    ..onDue = (r) async {
      await screenIdle.wakeForNotification();
      showRemindersPage(config);
      final words = r.from.isEmpty
          ? tr('reminders.spoken', 'Reminder: {what}', {'what': r.text})
          : tr('reminders.spokenFrom', 'Reminder from {name}: {what}', {
              'name': r.from,
              'what': r.text,
            });
      await speech.speakAll([
        words,
      ], volume: config.config.shareInbox.speechOut);
    }
    ..start();

  // Parcels on their way: tracking links and numbers shared from a phone,
  // looked up with the service the Parcels tile is set to, and a card when
  // one is out for delivery or has come.
  final parcels = ParcelsService(config);
  parcels.onNews = (p) {
    if (!parcels.settings.tell) return;
    final stage = parcelStage(p, tracking: true);
    final latest = p.latest;
    shareInbox.notice(
      from: tr('widget.parcels.parcels', 'Parcels'),
      title: '${parcelName(p)}: $stage',
      text: [
        '${parcelName(p)} — $stage',
        ?latest?.text,
        ?latest?.location,
      ].join('\n'),
      parcel: ParcelRef(carrier: p.carrier, number: p.number, url: p.url),
    );
  };
  parcels.onDue = (p) {
    if (!parcels.settings.tell) return;
    final due = parcelDueNow(p);
    shareInbox.notice(
      from: tr('widget.parcels.parcels', 'Parcels'),
      title: '${parcelName(p)}: $due',
      text: '${parcelName(p)} — $due\n${p.carrier.name}',
      parcel: ParcelRef(carrier: p.carrier, number: p.number, url: p.url),
    );
  };
  await parcels.load();
  parcels.start();

  shareInbox.onShared = (item) {
    final parcel = item.parcel;
    if (item.type == ShareType.parcel && parcel != null) {
      parcels.add(
        parcel,
        label: item.title,
        from: item.sender,
        // A carrier's email or text says when, as often as not — in its
        // words, or in a subject shared along with the link.
        due:
            findDeliveryWindow(item.content ?? '', DateTime.now()) ??
            findDeliveryWindow(item.title ?? '', DateTime.now()),
      );
      return;
    }
    final text = (item.content ?? '').trim();
    if (item.type != ShareType.text || text.isEmpty) return;
    final reminder = parseReminder(text, DateTime.now());
    if (reminder != null) {
      reminders.add(reminder, from: item.sender);
    } else {
      notes.add(text, from: item.sender);
    }
  };
  dashboard.notes = notes;

  // The shopping list, added to from phones and ticked off on the panel.
  final shopping = ShoppingService();
  unawaited(shopping.load());
  dashboard.shopping = shopping;

  // Chores ticked off, and the week's stars, kept across restarts.
  final chores = ChoresService();
  unawaited(chores.load());

  // Kitchen timers, owned up here so they keep running — and still speak —
  // after the panel has left the dashboard. The sound and the voice play at
  // the timers' own volume, and not at all while Do Not Disturb is on — the
  // ring on screen still says it is done.
  final timerSounds = TimerSounds();
  ShareInboxSettings inbox() => config.config.shareInbox;
  final timers = TimerService(
    speak: (text) async {
      if (inbox().dndMuted) return;
      await speech.speak(text, volume: inbox().timerOut);
    },
    play: (sound) async {
      if (inbox().dndMuted) return;
      await timerSounds.play(sound, volume: inbox().timerOut);
    },
    silence: timerSounds.stop,
    onFinished: screenIdle.wakeForNotification,
  );
  dashboard.timerSounds = timerSounds;

  // Recipes to cook from, a step at a time: kept once cooked, and read out
  // in the kiosk's voice, at the volume shares are read at.
  final kitchen = Kitchen(
    output: PiperSpeechOutput(speech),
    volume: () => inbox().speechOut,
    muted: () => inbox().dndMuted,
  );
  unawaited(kitchen.load());

  // Bin-day reminders, spoken the evening before whether or not the
  // dashboard is showing.
  final bins = BinsService(
    config,
    speak: (text) async {
      if (inbox().dndMuted) return;
      await speech.speak(text, volume: inbox().speechOut);
    },
  )..start();

  // New Mastodon and Bluesky notifications, for the accounts whose tiles
  // ask, popped up as a share is: the card, the chime, the screen woken.
  SocialNotifier(config, onNotices: shareInbox.notice).start();

  // Home Assistant entities for the dashboard, over the connection set up
  // for the indoor sensor. Idle until a widget asks; the editor's entity
  // picker asks it for the list.
  // For the editor's preview of the photo background: the photo showing
  // now, or any photo if the dashboard is not up.
  dashboard.backgroundImage = () async {
    // No Immich, no photo to put behind the preview.
    if (!config.isConfigured) return null;
    final id =
        PhotoBackdrop.current ??
        (await immich.getRandomAssets(count: 1)).firstOrNull?.id;
    return id == null ? null : immich.previewBytes(id);
  };

  final homeAssistant = HomeAssistantService(config);
  dashboard.haEntities = homeAssistant.choices;
  // Widgets installed from a file in the editor. Drawn again as one is
  // installed or removed, so it is on the panel without a restart.
  final customWidgets = CustomWidgets(onChanged: rebuildEverything);
  await customWidgets.load();
  dashboard.customWidgets = customWidgets;
  // And as Dart, built into the app by the panel itself.
  final codeWidgets = CodeWidgets();
  dashboard.codeWidgets = codeWidgets;
  // HomeCanvas itself, rebuilt by the same builder: a newer version, a
  // testing one, or back to the one before.
  dashboard.appUpdates = AppUpdates(code: codeWidgets);
  // And from the catalogue, where every widget and theme is, and whatever
  // third-party libraries this panel has been given beside it.
  dashboard.addons = Addons(
    custom: customWidgets,
    code: codeWidgets,
    onThemes: dashboard.reloadThemes,
    repo: dashboard.settings.addonsRepo,
    libraries: () => dashboard.settings.addonLibraries,
    allowsCode: () => dashboard.settings.codeWidgets,
    compiled: () => compiledAddons,
  );

  final homey = HomeyService(config);
  dashboard.homeyDevices = homey.choices;
  dashboard.homeyStatus = homey.status;
  dashboard.extraLists.addAll({
    'homeyMoods': () =>
        homey.listChoices('moods/mood', (m) => m['name'] as String?),
    'homeyVariables': () =>
        homey.listChoices('logic/variable', (v) => v['name'] as String?),
    'homeyLogs': () => homey.listChoices(
      'insights/log',
      (l) => l['title'] is String ? '${l['ownerName']} · ${l['title']}' : null,
    ),
  });
  dashboard.homeyLights = homey.lightChoices;
  dashboard.homeyZones = homey.zoneChoices;
  dashboard.homeyFlows = homey.flowChoices;
  dashboard.voices = speech.voiceChoices;

  // The place in Settings → Weather, once found: where "near home" is.
  ({double lat, double lon})? home() {
    final w = config.config.weather;
    final lat = w.latitude, lon = w.longitude;
    return lat == null || lon == null ? null : (lat: lat, lon: lon);
  }

  // What the panel makes nothing of is asked of Home Assistant's Assist —
  // the lights, the heating, "what's the temperature indoors" — and its
  // answer is shown, and said at the speech volume unless Do Not Disturb
  // is on. Every hearing is tried, and then each with a misheard device
  // name put right — "turn around you one on" is Lounge 1.
  Future<VoiceAnswer?> askHomeAssistant(List<String> heard) async {
    final reply = await askAssist(
      heard,
      request: (h) =>
          VoiceCommands.forAssist(h, wake: config.config.screen.wakeWord),
      ask: homeAssistant.ask,
      names: () async {
        await Future.wait([
          homeAssistant.refresh(),
          homeAssistant.refreshAreas(),
        ]);
        return SpokenNames(
          homeAssistant.spokenNames,
          areas: [for (final a in homeAssistant.areas) a.name],
        );
      },
    );
    if (reply != null && !inbox().dndMuted) {
      unawaited(speech.speak(reply.answer, volume: inbox().speechOut));
    }
    return reply;
  }

  // The television, made here rather than when a TV tile first asks: voice
  // can switch it with no tile on screen. Making it costs nothing; it
  // connects only when something wants it to.
  final tv = TvService(config);

  // The Art Matrix LED display: on, off, its brightness and its sound muted
  // by voice, over its own HTTP API on the home network.
  final artMatrix = ArtMatrixService(() => config.config.artMatrix);

  // "Turn the TV off", "lights on", "I'm going to bed". The lights go
  // through Home Assistant's Assist, which knows which lights there are;
  // what went wrong is said, what went right is only shown.
  // What add-ons bring can be switched by voice too, such as the PC with the
  // PC control add-on.
  // Made below: a routine's question is answered through it.
  late final VoiceService voice;
  final house = HomeControl(
    service: homeAssistant.service,
    lightsOnBesides: homeAssistant.lightsOnBesides,
    // The time of year at the place in Settings → Weather: south of the
    // equator, winter is June to August.
    season: () => Season.of(DateTime.now(), southern: (home()?.lat ?? 0) < 0),
    question: (q) async {
      if (!inbox().dndMuted) {
        await speech.speak(q.prompt, volume: inbox().speechOut);
        // The last of the panel's own voice out of the room before it
        // listens: it is not the answer.
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      final on = tr('voice.answerOn', 'On');
      final off = tr('voice.answerOff', 'Off');
      final heard = await voice.listenForAnswer(q.prompt, choices: [on, off]);
      if (heard == null) return null;
      if (heard.length == 1 && heard.first == on) return true;
      if (heard.length == 1 && heard.first == off) return false;
      for (final h in heard) {
        final answer = RoutineQuestion.answer(VoiceCommands.words(h));
        if (answer != null) return answer;
      }
      return null;
    },
    switchables: () => abilities.switchables,
    tvReady: () => config.config.tv.isConfigured,
    tv: tv.setPower,
    artMatrixReady: () => config.config.artMatrix.isConfigured,
    artMatrix: artMatrix.setPower,
    artMatrixBrightness: artMatrix.setBrightness,
    artMatrixMute: artMatrix.setMuted,
    assistReady: () => homeAssistant.configured,
    // Done, or not: a refusal ("no device called…") is not the lights off.
    assist: (text) async {
      final reply = await homeAssistant.ask(text);
      return reply != null && reply.done ? reply.speech : null;
    },
    stopPlaying: () async {
      await radio.stop();
      if (player.view != VideoView.closed) await player.close();
      for (final PlaybackSource p in [spotify, nowPlaying]) {
        if (p.available && p.now.isPlaying) await p.playPause();
      }
    },
    screenOff: screenIdle.sleep,
    say: (text) {
      if (!inbox().dndMuted) {
        unawaited(speech.speak(text, volume: inbox().speechOut));
      }
    },
  );

  // What was said, done by the panel, or else by an add-on that hears it;
  // null, and it goes to Home Assistant. A page or tile guessed at by its
  // name comes after the add-ons: "take notes" is the Note taker's, though
  // there is a Notes page.
  String? doHere(String heard) =>
      runVoiceCommand(heard, config, screenIdle, house, guessPages: false) ??
      abilities.hearing(
        VoiceCommands.afterWake(heard, wake: config.config.screen.wakeWord),
      ) ??
      runVoiceCommand(heard, config, screenIdle, house);

  // The wake words, and what is said after them: heard by a listener this
  // starts while voice control is switched on, and done here. The screen
  // is lit on the wake words, before anything is asked for.
  // A meeting being noted has the microphone to itself: voice control
  // rests until it stops, so nothing said in the meeting is taken as asked.
  final meetings = MeetingRecorder();
  voice = VoiceService(
    enabled: () => config.config.screen.voiceControl,
    paused: () => meetings.busy,
    wake: () => config.config.screen.wakeWord,
    act: doHere,
    ask: askHomeAssistant,
    onWake: () {
      unawaited(screenIdle.wake());
      unawaited(_listeningBeep());
    },
  );
  config.addListener(voice.sync);

  // The volume over everything the panel plays, for two fingers up and down.
  final mainVolume = MainVolumeService();
  unawaited(mainVolume.refresh());

  // Two and three fingers anywhere: see MultiFingerGestures. The music ones
  // do what saying it would — the radio's while it plays, else Spotify's or
  // the phone's — but not a recipe's: "next" said while cooking is its next
  // step, three fingers is still the next track.
  GestureSaid? music(VoiceMusicAsk ask) =>
      gestureSaid(runVoiceAction(VoiceMusic(ask), config, screenIdle, house));
  bool musicPlaying() {
    if (radio.playing) return true;
    final PlaybackSource source = spotify.available ? spotify : nowPlaying;
    return source.available && source.now.isPlaying;
  }

  final gestures = GestureActions(
    brightness: () => brightness.level,
    setBrightness: brightness.set,
    volume: () => (level: mainVolume.level, muted: mainVolume.muted),
    readVolume: () => unawaited(mainVolume.refresh()),
    setVolume: mainVolume.set,
    playPause: () =>
        music(musicPlaying() ? VoiceMusicAsk.pause : VoiceMusicAsk.play),
    nextTrack: () => music(VoiceMusicAsk.next),
    previousTrack: () => music(VoiceMusicAsk.previous),
    screenOff: () => unawaited(screenIdle.sleep()),
    listen: voice.listenNow,
  );
  var meetingBusy = false;
  meetings.addListener(() {
    if (meetings.busy == meetingBusy) return;
    meetingBusy = meetings.busy;
    voice.sync();
  });
  voice.sync();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: config),
        Provider<ImmichService>.value(value: immich),
        ChangeNotifierProvider.value(value: unifi),
        ChangeNotifierProvider(create: (_) => LockedFolderService(config)),
        ChangeNotifierProvider.value(value: weather),
        ChangeNotifierProvider.value(value: nowPlaying),
        ChangeNotifierProvider.value(value: spotify),
        ChangeNotifierProvider.value(value: radio),
        Provider(create: (_) => SevenFmService()),
        ChangeNotifierProvider.value(value: indoor),
        ChangeNotifierProvider.value(value: shareInbox),
        ChangeNotifierProvider.value(value: outbox),
        Provider<PanelLink>.value(value: panelLink),
        // What add-ons brought: Settings shows their sections.
        Provider<AddonAbilities>.value(value: abilities),
        ChangeNotifierProvider.value(value: ytDlp),
        ChangeNotifierProvider.value(value: player),
        ChangeNotifierProvider.value(value: youtube),
        ChangeNotifierProvider.value(value: floatplane),
        ChangeNotifierProvider.value(value: nebula),
        ChangeNotifierProvider.value(value: reader),
        Provider<ScreenIdleService>.value(value: screenIdle),
        ChangeNotifierProvider.value(value: screen),
        ChangeNotifierProvider.value(value: brightness),
        ChangeNotifierProvider.value(value: mainVolume),
        Provider<GestureActions>.value(value: gestures),
        ChangeNotifierProvider(create: (_) => CameraService(config)),
        ChangeNotifierProvider.value(value: feeds),
        ChangeNotifierProvider.value(value: dashboard),
        ChangeNotifierProvider.value(value: tv),
        // Owned above the dashboard so a test keeps running while you
        // page away from the widget, and the result is still there when
        // you come back.
        ChangeNotifierProvider(create: (_) => SpeedtestService()),
        ChangeNotifierProvider(create: (_) => LanSpeedtestService()),
        // Idle until the visualiser asks it for something: creating it costs
        // nothing, and it starts no capture until a widget attaches.
        ChangeNotifierProvider(create: (_) => AudioLevelsService()),
        // A meeting recorded and written down, for the note taker add-on.
        // Nothing runs until one starts recording.
        ChangeNotifierProvider.value(value: meetings),
        ChangeNotifierProvider.value(value: voice),
        ChangeNotifierProvider.value(value: notes),
        ChangeNotifierProvider<RemindersService?>.value(value: reminders),
        ChangeNotifierProvider.value(value: shopping),
        ChangeNotifierProvider.value(value: parcels),
        ChangeNotifierProvider.value(value: chores),
        ChangeNotifierProvider.value(value: timers),
        ChangeNotifierProvider.value(value: kitchen),
        ChangeNotifierProvider.value(value: bins),
        // Made when an Air & pollen widget first asks, and not before.
        ChangeNotifierProvider(create: (_) => AirQualityService(config)),
        ChangeNotifierProvider(create: (_) => CarbonService(config)),
        ChangeNotifierProvider(create: (_) => RainService(config)),
        // Made when a London lines or arrivals tile first asks.
        ChangeNotifierProvider(create: (_) => TflService()),
        // Made when a Departures (Europe) tile first asks.
        ChangeNotifierProvider(create: (_) => TransitousService()),
        ChangeNotifierProvider(create: (_) => PlanesService(home: home)),
        ChangeNotifierProvider(create: (_) => TrafficCamsService(home: home)),
        ChangeNotifierProvider(create: (_) => TidesService(home: home)),
        ChangeNotifierProvider.value(value: railcam),
        // Made when a Fuel prices tile first asks.
        ChangeNotifierProvider(create: (_) => FuelService(config)),
        // Made when a Stocks or Crypto widget first asks.
        ChangeNotifierProvider(create: (_) => MarketsService()),
        ChangeNotifierProvider.value(value: homeAssistant),
        // What runs a routine, for an add-on with keys or buttons that run
        // one (StreamerDeck's).
        Provider<HomeControl>.value(value: house),
        Provider<GlowmarktService>.value(value: GlowmarktService(config)),
        ChangeNotifierProvider.value(value: homey),
        ChangeNotifierProvider.value(value: customWidgets),
        // Made when a Lights widget first asks; it then listens for Govee
        // devices on the home network.
        ChangeNotifierProvider(create: (_) => GoveeService()),
      ],
      child: AddonStarter(
        abilities: abilities,
        builtIn: builtInAddons,
        installed: installedAddonStarts,
        child: const HomeCanvasApp(),
      ),
    ),
  );

  // Lets the TV remote app's copy of the control bar reach in here: open
  // the dashboard, Settings, the Locked Folder and so on. Local only — see
  // KioskControlService.
  unawaited(
    KioskControlService(
      state: () {
        final context = rootNavigatorKey.currentContext;
        final camera = context?.read<CameraService>();
        return KioskState(
          dashboard: true,
          lockedFolder: context?.read<LockedFolderService>().canUse ?? false,
          camera: camera?.isConfigured ?? false,
          cameraOpen: camera?.isOpen ?? false,
          dnd: config.config.shareInbox.dndMuted,
        );
      },
      run: (command) => runKioskCommand(command, config),
      playVideo: (url) {
        final link = VideoLink.parse(url);
        if (link == null) return false;
        unawaited(player.play(link));
        return true;
      },
      cook: (url) {
        final context = rootNavigatorKey.currentContext;
        if (context == null || !url.startsWith('http')) return false;
        unawaited(screenIdle.wake());
        unawaited(openRecipeAt(context, url));
        return true;
      },
      setDnd: (muted) {
        config.config.shareInbox.dndMuted = muted;
        unawaited(config.save());
      },
      screenLit: screen.set,
      voice: (heard) async =>
          doHere(heard) ?? (await askHomeAssistant([heard]))?.answer,
    ).start(),
  );
}

/// Brings up the dashboard page the Reminders widget is on — when one falls
/// due, so what is being said is also on the screen. From wherever the
/// panel is: an open dashboard turns to the page, anything else gives way
/// to the dashboard.
void showRemindersPage(ConfigService config) {
  final settings = config.config.dashboard;
  final tile = settings.everyWidget
      .where((w) => w.type == 'reminders')
      .firstOrNull;
  if (tile == null) return;
  DashboardScreen.requestedPage.value = tile.page;
  rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
}

/// A very quiet beep: "hey canvas" was heard, and the panel is listening.
/// For when nobody is looking at it to see it say so.
///
/// Played with `pw-play` rather than a player of the kiosk's own, which
/// takes a moment to open a file — and the moment is the point. The sound
/// is quiet in the file itself, and so stays quiet whatever plays it.
bool _beepWritten = false;

Future<void> _listeningBeep() async {
  try {
    final file = File(p.join(HomeCanvasCache.root, 'listening.wav'));
    // Written out afresh each time the kiosk starts, so a new build's
    // sound replaces the old one.
    if (!_beepWritten) {
      final bytes = await rootBundle.load('assets/sounds/listening.wav');
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      _beepWritten = true;
    }
    await Process.run('pw-play', [file.path]);
  } catch (_) {
    // No PipeWire, no beep: the screen still says it is listening.
  }
}

/// The dashboard itself on screen, whatever was on top of it — Settings, a
/// forecast, an album. It is the first screen, so everything else is on top
/// of it. Null when there is no navigator yet.
NavigatorState? _toDashboard(ConfigService config) {
  final navigator = rootNavigatorKey.currentState;
  navigator?.popUntil((route) => route.isFirst);
  return navigator;
}

/// Says the weather, the temperature or the headlines out loud, with the
/// music paused for it. Null when the panel has none to say — no place set
/// for the weather, no News tile — so Home Assistant is asked instead.
String? _tell(
  BuildContext context,
  ConfigService config,
  TellTopic topic, {
  int day = 0,
  String about = '',
}) {
  final reader = context.read<ArticleReader>();
  void say(String title, List<String> paragraphs) => unawaited(
    reader.say(
      title: title,
      paragraphs: paragraphs,
      volume: () => config.config.shareInbox.speechOut,
    ),
  );
  if (topic == TellTopic.headlines) {
    final from = newsFeeds(config.config.dashboard.everyWidget, about: about);
    if (from.isEmpty) return null;
    final feeds = context.read<FeedService>();
    unawaited(() async {
      var top = topHeadlines(from, feeds.feed);
      if (top.isEmpty) {
        // Nothing read yet: the tile's page has not been up since the
        // panel started.
        await feeds
            .refresh({for (final f in from) f.source.url})
            .timeout(const Duration(seconds: 10), onTimeout: () => const []);
        top = topHeadlines(from, feeds.feed);
      }
      say(tr('spoken.headlinesTitle', 'Headlines'), [
        if (top.isEmpty)
          tr('spoken.noHeadlines', 'There are no headlines just now.')
        else
          tr('spoken.headlines', 'Here are the headlines.'),
        ...top,
      ]);
    }());
    return 'headlines';
  }
  final weather = context.read<WeatherService>().weather;
  if (weather == null) return null;
  final indoor = context.read<IndoorSensorService>();
  // "How hot will it be tomorrow" is that day's forecast.
  final words = topic == TellTopic.temperature && day == 0
      ? sayTemperature(
          weather,
          indoorC: indoor.available ? indoor.temperatureC : null,
        )
      : sayWeatherFor(weather, DateTime.now(), day: day);
  if (words == null) return null;
  say(tr('settings.weather', 'Weather'), [words]);
  return topic == TellTopic.temperature ? 'temperature' : 'weather';
}

/// Does what was said to the panel — [heard], as words — and says what that
/// was, or null when it asked for nothing the panel knows. The listener
/// only hears; `VoiceCommands` decides what was meant.
String? runVoiceCommand(
  String heard,
  ConfigService config,
  ScreenIdleService screen,
  HomeControl home, {
  bool guessPages = true,
}) {
  final navigator = rootNavigatorKey.currentState;
  final context = rootNavigatorKey.currentContext;
  if (navigator == null || context == null) return null;
  // A recipe being cooked hears first: "next" is its next step, not the
  // next page, and "how much flour" is a question for it.
  final cooking = Kitchen.listening?.call(heard);
  if (cooking != null) {
    unawaited(screen.wake());
    unawaited(KioskBrowser.focusKiosk());
    return cooking;
  }
  final commands = voiceCommandsFor(config, home);
  final action = commands.resolve(heard, guessPages: guessPages);
  if (action == null) return null;
  return runVoiceAction(action, config, screen, home, known: commands);
}

/// The commands the panel knows now: its pages and wake words, its routines
/// and what it can switch.
VoiceCommands voiceCommandsFor(ConfigService config, HomeControl home) =>
    VoiceCommands.of(
      config.config.dashboard,
      wake: config.config.screen.wakeWord,
      routines: config.config.routines,
      switchables: home.switchables(),
    );

/// Does [action] — what was said, worked out, or the same asked for another
/// way: a gesture — and says what that was, or null when there was nothing
/// to do it to.
String? runVoiceAction(
  VoiceAction action,
  ConfigService config,
  ScreenIdleService screen,
  HomeControl home, {
  VoiceCommands? known,
}) {
  final navigator = rootNavigatorKey.currentState;
  final context = rootNavigatorKey.currentContext;
  if (navigator == null || context == null) return null;
  final settings = config.config.dashboard;
  final commands = known ?? voiceCommandsFor(config, home);

  // The house rather than the panel — "turn the TV off", "I'm going to
  // bed" — changes nothing on screen, so whatever is in front stays there;
  // and a routine for bed is about to put the screen out.
  if (action is! VoiceSwitch &&
      action is! VoiceRoutine &&
      action is! VoiceArtMatrixBrightness &&
      action is! VoiceArtMatrixMute) {
    // Spoken to, so looked at: lit, and counted as use.
    unawaited(screen.wake());
    // The TV remote app, or a browser, may be in front of the kiosk.
    unawaited(KioskBrowser.focusKiosk());
  }

  final radio = context.read<RadioService>();
  // Steps the radio along the dashboard's stations, or the catalogue's
  // when it has no Radio tile.
  String? stepRadio(int by) {
    final here = commands.radioStationsHere;
    final next = radio.stepFrom(here.isEmpty ? radioStations : here, by);
    if (next == null) return null;
    unawaited(radio.play(next));
    return next.name;
  }

  switch (action) {
    case VoiceSwitch(:final things, :final on, :final others):
      return home.switchThings(things, on: on, others: others);
    case VoiceArtMatrixBrightness(:final level):
      return home.setArtMatrixBrightness(level);
    case VoiceArtMatrixMute(:final muted):
      return home.setArtMatrixMuted(muted);
    case VoiceRoutine(:final routine):
      return home.runRoutine(routine);
    case VoiceRadio(:final ask, :final station):
      switch (ask) {
        case VoiceRadioAsk.play:
          final pick = station == null
              ? (radio.station ?? commands.radioStationsHere.firstOrNull)
              : commands.stationFor(station);
          if (pick == null) return null;
          unawaited(radio.play(pick));
          return pick.name;
        case VoiceRadioAsk.stop:
          unawaited(radio.stop());
          return 'radio off';
        case VoiceRadioAsk.next:
          return stepRadio(1);
        case VoiceRadioAsk.previous:
          return stepRadio(-1);
      }
    case VoiceTell(:final topic, :final day, :final about):
      return _tell(context, config, topic, day: day, about: about);
    // Being read to, "stop" is that: the music is already paused for it, and
    // comes back.
    case VoiceMusic(ask: VoiceMusicAsk.pause)
        when context.read<ArticleReader>().active:
      unawaited(context.read<ArticleReader>().stop());
      return 'stopped reading';
    // While the radio plays, "stop", "louder" and "next" are its.
    case VoiceMusic(:final ask) when radio.playing:
      switch (ask) {
        case VoiceMusicAsk.pause || VoiceMusicAsk.mute:
          unawaited(radio.stop());
          return 'radio off';
        case VoiceMusicAsk.louder || VoiceMusicAsk.quieter:
          final up = ask == VoiceMusicAsk.louder;
          unawaited(radio.setVolume(radio.volume + (up ? 10 : -10)));
          return up ? 'louder' : 'quieter';
        case VoiceMusicAsk.next:
          return stepRadio(1);
        case VoiceMusicAsk.previous:
          return stepRadio(-1);
        case VoiceMusicAsk.play || VoiceMusicAsk.unmute:
          return 'playing';
      }
    case VoiceMusic(:final ask):
      // Whatever the panel's own player would be showing: Spotify when it
      // has something, a phone over Bluetooth otherwise.
      final spotify = context.read<SpotifyService>();
      final PlaybackSource music = spotify.available
          ? spotify
          : context.read<NowPlayingService>();
      if (!music.available) return null;
      final playing = music.now.isPlaying;
      switch (ask) {
        case VoiceMusicAsk.play:
          if (!playing) unawaited(music.playPause());
          return 'playing';
        case VoiceMusicAsk.pause:
          if (playing) unawaited(music.playPause());
          return 'paused';
        case VoiceMusicAsk.next:
          unawaited(music.next());
          return 'next track';
        case VoiceMusicAsk.previous:
          unawaited(music.previous());
          return 'previous track';
        case VoiceMusicAsk.louder || VoiceMusicAsk.quieter:
          if (!music.hasVolume) return null;
          final step = ask == VoiceMusicAsk.louder ? 0.1 : -0.1;
          unawaited(music.setVolume((music.volume + step).clamp(0.0, 1.0)));
          return ask == VoiceMusicAsk.louder ? 'louder' : 'quieter';
        case VoiceMusicAsk.mute || VoiceMusicAsk.unmute:
          if (!music.hasVolume) return null;
          if (music.muted != (ask == VoiceMusicAsk.mute)) {
            unawaited(music.toggleMute());
          }
          return ask == VoiceMusicAsk.mute ? 'muted' : 'unmuted';
      }
    case VoiceKonami():
      KonamiOverlay.said.value++;
      return '+30 lives';
    case VoiceCook(:final name):
      final saved = name == null ? null : context.read<Kitchen>().named(name);
      if (saved == null) {
        // The book, to choose from — saying so when one was asked for by
        // a name it does not have.
        unawaited(
          navigator.push(
            MaterialPageRoute(builder: (_) => RecipeBookScreen(missing: name)),
          ),
        );
        return 'recipes';
      }
      // Asked for out loud, so read out loud: the hands are busy.
      unawaited(
        navigator.push(
          MaterialPageRoute(
            builder: (_) => CookScreen(recipe: saved.recipe, read: true),
          ),
        ),
      );
      return 'cook ${saved.recipe.name}';
    case VoiceFindPhotos(:final asked, :final slideshow):
      // No Immich, so no photos to find: handed on, so "turn on the picture
      // light" still reaches Home Assistant. Not the connection screen
      // instead: settings are never opened by voice.
      if (!context.read<ImmichService>().config.isConfigured) return null;
      // Over whatever is showing, so "back" returns to it: the photos
      // found, and a slideshow of them when one was asked for.
      unawaited(
        navigator.push(
          MaterialPageRoute(
            builder: (_) =>
                PhotoSearchScreen(asked: asked, slideshow: slideshow),
          ),
        ),
      );
      return slideshow ? 'slideshow $asked' : 'photos $asked';
    case VoiceShowPage(:final page):
      // A page asked for by name is wanted for longer than its turn: held
      // there until "resume", or a tap on the page dots. An open dashboard
      // is told; one about to open reads it from the settings.
      final hold = settings.pageSeconds > 0;
      if (hold && DashboardScreen.isOpen) {
        DashboardScreen.requestedPause.value = true;
      } else if (hold && !settings.pagesPaused) {
        settings.pagesPaused = true;
        unawaited(config.save());
      }
      if (_toDashboard(config) == null) return null;
      DashboardScreen.requestedPage.value = page;
      return 'page ${page + 1}';
    case VoiceLiftTile(:final page, :final tile):
      // Its page first, then the tile, once the page is up. The pages are
      // held only while it is: it is brought close for a look, not kept.
      if (_toDashboard(config) == null) return null;
      DashboardScreen.requestedPage.value = page;
      DashboardScreen.requestedLift.value = tile;
      return 'closer';
    case VoiceTurnPage(:final by):
      // Onto the dashboard first, if it is not showing: there is no page
      // to turn from anywhere else.
      final turn = DashboardScreen.isOpen;
      if (_toDashboard(config) == null) return null;
      if (turn) DashboardScreen.requestedTurn.value = by;
      return by > 0 ? 'next page' : 'previous page';
    case VoiceOverview():
      if (_toDashboard(config) == null) return null;
      DashboardScreen.requestedOverview.value = true;
      return 'all pages';
    case VoicePausePages(:final paused):
      if (DashboardScreen.isOpen) {
        DashboardScreen.requestedPause.value = paused;
      } else {
        settings.pagesPaused = paused;
        unawaited(config.save());
      }
      return paused ? 'pages paused' : 'pages resumed';
    case VoiceCamera(:final open):
      final camera = context.read<CameraService>();
      if (!camera.isConfigured) return null;
      if (camera.isOpen != open) camera.toggleOpen();
      return open ? 'camera' : 'camera closed';
    case VoiceGo(:final place):
      switch (place) {
        case VoicePlace.back:
          unawaited(navigator.maybePop());
          return 'back';
        case VoicePlace.photos:
          // The photos are a tile now: its page, and the tile brought close.
          if (_toDashboard(config) == null) return null;
          return DashboardScreen.showPhotos(settings) ? 'photos' : null;
        case VoicePlace.dashboard:
          return _toDashboard(config) == null ? null : 'dashboard';
        case VoicePlace.forecast:
          final theme = context.read<DashboardService>().themes.byId(
            settings.themeId,
          );
          unawaited(showWeatherForecast(context, theme));
          return 'forecast';
        case VoicePlace.today:
          // The day at a glance, and read out: it was asked for out loud.
          unawaited(showDayBrief(context, read: true));
          return 'your day';
        case VoicePlace.remote:
          // The dashboard's TV remote widget, as large as the panel —
          // not the remote app, which is a different remote.
          final theme = context.read<DashboardService>().themes.byId(
            settings.themeId,
          );
          unawaited(showTvRemote(context, theme, settings));
          return 'remote';
      }
  }
}

/// Carries out a command from [KioskControlService], the way the kiosk's own
/// control bar would.
void runKioskCommand(KioskCommand command, ConfigService config) {
  final navigator = rootNavigatorKey.currentState;
  final context = rootNavigatorKey.currentContext;
  if (navigator == null || context == null) return;
  switch (command) {
    case KioskCommand.photos:
      navigator.popUntil((route) => route.isFirst);
      DashboardScreen.showPhotos(config.config.dashboard);
    case KioskCommand.dashboard:
      navigator.popUntil((route) => route.isFirst);
    case KioskCommand.settings:
      navigator.push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
    case KioskCommand.lockedFolder:
      if (context.read<LockedFolderService>().canUse) {
        unawaited(openLockedFolder(context));
      }
    case KioskCommand.camera:
      final camera = context.read<CameraService>();
      if (camera.isConfigured) camera.toggleOpen();
  }
}

/// The overlay added in [HomeCanvasApp]'s `builder` sits as a *sibling* of
/// this Navigator (both are children of the same Stack), not a descendant of
/// it, so `Navigator.of(context)` from inside the overlay can't find it by
/// walking up the tree. A global key to the same Navigator sidesteps that.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

class HomeCanvasApp extends StatelessWidget {
  const HomeCanvasApp({super.key});

  @override
  Widget build(BuildContext context) {
    // The theme chosen for the dashboard dresses the whole kiosk.
    // HOMECANVAS_TEST_THEME=<id> shows another without saving it, for
    // screenshots.
    final themeId =
        Platform.environment['HOMECANVAS_TEST_THEME'] ??
        context.select<ConfigService, String>(
          (c) => c.config.dashboard.themeId,
        );
    final look = context.select<DashboardService, DashboardTheme>(
      (d) => d.themes.byId(themeId),
    );
    // Read so the app is rebuilt with Flutter's own widgets (date pickers,
    // tooltips) in the new language when it changes.
    final language = context.select<ConfigService, String>(
      (c) => c.config.language,
    );
    return KioskLook(theme: look, child: _app(context, look, language));
  }

  Widget _app(BuildContext context, DashboardTheme look, String language) {
    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      title: 'HomeCanvas',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(look),
      // Flutter's own widgets in the panel's language where Flutter has it,
      // and in British English where it doesn't.
      locale: materialLocale(language),
      supportedLocales: [
        for (final l in kLanguages)
          if (GlobalMaterialLocalizations.delegate.isSupported(l.locale))
            l.locale,
      ],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // The DSI touchscreen is delivered as mouse/unknown pointer events on
      // Flutter's Linux embedder, so enable drag-scrolling for every pointer
      // kind (otherwise touch drag doesn't scroll lists/grids).
      scrollBehavior: const _AppScrollBehavior(),
      // Stacked above the routed content itself (rather than added to each
      // screen individually) so a shared-content notification can pop up
      // over *any* screen — settings, a slideshow, a video — not just the
      // couple of screens the now-playing overlay lives in.
      builder: (context, child) => Listener(
        // Any touch counts as "someone's here", which is what stops the
        // idle timer switching the panel off mid-use. Listener sees the
        // event on the way down without consuming it, so nothing below
        // behaves any differently.
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) =>
            context.read<ScreenIdleService>().noteInteraction(),
        child: _RestWhileDark(
          child: _Gestures(
            child: OnScreenKeyboard(
              enabled: !Platform.environment.containsKey('FLUTTER_TEST'),
              child: Stack(
                children: [
                  if (child != null) _HiddenUnderVideo(child: child),
                  // A video sent to the panel, full screen or floating over
                  // whatever else is on it. Below the share popup, so something
                  // arriving mid-video still shows.
                  VideoOverlay(navigatorKey: rootNavigatorKey),
                  IncomingShareOverlay(navigatorKey: rootNavigatorKey),
                  // What is being read aloud, with its controls, over any screen.
                  const ReadingBar(),
                  // "Hey canvas" heard, and what was made of the rest.
                  const VoiceIndicator(),
                  const KonamiOverlay(),
                  CameraOverlay(navigatorKey: rootNavigatorKey),
                  // Draws tiles off screen for the dashboard editor's preview.
                  const TileRenderHost(),
                ],
              ),
            ),
          ),
        ),
      ),
      home: const _RootGate(),
    );
  }
}

/// Two and three fingers, anywhere on the panel, unless switched off in
/// Settings.
class _Gestures extends StatelessWidget {
  const _Gestures({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => MultiFingerGestures(
    actions: context.read<GestureActions>(),
    enabled: context.select<ConfigService, bool>(
      (c) => c.config.screen.gestures,
    ),
    child: child,
  );
}

/// What a music gesture did, from what [runVoiceAction] said it did, to
/// show for a moment; null when there was nothing to do it to.
GestureSaid? gestureSaid(String? did) => switch (did) {
  null => null,
  'playing' => (
    icon: Icons.play_arrow,
    label: tr('gestures.playing', 'Playing'),
  ),
  'paused' => (icon: Icons.pause, label: tr('gestures.paused', 'Paused')),
  'radio off' => (
    icon: Icons.stop,
    label: tr('gestures.radioOff', 'Radio off'),
  ),
  'next track' => (
    icon: Icons.skip_next,
    label: tr('gestures.nextTrack', 'Next track'),
  ),
  'previous track' => (
    icon: Icons.skip_previous,
    label: tr('gestures.previousTrack', 'Previous track'),
  ),
  // The radio stepped on: the station's name.
  final station => (icon: Icons.radio, label: station),
};

/// The whole kiosk, hidden while the screen is dark.
///
/// Hidden as far as Flutter is concerned: TickerMode stops every animation,
/// and everything that works on a timer for the screen's sake checks it —
/// see PauseWhenHidden. Nothing is taken off screen, so the last picture
/// stays in place and is there the instant the backlight comes back, while
/// the animations take up again with the next frame.
class _RestWhileDark extends StatelessWidget {
  const _RestWhileDark({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final lit = context.select<ScreenState, bool>((s) => s.lit);
    return TickerMode(enabled: lit, child: child);
  }
}

/// Everything the Navigator shows, taken off screen while a video
/// covers it.
///
/// Flutter does not skip what is hidden behind something opaque: without
/// this, the whole screen underneath — a dashboard, the photo grid — was
/// composited again for every frame of the video, and its animations and
/// timers carried on. Offstage stops the drawing and TickerMode the
/// animations; widgets that decode photos or capture sound on a timer check
/// the same TickerMode (see PauseWhenHidden). All of it is kept, not rebuilt,
/// so it is back exactly as it was the moment the video closes or shrinks to
/// picture-in-picture.
class _HiddenUnderVideo extends StatelessWidget {
  const _HiddenUnderVideo({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final covered = context.select<VideoPlayerService, bool>(
      (y) => y.view == VideoView.full,
    );
    return TickerMode(
      enabled: !covered,
      child: Offstage(offstage: covered, child: child),
    );
  }
}

class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.unknown,
  };
}

/// The first screen: the dashboard. Everything else opens on top of it.
///
/// It once was the album browser, with setup in front of it until Immich was
/// connected. The albums are a widget now — an add-on — so the panel is
/// useful before, or without, Immich: the connection is set in Settings, or
/// from the albums tile itself.
class _RootGate extends StatelessWidget {
  const _RootGate();

  @override
  Widget build(BuildContext context) {
    // Dev aids for headless verification (only active when the env var is set):
    //   HOMECANVAS_TEST_VIDEO=<assetId>       boot into the video player
    //   HOMECANVAS_TEST_SLIDESHOW=<albumId>   boot into the slideshow
    //   HOMECANVAS_TEST_GALLERY=<albumId>     boot into the photo gallery
    //   HOMECANVAS_TEST_WEATHER=expanded      open the weather detail card
    //   HOMECANVAS_TEST_DASHBOARD=<page>      open the dashboard at a page
    final immich = context.read<ImmichService>();
    final testVideo = Platform.environment['HOMECANVAS_TEST_VIDEO'];
    if (testVideo != null && testVideo.isNotEmpty) {
      return VideoPlayerScreen(
        asset: Asset(id: testVideo, type: AssetType.video),
        source: immich,
      );
    }
    final testSlideshow = Platform.environment['HOMECANVAS_TEST_SLIDESHOW'];
    if (testSlideshow != null && testSlideshow.isNotEmpty) {
      return _DebugAlbumLoader(
        albumId: testSlideshow,
        immich: immich,
        builder: (imgs) => SlideshowScreen(
          images: imgs,
          source: immich,
          settings: context.read<ConfigService>().slideshow,
        ),
      );
    }
    final testGallery = Platform.environment['HOMECANVAS_TEST_GALLERY'];
    if (testGallery != null && testGallery.isNotEmpty) {
      return _DebugAlbumLoader(
        albumId: testGallery,
        immich: immich,
        builder: (imgs) => GalleryScreen(
          assets: imgs,
          initialIndex:
              int.tryParse(
                Platform.environment['HOMECANVAS_TEST_GALLERY_INDEX'] ?? '',
              ) ??
              0,
          source: immich,
        ),
      );
    }

    if ((Platform.environment['HOMECANVAS_TEST_ABOUT'] ?? '').isNotEmpty) {
      return const AboutScreen();
    }
    if ((Platform.environment['HOMECANVAS_TEST_SETTINGS'] ?? '').isNotEmpty) {
      return const SettingsScreen();
    }
    final testDashboard = Platform.environment['HOMECANVAS_TEST_DASHBOARD'];
    if ((Platform.environment['HOMECANVAS_TEST_NOWPLAYING'] ?? '').isNotEmpty) {
      return const Scaffold(
        backgroundColor: Color(0xFF101828),
        body: Stack(children: [NowPlayingOverlay()]),
      );
    }
    final testLocked = Platform.environment['HOMECANVAS_TEST_LOCKED'];
    if (testLocked != null && testLocked.isNotEmpty) {
      return _DebugLockedLoader(pin: testLocked);
    }
    final testLockedVideo =
        Platform.environment['HOMECANVAS_TEST_LOCKED_VIDEO'];
    if (testLockedVideo != null && testLockedVideo.isNotEmpty) {
      return _DebugLockedVideoLoader(pin: testLockedVideo);
    }

    return DashboardScreen(initialPage: int.tryParse(testDashboard ?? '') ?? 0);
  }
}

/// Dev-only: unlock the Locked Folder with a PIN from the environment and show
/// it, to verify the Bearer-auth media path headlessly.
class _DebugLockedLoader extends StatefulWidget {
  final String pin;
  const _DebugLockedLoader({required this.pin});

  @override
  State<_DebugLockedLoader> createState() => _DebugLockedLoaderState();
}

class _DebugLockedLoaderState extends State<_DebugLockedLoader> {
  late final Future<UnlockResult> _future = context
      .read<LockedFolderService>()
      .unlock(widget.pin);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UnlockResult>(
      future: _future,
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snap.data == UnlockResult.success) {
          return const LockedFolderScreen();
        }
        return Scaffold(body: Center(child: Text('unlock: ${snap.data}')));
      },
    );
  }
}

/// Dev-only: unlock + play the first locked video via media_kit, to reproduce
/// the in-app Locked Folder video path headlessly.
class _DebugLockedVideoLoader extends StatefulWidget {
  final String pin;
  const _DebugLockedVideoLoader({required this.pin});

  @override
  State<_DebugLockedVideoLoader> createState() =>
      _DebugLockedVideoLoaderState();
}

class _DebugLockedVideoLoaderState extends State<_DebugLockedVideoLoader> {
  late final LockedFolderService _locked = context.read<LockedFolderService>();
  Asset? _video;
  String _status = 'unlocking…';

  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    final r = await _locked.unlock(widget.pin);
    if (!mounted) return;
    if (r != UnlockResult.success) {
      setState(() => _status = 'unlock failed: $r');
      return;
    }
    final assets = await _locked.getLockedAssets();
    if (!mounted) return;
    final v = assets
        .where((a) => a.isVideo)
        .cast<Asset?>()
        .firstWhere((a) => true, orElse: () => null);
    if (v == null) {
      setState(() => _status = 'no locked video found');
      return;
    }
    setState(() => _video = v);
  }

  @override
  Widget build(BuildContext context) {
    final v = _video;
    if (v == null) {
      return Scaffold(body: Center(child: Text(_status)));
    }
    return VideoPlayerScreen(
      asset: v,
      source: _locked.mediaSource!,
      onBeforePlay: _locked.ensureElevated,
    );
  }
}

/// Dev-only: fetch an album's image assets, then hand them to [builder].
class _DebugAlbumLoader extends StatelessWidget {
  final String albumId;
  final ImmichService immich;
  final Widget Function(List<Asset> images) builder;
  const _DebugAlbumLoader({
    required this.albumId,
    required this.immich,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Asset>>(
      future: immich.getAlbumAssets(albumId),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Scaffold(
            backgroundColor: Colors.black,
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final imgs = snap.data!.where((a) => a.isImage).toList();
        return builder(imgs);
      },
    );
  }
}
