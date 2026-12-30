import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show Size;

import '../dashboard/dashboard_fonts.dart';
import '../dashboard/dashboard_model.dart';
import '../dashboard/dashboard_theme.dart';
import '../dashboard/smart_slot.dart';
import '../dashboard/live_preview.dart';
import '../dashboard/tile_renderer.dart';
import '../config/app_config.dart' show SenderToken;
import '../dashboard/widget_registry.dart';
import '../l10n/l10n.dart';
import 'brightness_service.dart';
import 'config_service.dart';
import 'hue_relay.dart';
import 'notes_service.dart';
import 'shopping_service.dart';
import 'timer_sounds.dart';
import 'video_site.dart';
import 'addons.dart';
import 'app_updates.dart';
import 'code_widgets.dart';
import 'custom_widgets.dart';
import 'editor_sign_in.dart';
import 'homey_service.dart';
import 'local_network.dart';
import 'panel_link.dart';

/// Hosts the dashboard's web editor and the small API behind it.
///
/// The editor is a browser page rather than a screen on the kiosk because
/// arranging a grid on a wall-mounted touchscreen with no keyboard is
/// miserable, and the phone you would use instead is already in your hand.
///
/// Everything the editor needs to draw itself — the widget palette, each
/// type's settings form, the theme list — is served from the registry rather
/// than written into the page. That is what makes a new widget or theme show
/// up in the browser without the editor being touched.
class DashboardService extends ChangeNotifier {
  DashboardService(this._config, {this._previewData, this._albums})
    : themes = ThemeRepository(ThemeRepository.defaultDirectory());

  final ConfigService _config;

  /// The albums on the Immich server, id to name, for options that let you
  /// pick one. A function rather than a list because which albums exist is
  /// the server's business and changes without this app restarting.
  final Future<Map<String, String>> Function()? _albums;

  /// Read fresh each time rather than held, so the editor's preview shows the
  /// weather and the track as they are now, not as they were at startup.
  final PreviewData Function()? _previewData;
  final ThemeRepository themes;

  HttpServer? _server;

  /// The same editor on [DashboardSettings.webPort] — 80 — when the Pi lets
  /// it have that port; null when it does not.
  HttpServer? _webServer;

  /// Why the editor is not on port 80 and what to do about it, for Settings
  /// to show under its address. Null when it is, or was never meant to be.
  String? webPortNote;

  /// Draws a tile with the real widget, as a PNG. Set by [TileRenderHost]
  /// once it is in the widget tree; null before then, or in tests, where the
  /// editor falls back to its text preview.
  Future<List<int>?> Function(TileRenderRequest)? renderTile;

  /// The household notes board, for its page and API. Null in tests.
  NotesService? notes;

  /// The shopping list, for its page and API. Null in tests.
  ShoppingService? shopping;

  /// The video sites, for signing in to them from another browser. Each is
  /// served at its [VideoSite.id]: `/youtube`, `/api/youtube`. Empty in
  /// tests.
  List<VideoSite> videoSites = const [];

  /// The site a sign-in page or its API is for, from its address — or null
  /// when the address is not one of theirs.
  VideoSite? _videoSiteAt(String path, {required bool api}) {
    final id = (api ? _siteApiPath : _sitePagePath).firstMatch(path)?.group(1);
    return videoSites.where((s) => s.id == id).firstOrNull;
  }

  static final _sitePagePath = RegExp(r'^/([a-z]+)/?$');
  static final _siteApiPath = RegExp(r'^/api/([a-z]+)$');

  /// The panel's backlight, for the editor's slider. Null in tests.
  BrightnessService? brightness;

  /// The timers' sounds, for the editor's list, its previews and uploads.
  /// Null in tests.
  TimerSounds? timerSounds;

  /// The photo behind the dashboard now, as JPEG bytes, for the editor to
  /// preview the photo background with. Null in tests.
  Future<List<int>?> Function()? backgroundImage;

  /// Add-ons' own pages, under `/addon/<id>/`: answers one and says true,
  /// or false when no add-on has that page. Null in tests.
  Future<bool> Function(HttpRequest request)? addonPages;

  /// Who may use the editor: browsers signed in with a code from the
  /// panel's screen.
  late final EditorSignIn signIn = EditorSignIn(_config);

  DashboardSettings get settings => _config.config.dashboard;

  /// Where to point a browser. The host's own address is resolved once so the
  /// kiosk can show something you can actually type in, rather than
  /// "localhost", which is useless from the sofa.
  ///
  /// Its mDNS name (homecanvas.local) when Avahi is announcing one — that
  /// survives the router handing out a new lease — otherwise the IP address.
  String _host = tr('settings.thisDevice', 'this device');
  String? _ip;
  String get editorAddress => 'http://$_host$_portSuffix';

  /// Nothing when the editor has port 80, which a browser assumes.
  String get _portSuffix => _webServer?.port == 80 && settings.enabled
      ? ''
      : ':${settings.editorPort}';

  /// The same editor by IP address, for a browser that can't resolve .local
  /// names (some Android versions). Null when [editorAddress] already is it.
  String? get editorIpAddress =>
      _ip == null || _ip == _host ? null : 'http://$_ip$_portSuffix';

  /// The editor by IP address, for a link sent to a phone or computer —
  /// which may not resolve .local names. Null while the editor is switched
  /// off, or the address is not known yet.
  String? get webAddress =>
      !settings.enabled || _ip == null ? null : 'http://$_ip$_portSuffix';

  /// Reads the themes folder again, once a theme add-on has come or gone.
  /// A panel whose theme has just been taken off goes back to Glass, rather
  /// than naming one it no longer has.
  Future<void> reloadThemes() async {
    await themes.load();
    if (!themes.all.any((t) => t.id == settings.themeId)) {
      settings.themeId = kBuiltInThemes.first.id;
      await _config.save();
    }
    notifyListeners();
  }

  Future<void> start() async {
    await themes.load();
    final ip = await _localAddress();
    _ip = ip == 'this device' ? null : ip;
    _host = _mdnsName() ?? ip;
    await _bind();
  }

  /// This machine's name on the network as `<hostname>.local`, or null when
  /// nothing is announcing it. See scripts/set-hostname.sh.
  static String? _mdnsName() {
    try {
      // avahi-daemon writes its pid here while it runs, on Debian and
      // Raspberry Pi OS alike; without it the .local name resolves nowhere.
      if (!File('/run/avahi-daemon/pid').existsSync()) return null;
      final name = Platform.localHostname.split('.').first;
      if (name.isEmpty || name == 'localhost') return null;
      return '$name.local';
    } catch (e) {
      debugPrint('Dashboard: could not resolve mDNS name: $e');
      return null;
    }
  }

  /// Rebinds when a port or the relay changes; otherwise leaves working
  /// servers alone.
  Future<void> refreshFromSettings() async {
    final same =
        (_server != null) == settings.enabled &&
        (_server == null || _server!.port == settings.editorPort) &&
        _webBound == _webKey;
    if (same) return;
    await _bind();
  }

  /// What port 80 was last set up for — its port and relay — so a port the
  /// Pi refused is not tried again on every save.
  String? _webBound;
  String get _webKey => '${settings.webPort}|${settings.hueRelay.trim()}';

  Future<void> _stop() async {
    await _server?.close(force: true);
    _server = null;
    await _webServer?.close(force: true);
    _webServer = null;
    _webBound = null;
  }

  Future<void> _bind() async {
    await _stop();
    if (settings.enabled) {
      try {
        _server = await HttpServer.bind(
          InternetAddress.anyIPv4,
          settings.editorPort,
          shared: true,
        );
        debugPrint('Dashboard editor on :${settings.editorPort}');
        _server!.listen(
          _handle,
          onError: (Object e) {
            debugPrint('Dashboard: server error: $e');
          },
        );
      } catch (e) {
        debugPrint('Dashboard: could not bind ${settings.editorPort}: $e');
      }
    }
    // Port 80 even with the editor off: Alexa's requests still come to it.
    await _bindWeb();
  }

  /// Port 80 as well, so the address needs no number. Quietly left alone
  /// when the Pi will not give it up — an ordinary user may not open ports
  /// below 1024 until it is told otherwise, and the editor still has its own.
  Future<void> _bindWeb() async {
    _webBound = _webKey;
    webPortNote = null;
    final port = settings.webPort;
    if (port <= 0 || port == settings.editorPort) return;
    final target = Uri.tryParse(settings.hueRelay.trim());
    final relay = target != null && target.hasAuthority
        ? HueRelay(target)
        : null;
    try {
      _webServer = await HttpServer.bind(
        InternetAddress.anyIPv4,
        port,
        shared: true,
      );
      debugPrint(
        'Dashboard editor also on :$port'
        '${relay == null ? '' : ', passing Hue on to ${relay.target}'}',
      );
      _webServer!.listen(
        (request) {
          // Alexa, for the Hue bridge that used to have this port.
          if (relay != null && HueRelay.handles(request.uri.path)) {
            unawaited(relay.forward(request));
          } else if (settings.enabled) {
            unawaited(_handle(request));
          } else {
            request.response.statusCode = HttpStatus.notFound;
            unawaited(request.response.close());
          }
        },
        onError: (Object e) {
          debugPrint('Dashboard: server error on :$port: $e');
        },
      );
    } catch (e) {
      debugPrint(
        'Dashboard: could not bind :$port ($e) — the editor stays '
        'on :${settings.editorPort}.',
      );
      webPortNote = await _whyNotWebPort(e, port);
    }
    notifyListeners();
  }

  /// Linux keeps ports below 1024 for root until told otherwise; and port 80
  /// may already be someone else's — on a Pi that also runs Home Assistant,
  /// most likely its Alexa bridge, which setup can share it with.
  Future<String> _whyNotWebPort(Object error, int port) async {
    const setup = 'bash scripts/setup-port-80.sh';
    final code = error is SocketException ? error.osError?.errorCode : null;
    if (code == 13) {
      return tr(
        'settings.notOnPortYetThe',
        'Not on port {port} yet: the Pi needs setting up for it. Run {setup} on the Pi.',
        {'port': port, 'setup': setup},
      );
    }
    if (code == 98 && await _hueBridgeOn(port)) {
      return tr(
        'settings.portIsAlexaBridge',
        'Port {port} is Home Assistant’s Alexa bridge. Run {setup} on the Pi '
            'to share it — Alexa keeps working.',
        {'port': port, 'setup': setup},
      );
    }
    return tr(
      'settings.portIsInUseBy',
      'Port {port} is in use by something else, so the editor has its own port.',
      {'port': port},
    );
  }

  /// Whether a Hue bridge answers on [port] — at this machine's address,
  /// since emulated_hue listens there rather than on every interface.
  Future<bool> _hueBridgeOn(int port) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      for (final host in {?_ip, '127.0.0.1'}) {
        try {
          final req = await client.get(host, port, '/description.xml');
          final res = await req.close().timeout(const Duration(seconds: 3));
          final body = await utf8.decoder.bind(res).join();
          if (RegExp(
            'philips|hue bridge|home assistant bridge',
            caseSensitive: false,
          ).hasMatch(body)) {
            return true;
          }
        } catch (_) {}
      }
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Interfaces that exist but are no use to a browser on the sofa. This Pi
  /// runs Docker, whose bridge answers first and would otherwise be shown on
  /// screen as the address to type.
  static final RegExp _virtualInterface = RegExp(
    r'^(docker|br-|veth|virbr|tun|tap|vmnet|zt)',
  );

  /// The address to type into a browser on the same network.
  static Future<String> _localAddress() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final real = interfaces
          .where((i) => !_virtualInterface.hasMatch(i.name))
          .expand((i) => i.addresses)
          .where((a) => !a.isLoopback)
          .toList();
      // A home network address before anything else — a container or VPN
      // subnet may be perfectly real and still unreachable from the sofa.
      //
      // Written as two checks rather than firstWhere with a fallback because
      // newer SDKs narrow this list to InterfaceAddress, and an orElse
      // returning a plain InternetAddress no longer type-checks there.
      final home = real.where(
        (a) => a.address.startsWith('192.168.') || a.address.startsWith('10.'),
      );
      if (home.isNotEmpty) return home.first.address;
      if (real.isNotEmpty) return real.first.address;
    } catch (e) {
      debugPrint('Dashboard: could not resolve local address: $e');
    }
    return tr('settings.thisDevice', 'this device');
  }

  /// One request, as the editor's ports handle it; public for tests with a
  /// server of their own.
  @visibleForTesting
  Future<void> handle(HttpRequest request) => _handle(request);

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    try {
      // A page elsewhere that points its own domain name at this address —
      // DNS rebinding — becomes "same origin" as far as the browser and
      // [sameOrigin] can tell. Its name gives it away: only addresses and
      // names that exist on a home network alone are answered.
      if (!localHostName(request.headers.value(HttpHeaders.hostHeader))) {
        request.response.statusCode = HttpStatus.forbidden;
        request.response.write('Use the address the panel shows.');
        await request.response.close();
        return;
      }
      // Everything here sets up the panel, so only the home network is
      // answered — whatever a router has been told to pass on. Alexa's Hue
      // requests are dealt with before they get here.
      if (!_requireLocal(request)) return;
      // Nothing here says a page from elsewhere may read the answer, so a
      // browser will not let one: the editor's pages are served from here,
      // and ask as themselves. Widgets' settings have passwords in them.
      request.response.headers.set('Cache-Control', 'no-store');

      // And nothing at all — no answer, no change — without signing in:
      // the checks above stop a web page, but not curl. The pages
      // themselves are open, as are their words and fonts; what they ask
      // the panel for is not.
      if (path == '/api/session' || path == '/api/session/code') {
        return await _sessionApi(request, path);
      }
      if (!_open(path) &&
          !signIn.signedIn(request) &&
          !_pairedDeviceReading(request, path)) {
        return await _signInFirst(request, path);
      }

      if (path == '/' || path == '/index.html') {
        return await _serveEditor(request);
      }
      if (path == '/api/schema' && request.method == 'GET') {
        return await _json(request, {
          'grid': {
            'columns': DashboardGrid.columns,
            'rows': DashboardGrid.rows,
          },
          'widgetTypes': WidgetRegistry.all.map((t) => t.toJson()).toList(),
          // The palette's groups, in the order to show them.
          'categories': WidgetCategory.order,
          'themes': themes.all
              .map((t) => {'id': t.id, 'name': t.name, ...t.toJson()})
              .toList(),
          'fonts': kDashboardFonts.map((f) => f.toJson()).toList(),
          'fontScales': kFontScales,
          // Whether there are photos to be had, and what to say when not,
          // in the panel's language: the editor's own words do not have it.
          'immich': {
            'connected': _config.isConfigured,
            'notConnected': tr(
              'widget.immich_albums.notConnected',
              'Not connected to Immich',
            ),
          },
        });
      }
      // Choice lists the widgets cannot declare for themselves, keyed by the
      // name an option asks for with `choicesFrom`. Not in the schema: one
      // from a device that is not answering takes seconds, and the editor
      // draws itself without them.
      if (path == '/api/lists' && request.method == 'GET') {
        return await _json(request, await _lists());
      }
      if (path == '/api/preview' && request.method == 'GET') {
        return await _json(request, _previewLines());
      }
      if (path == '/api/background.jpg' && request.method == 'GET') {
        final bytes = await backgroundImage?.call().catchError((_) => null);
        if (bytes == null || bytes.isEmpty) {
          return await _status(request, HttpStatus.noContent);
        }
        request.response.headers.contentType = ContentType('image', 'jpeg');
        request.response.add(bytes);
        await request.response.close();
        return;
      }
      if (path == '/api/render' && request.method == 'POST') {
        // A tile drawn to order shows what its widget fetched.
        if (!_fromThisSite(request)) {
          return await _status(request, HttpStatus.forbidden);
        }
        return await _render(request);
      }
      if (path == '/api/dashboard' && request.method == 'GET') {
        return await _json(request, maskSecrets(settings.toJson()));
      }
      if (path == '/api/dashboard' && request.method == 'PUT') {
        // Only from the editor itself: otherwise any web page open in the
        // house could rearrange the panel.
        if (!_fromThisSite(request)) {
          return await _status(request, HttpStatus.forbidden);
        }
        return await _save(request);
      }
      // The editor's own words in the panel's language, and the languages
      // it can be switched to. The widgets' settings come already
      // translated in the schema.
      if (path == '/api/strings' && request.method == 'GET') {
        final l10n = L10n.instance;
        final statuses = await l10n.statuses();
        return await _json(request, {
          'language': l10n.code,
          'aiCreated': l10n.status.byAi > 0,
          // Said under the list: how much is AI's, and how much checked.
          'note': l10n.status.note,
          'languages': [
            for (final l in kLanguages)
              {...l.toJson(), 'badge': statuses[l.code]?.badge},
          ],
          'strings': {
            for (final e in l10n.strings.entries)
              if (e.key.startsWith('web.') || e.key.startsWith('category.'))
                e.key: e.value,
          },
        });
      }
      // Changes the language of the panel and the editor together.
      if (path == '/api/language' && request.method == 'PUT') {
        if (!_fromThisSite(request)) {
          return await _status(request, HttpStatus.forbidden);
        }
        final data = jsonDecode(await _body(request));
        final code = data is Map ? data['code'] : null;
        if (code is! String || !kLanguages.any((l) => l.code == code)) {
          return await _status(request, HttpStatus.badRequest);
        }
        await _config.setLanguage(code);
        return await _json(request, {'language': code});
      }
      // How many browsers are signed in; DELETE signs every one out.
      if (path == '/api/sessions') {
        if (request.method == 'DELETE') {
          if (!_fromThisSite(request)) {
            return await _status(request, HttpStatus.forbidden);
          }
          await signIn.signOutEverywhere();
          request.response.cookies.add(EditorSignIn.cookie(''));
        } else if (request.method != 'GET') {
          return await _status(request, HttpStatus.methodNotAllowed);
        }
        return await _json(request, {'sessions': signIn.count});
      }
      // Which panels are folded: saved as they are clicked, like the
      // backlight, and never part of the layout's Save.
      if (path == '/api/editor-state') {
        if (request.method == 'PUT') {
          if (!_fromThisSite(request)) {
            return await _status(request, HttpStatus.forbidden);
          }
          final data = jsonDecode(await _body(request));
          if (data is! Map || data['panels'] is! List) {
            return await _status(request, HttpStatus.badRequest);
          }
          settings.editorPanels = DashboardSettings.cleanPanels(data['panels']);
          await _config.save();
        } else if (request.method != 'GET') {
          return await _status(request, HttpStatus.methodNotAllowed);
        }
        return await _json(request, {'panels': settings.editorPanels});
      }
      // Widgets installed from a file: listed, uploaded, handed back and
      // removed. An upload is a description, not a program — it is read,
      // checked and drawn from, never run — but it does say what address
      // the panel should fetch, so it is taken only from the editor's own
      // page on the local network.
      // The catalogue of add-ons, and what of it is installed. What is
      // installed comes only from the catalogue the panel is set to read,
      // each file checked against the sum the catalogue's own checks gave
      // it — so, unlike an upload, it needs no switch at the panel; but it
      // is still asked for only from the editor's own page.
      if (path == '/api/addons' || path.startsWith('/api/addons/')) {
        if (!_requireLocal(request)) return;
        if (request.method != 'GET' && !_fromThisSite(request)) {
          return await _status(request, HttpStatus.forbidden);
        }
        return await _addonsApi(request, path);
      }
      // HomeCanvas itself: which version, and switching it — to the newest
      // stable one, a testing branch, or back. It rebuilds the panel, so it
      // is asked for only from the editor's own page.
      if (path == '/api/app' || path.startsWith('/api/app/')) {
        if (!_requireLocal(request)) return;
        if (request.method != 'GET' && !_fromThisSite(request)) {
          return await _status(request, HttpStatus.forbidden);
        }
        return await _appApi(request, path);
      }
      if (path == '/api/widgets' || path.startsWith('/api/widgets/')) {
        if (!_requireLocal(request)) return;
        if (request.method != 'GET' && !_fromThisSite(request)) {
          return await _status(request, HttpStatus.forbidden);
        }
        if (path == '/api/widgets/build' ||
            path.startsWith('/api/widgets/code')) {
          return await _codeWidgetsApi(request, path);
        }
        return await _widgetsApi(request, path);
      }
      // Where the Homey is and the key to it: Settings' own, set from here
      // as well. The key goes in and never comes back out — the page is told
      // only that there is one.
      if (path == '/api/homey') {
        if (!_requireLocal(request)) return;
        final homey = _config.config.homey;
        if (request.method == 'PUT') {
          if (!_fromThisSite(request)) {
            return await _status(request, HttpStatus.forbidden);
          }
          final data = jsonDecode(await _body(request));
          final address = data is Map ? data['address'] : null;
          final key = data is Map ? data['key'] : null;
          if (address is! String ||
              address.length > 200 ||
              (key != null && (key is! String || key.length > 2000))) {
            return await _status(request, HttpStatus.badRequest);
          }
          final given = key is String && key.trim().isNotEmpty;
          // Left empty, the key already there is kept — but only for the
          // Homey it was given for. Otherwise anything on the network could
          // name itself as the Homey here and be sent the key.
          if (homeyKeyNeeded(homey.address, address, homey.apiKey, given)) {
            return await _status(request, HttpStatus.conflict);
          }
          homey.address = address.trim();
          if (given) homey.apiKey = key.trim();
          await _config.save();
        } else if (request.method != 'GET') {
          return await _status(request, HttpStatus.methodNotAllowed);
        }
        var status = const <String, dynamic>{};
        try {
          status =
              await homeyStatus?.call().timeout(const Duration(seconds: 12)) ??
              status;
        } catch (_) {}
        return await _json(request, {
          'address': homey.address,
          'hasKey': homey.apiKey.isNotEmpty,
          ...status,
        });
      }
      // The backlight: live, not part of the layout's Save, since you judge
      // it by looking at the panel as you drag.
      if (path == '/api/brightness') {
        if (request.method == 'PUT' && !_fromThisSite(request)) {
          return await _status(request, HttpStatus.forbidden);
        }
        return await _brightnessApi(request);
      }
      // The volumes the panel makes its own sounds at — live, like the
      // backlight, since you judge them by ear in the room.
      if (path == '/api/volume') {
        if (request.method == 'PUT' && !_fromThisSite(request)) {
          return await _status(request, HttpStatus.forbidden);
        }
        return await _volumeApi(request);
      }

      // The timers' sounds: listed, previewed in the browser, tried on the
      // panel, uploaded and deleted. Changes only from the editor's own page
      // on the local network, like the notes board.
      if (path == '/api/sounds' || path.startsWith('/api/sounds/')) {
        if (request.method != 'GET') {
          if (!_requireLocal(request)) return;
          if (!_fromThisSite(request)) {
            return await _status(request, HttpStatus.forbidden);
          }
        }
        return await _soundsApi(request, path);
      }

      // The notes board: a page for posting from any phone in the house,
      // and its API. Local network only, like the senders page — a note
      // goes straight onto the wall.
      // The web pages' shared translation code, and their signing in.
      if (path == '/i18n.js' && request.method == 'GET') {
        return await _serveAsset(
          request,
          'assets/dashboard/i18n.js',
          ContentType('text', 'javascript', charset: 'utf-8'),
        );
      }
      if (path == '/session.js' && request.method == 'GET') {
        return await _serveAsset(
          request,
          'assets/dashboard/session.js',
          ContentType('text', 'javascript', charset: 'utf-8'),
        );
      }
      if (path == '/notes' || path == '/notes/') {
        if (!_requireLocal(request)) return;
        return await _serveAsset(
          request,
          'assets/dashboard/notes.html',
          ContentType.html,
        );
      }
      // Add-ons: the catalogue of widgets, and installing from it.
      if (path == '/addons' || path == '/addons/') {
        if (!_requireLocal(request)) return;
        return await _serveAsset(
          request,
          'assets/dashboard/addons.html',
          ContentType.html,
        );
      }
      // Custom widgets: installing them, and watching one build.
      if (path == '/widgets' || path == '/widgets/') {
        if (!_requireLocal(request)) return;
        return await _serveAsset(
          request,
          'assets/dashboard/widgets.html',
          ContentType.html,
        );
      }
      if (path == '/list' || path == '/list/') {
        if (!_requireLocal(request)) return;
        return await _serveAsset(
          request,
          'assets/dashboard/list.html',
          ContentType.html,
        );
      }
      if (path == '/api/list') {
        if (!_requireLocal(request)) return;
        if (!_fromThisSite(request)) {
          return await _status(request, HttpStatus.forbidden);
        }
        return await _listApi(request);
      }
      if (path == '/api/notes') {
        if (!_requireLocal(request)) return;
        // Only from the notes page itself. The server answers every origin
        // for the editor's sake, which would otherwise let any web page open
        // on a phone in the house post onto the wall.
        if (!_fromThisSite(request)) {
          return await _status(request, HttpStatus.forbidden);
        }
        return await _notesApi(request);
      }

      // Signing the panel in to a video site from a computer, by uploading
      // the cookies of a browser signed in there. Held to the local network,
      // as the senders are: what is uploaded is as good as a password. One
      // page serves every site, told apart by its address.
      if (_videoSiteAt(path, api: false) != null) {
        if (!_requireLocal(request)) return;
        return await _serveAsset(
          request,
          'assets/dashboard/sign_in.html',
          ContentType.html,
        );
      }
      final signInApi = _videoSiteAt(path, api: true);
      if (signInApi != null) {
        if (!_requireLocal(request)) return;
        // Only from the sign-in page itself, as with the notes: otherwise
        // any web page open in the house could sign the panel in or out.
        if (!_fromThisSite(request)) {
          return await _status(request, HttpStatus.forbidden);
        }
        return await _accountApi(request, signInApi);
      }

      // Managing who may share to the panel. Held to the local network
      // whatever the port is exposed to — see [_isLocal].
      if (path == '/senders' || path == '/senders/') {
        if (!_requireLocal(request)) return;
        return await _serveAsset(
          request,
          'assets/dashboard/senders.html',
          ContentType.html,
        );
      }
      if (path == '/api/senders') {
        if (!_requireLocal(request)) return;
        // Every method, reads included: the answer names the senders, and
        // the server answers every origin for the editor's sake — any web
        // page open on a phone in the house could otherwise read them.
        if (!_fromThisSite(request)) {
          return await _status(request, HttpStatus.forbidden);
        }
        switch (request.method) {
          case 'GET':
            // A token is sent whole once, as it is made — see _addSender —
            // and is on the panel's own Settings screen after that. Being
            // signed in here is not to hand over a paired computer's,
            // which drives the deck, and through it the lights.
            return await _json(request, {
              'senders': [
                for (final t in _config.config.shareInbox.senderTokens)
                  {'name': t.name, 'token': maskToken(t.token)},
              ],
              'port': _config.config.shareInbox.listenPort,
            });
          case 'POST':
            return await _addSender(request);
          case 'DELETE':
            return await _removeSender(request);
        }
      }

      if (path.startsWith('/fonts/') && request.method == 'GET') {
        return await _serveFont(request, path.substring('/fonts/'.length));
      }

      // An add-on's own pages: read on the same terms as the rest, or with
      // a paired device's token — see [_pairedDeviceReading]. A change has
      // to say it comes from a page here: a browser always sends an Origin
      // with one, so unlike elsewhere none at all is refused too.
      if (path.startsWith('/addon/') &&
          request.method != 'GET' &&
          request.method != 'HEAD' &&
          (request.headers.value('origin') == null ||
              !_fromThisSite(request))) {
        return await _status(request, HttpStatus.forbidden);
      }
      if (path.startsWith('/addon/') &&
          (await addonPages?.call(request) ?? false)) {
        return;
      }

      await _status(request, HttpStatus.notFound);
    } catch (e) {
      debugPrint('Dashboard: $path failed: $e');
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
    }
  }

  /// What each widget would be showing right now, keyed by widget id.
  ///
  /// A type without a live callback, or one whose service has nothing yet, is
  /// simply absent — the editor falls back to that type's stand-in lines
  /// rather than showing an empty tile.
  Map<String, dynamic> _previewLines() {
    final data = _previewData?.call() ?? const PreviewData();
    final out = <String, dynamic>{};
    for (final w in settings.everyWidget) {
      final type = WidgetRegistry.find(w.type);
      final live = type?.live;
      if (live == null) continue;
      try {
        final lines = live(w, data);
        if (lines.isNotEmpty) {
          out[w.id] = lines.map((l) => l.toJson()).toList();
        }
      } catch (e) {
        debugPrint('Dashboard: live preview for ${w.type} failed: $e');
      }
    }
    return out;
  }

  Future<void> _serveEditor(HttpRequest request) =>
      _serveAsset(request, 'assets/dashboard/editor.html', ContentType.html);

  final Map<String, _Asset> _assets = {};

  /// One of the app's own pages or scripts, as it is in the app: gzipped
  /// for a browser that says it can take that, which is every one.
  ///
  /// The editor is 137 KB and 40 KB gzipped. Each is gzipped once, the first
  /// time it is asked for, and kept: on the Pi that takes a few milliseconds
  /// for the editor, more than it saves on a wired connection if it were
  /// done every time. Only these are compressed. They are the same for
  /// everybody and hold nothing of the panel's; the API's answers, which
  /// hold widgets' passwords, are sent as they are.
  Future<void> _serveAsset(
    HttpRequest request,
    String asset,
    ContentType type,
  ) async {
    final page = _assets[asset] ??= _Asset(await rootBundle.loadString(asset));
    final gzipped = _takesGzip(request);
    final body = gzipped ? page.gzipped : page.bytes;
    final response = request.response;
    response.headers
      ..contentType = type
      ..contentLength = body.length
      ..add(HttpHeaders.varyHeader, HttpHeaders.acceptEncodingHeader);
    if (gzipped) {
      response.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
    }
    response.add(body);
    await response.close();
  }

  /// Whether [request]'s Accept-Encoding takes gzip: named, and not with a
  /// quality of nought.
  static bool _takesGzip(HttpRequest request) {
    final asked = request.headers[HttpHeaders.acceptEncodingHeader];
    for (final part in (asked ?? const <String>[]).expand(
      (v) => v.split(','),
    )) {
      final bits = part.split(';').map((b) => b.trim().toLowerCase());
      if (bits.first != 'gzip') continue;
      return !bits.skip(1).any((b) => RegExp(r'^q=0(\.0*)?$').hasMatch(b));
    }
    return false;
  }

  /// What anyone on the home network may have without signing in: the
  /// editor's pages, which are the same for everyone and show nothing of
  /// the panel until they have asked it, and what they are drawn with.
  bool _open(String path) =>
      _openPaths.contains(path) ||
      path.startsWith('/fonts/') ||
      _videoSiteAt(path, api: false) != null;

  static const _openPaths = {
    '/',
    '/index.html',
    '/i18n.js',
    '/session.js',
    // The words, so that the way in is in the panel's language too.
    '/api/strings',
    '/notes',
    '/notes/',
    '/list',
    '/list/',
    '/addons',
    '/addons/',
    '/widgets',
    '/widgets/',
    '/senders',
    '/senders/',
  };

  /// An add-on's page read with a paired device's token, sent as a bearer
  /// token: for a computer's script that has no browser to sign in with.
  /// Reading only, and only add-ons' pages — never the editor's API.
  bool _pairedDeviceReading(HttpRequest request, String path) =>
      path.startsWith('/addon/') &&
      (request.method == 'GET' || request.method == 'HEAD') &&
      PanelLink.senderFor(request, _config.config.shareInbox.senderTokens) !=
          null;

  /// Turns away [request] for want of signing in. An add-on's page asked
  /// for by a browser gets a page that signs it in and comes back; the
  /// editor's own pages ask for themselves when the answer is 401.
  Future<void> _signInFirst(HttpRequest request, String path) async {
    request.response.statusCode = HttpStatus.unauthorized;
    final browsing =
        request.method == 'GET' &&
        path.startsWith('/addon/') &&
        (request.headers.value(HttpHeaders.acceptHeader) ?? '').contains(
          'text/html',
        );
    if (browsing) {
      return _serveAsset(
        request,
        'assets/dashboard/signed_out.html',
        ContentType.html,
      );
    }
    request.response
      ..headers.contentType = ContentType.text
      ..write('Sign in first: open the editor and ask the panel for a code.');
    await request.response.close();
  }

  /// Signing in. GET says whether this browser is signed in; POST to
  /// /api/session/code puts a code up on the panel, and POST {"code":
  /// "123456"} here signs the browser in with it; DELETE signs it out.
  Future<void> _sessionApi(HttpRequest request, String path) async {
    if (request.method != 'GET' && !_fromThisSite(request)) {
      return _status(request, HttpStatus.forbidden);
    }
    if (path == '/api/session/code') {
      if (request.method != 'POST') {
        return _status(request, HttpStatus.methodNotAllowed);
      }
      final wait = signIn.askForCode();
      if (wait != null) {
        final seconds = wait.inSeconds + 1;
        request.response
          ..statusCode = HttpStatus.tooManyRequests
          ..headers.set(HttpHeaders.retryAfterHeader, '$seconds');
        return _json(request, {'wait': seconds});
      }
      return _json(request, {'seconds': EditorSignIn.codeLife.inSeconds});
    }
    final token = EditorSignIn.tokenIn(request);
    switch (request.method) {
      case 'GET':
        return _json(request, {'signedIn': signIn.sessionFor(token) != null});
      case 'POST':
        final Object? body;
        try {
          body = jsonDecode(await _body(request));
        } on FormatException {
          return _status(request, HttpStatus.badRequest);
        }
        final code = body is Map ? body['code'] : null;
        if (code is! String || code.length > 20) {
          return _status(request, HttpStatus.badRequest);
        }
        final tried = await signIn.tryCode(
          code,
          name: request.headers.value(HttpHeaders.userAgentHeader) ?? '',
        );
        final made = tried.token;
        if (made == null) {
          // Wrong; or gone — run out, used up or never asked for — and
          // another is to be asked for.
          request.response.statusCode = tried.triesLeft > 0
              ? HttpStatus.unauthorized
              : HttpStatus.gone;
          return _json(request, {'triesLeft': tried.triesLeft});
        }
        request.response.cookies.add(EditorSignIn.cookie(made));
        return _json(request, {'signedIn': true});
      case 'DELETE':
        await signIn.signOut(token);
        request.response.cookies.add(EditorSignIn.cookie(''));
        return _json(request, {'signedIn': false});
    }
    return _status(request, HttpStatus.methodNotAllowed);
  }

  /// A sender's [token] as the senders page lists it: its last four
  /// characters, enough to tell which device has which.
  @visibleForTesting
  static String maskToken(String token) => token.length < 12
      ? '•' * 8
      : '${'•' * 8}${token.substring(token.length - 4)}';

  /// Whether the request came from this machine or the local network.
  ///
  /// The sender-token pages hand out credentials, so they are refused to
  /// anything off-LAN rather than trusting that nobody has forwarded the
  /// port. A reverse proxy in front of this would defeat it — every request
  /// would then appear to come from the proxy — which is precisely why these
  /// pages should not be proxied.
  static bool _isLocal(InternetAddress? address) => isLocalAddress(address);

  @visibleForTesting
  static bool debugIsLocal(InternetAddress address) => _isLocal(address);

  bool _requireLocal(HttpRequest request) {
    final remote = request.connectionInfo?.remoteAddress;
    if (_isLocal(remote)) return true;
    debugPrint(
      'Dashboard: refused ${request.uri.path} from ${remote?.address}',
    );
    request.response.statusCode = HttpStatus.forbidden;
    request.response.write('Available on the local network only.');
    unawaited(request.response.close());
    return false;
  }

  static final _rand = Random.secure();

  /// The same alphabet and length the kiosk's own Settings screen uses, so a
  /// token made here is indistinguishable from one made there.
  static String _newToken() {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(32, (_) => chars[_rand.nextInt(chars.length)]).join();
  }

  /// The largest cookie upload taken. A YouTube sign-in is a few kilobytes;
  /// a whole browser's cookies can be a few hundred.
  static const _maxCookieUpload = 2 * 1024 * 1024;

  /// GET says whether the panel is signed in to [site], POST takes a
  /// `cookies.txt` as the body, DELETE signs out. The cookies are never
  /// sent back.
  Future<void> _accountApi(HttpRequest request, VideoSite site) async {
    Future<void> status([String? error]) async => _json(request, {
      'signedIn': site.signedIn,
      'how': await site.accountSource(),
      'ready': site.ready,
      'error': ?error,
    });

    switch (request.method) {
      case 'GET':
        return status();
      case 'DELETE':
        await site.signOut();
        return status();
      case 'POST':
        final bytes = <int>[];
        await for (final chunk in request) {
          bytes.addAll(chunk);
          if (bytes.length > _maxCookieUpload) {
            return await _status(request, HttpStatus.requestEntityTooLarge);
          }
        }
        return status(
          await site.useCookies(utf8.decode(bytes, allowMalformed: true)),
        );
    }
    return await _status(request, HttpStatus.methodNotAllowed);
  }

  Future<void> _addSender(HttpRequest request) async {
    final body = await _body(request);
    final data = jsonDecode(body);
    final name = (data is Map ? '${data['name'] ?? ''}' : '').trim();
    if (name.isEmpty) {
      return await _status(request, HttpStatus.badRequest);
    }
    final tokens = _config.config.shareInbox.senderTokens;
    if (tokens.any((t) => t.name.toLowerCase() == name.toLowerCase())) {
      return await _status(request, HttpStatus.conflict);
    }
    final token = SenderToken(name: name, token: _newToken());
    tokens.add(token);
    await _config.save();
    // The inbox reads this same list on every request, so it is live at once
    // — no restart, unlike editing the file underneath it.
    await _json(request, {'name': token.name, 'token': token.token});
  }

  Future<void> _removeSender(HttpRequest request) async {
    final name = request.uri.queryParameters['name'] ?? '';
    final tokens = _config.config.shareInbox.senderTokens;
    final before = tokens.length;
    tokens.removeWhere((t) => t.name == name);
    if (tokens.length == before) {
      return await _status(request, HttpStatus.notFound);
    }
    await _config.save();
    await _json(request, {'removed': name});
  }

  /// The same font files the panel draws with, so the editor's preview shows
  /// the typeface you are actually choosing rather than an approximation of
  /// it. Only the bundled ones — the name is checked against the catalogue
  /// rather than used to reach into the asset bundle.
  Future<void> _serveFont(HttpRequest request, String file) async {
    final known = kDashboardFonts.any((f) => f.file == file && file.isNotEmpty);
    if (!known) {
      return await _status(request, HttpStatus.notFound);
    }
    final bytes = await rootBundle.load('assets/fonts/$file');
    request.response
      ..headers.contentType = ContentType('font', 'ttf')
      ..headers.set('Cache-Control', 'public, max-age=86400')
      ..add(bytes.buffer.asUint8List());
    await request.response.close();
  }

  Future<void> _json(HttpRequest request, Object body) async {
    request.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await request.response.close();
  }

  /// The largest JSON body taken. A dashboard of every widget is tens of
  /// kilobytes; anything near this is not from the editor.
  static const _maxJsonBody = 4 * 1024 * 1024;

  /// A request's body as text, refusing — with [HttpException] — to hold
  /// more than [_maxJsonBody] of it in memory.
  static Future<String> _body(HttpRequest request) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in request) {
      bytes.add(chunk);
      if (bytes.length > _maxJsonBody) {
        throw const HttpException('request body too large');
      }
    }
    return utf8.decode(bytes.takeBytes(), allowMalformed: true);
  }

  /// Name suffixes that exist only on a home network, which nobody on the
  /// internet can register and point at this panel.
  static const _localSuffixes = [
    '.local',
    '.lan',
    '.home',
    '.internal',
    '.home.arpa',
    '.localdomain',
  ];

  /// Whether a request's Host is this panel as someone on the home network
  /// would name it: an address, `localhost`, a bare machine name, or a
  /// name under one of [_localSuffixes]. A public domain name here means
  /// the page came from that domain's owner, whatever address it reached.
  @visibleForTesting
  static bool localHostName(String? host) {
    if (host == null || host.isEmpty) return false;
    var name = host.toLowerCase();
    // An IPv6 address in brackets, with or without a port.
    if (name.startsWith('[')) {
      final end = name.indexOf(']');
      return end > 0 &&
          InternetAddress.tryParse(name.substring(1, end)) != null;
    }
    final colon = name.lastIndexOf(':');
    if (colon >= 0) name = name.substring(0, colon);
    if (name.endsWith('.')) name = name.substring(0, name.length - 1);
    if (name.isEmpty) return false;
    if (InternetAddress.tryParse(name) != null) return true;
    if (!name.contains('.')) return true;
    return _localSuffixes.any(name.endsWith);
  }

  /// Whether a change of the Homey's address from [saved] to [address] has
  /// to come with the key again: there is one saved, it was saved for
  /// somewhere else, and none was [given].
  @visibleForTesting
  static bool homeyKeyNeeded(
    String saved,
    String address,
    String savedKey,
    bool given,
  ) =>
      !given &&
      savedKey.isNotEmpty &&
      HomeyService.baseOf(address) != HomeyService.baseOf(saved);

  /// Answers [request] with [code] and nothing else.
  static Future<void> _status(HttpRequest request, int code) async {
    request.response.statusCode = code;
    await request.response.close();
  }

  /// Whether [request] came from one of this server's own pages, or from
  /// no web page at all — see [sameOrigin].
  static bool _fromThisSite(HttpRequest request) => sameOrigin(
    request.headers.value('origin'),
    request.headers.value(HttpHeaders.hostHeader),
  );

  /// Whether a request's Origin, if it sent one, is this server. No Origin
  /// means it did not come from a web page at all — curl, or a same-origin
  /// GET — and is let through: what stops curl is signing in.
  @visibleForTesting
  static bool sameOrigin(String? origin, String? host) {
    if (origin == null || origin.isEmpty) return true;
    final o = Uri.tryParse(origin);
    if (o == null || host == null) return false;
    return o.hasAuthority &&
        '${o.host}${o.hasPort ? ':${o.port}' : ''}' == host;
  }

  /// GET the list; POST {"text": "Milk"} to add, {"toggle": id} to tick or
  /// untick; DELETE ?id= to take something off.
  Future<void> _listApi(HttpRequest request) async {
    final list = shopping;
    if (list == null) {
      return await _status(request, HttpStatus.serviceUnavailable);
    }
    switch (request.method) {
      case 'POST':
        final body = await _body(request);
        final data = body.isEmpty ? null : jsonDecode(body);
        if (data is Map && data['toggle'] != null) {
          list.toggle('${data['toggle']}');
        } else if (data is! Map || list.add('${data['text'] ?? ''}') == null) {
          return await _status(request, HttpStatus.badRequest);
        }
      case 'DELETE':
        list.remove(request.uri.queryParameters['id'] ?? '');
      case 'GET':
        break;
      default:
        return await _status(request, HttpStatus.methodNotAllowed);
    }
    await _json(request, {
      'items': [for (final i in list.items) i.toJson()],
    });
  }

  Future<void> _notesApi(HttpRequest request) async {
    final board = notes;
    if (board == null) {
      return await _status(request, HttpStatus.serviceUnavailable);
    }
    switch (request.method) {
      case 'POST':
        final body = await _body(request);
        final data = body.isEmpty ? null : jsonDecode(body);
        final text = data is Map ? '${data['text'] ?? ''}' : '';
        final from = data is Map ? '${data['from'] ?? ''}' : '';
        if (board.add(
              text,
              from: from.length > 40 ? from.substring(0, 40) : from,
            ) ==
            null) {
          return await _status(request, HttpStatus.badRequest);
        }
      case 'DELETE':
        board.remove(request.uri.queryParameters['id'] ?? '');
      case 'GET':
        break;
      default:
        return await _status(request, HttpStatus.methodNotAllowed);
    }
    await _json(request, {
      'notes': [for (final n in board.notes) n.toJson()],
    });
  }

  /// A picture of one tile, drawn by the real widget.
  ///
  /// Posted rather than fetched because what is drawn is the editor's copy —
  /// options changed, theme picked, tile resized — not what has been saved.
  ///
  ///     POST /api/render
  ///     {"widget": {...}, "themeId": "glass", "roundedCorners": true,
  ///      "tileShadows": true, "width": 620, "height": 380}
  Future<void> _render(HttpRequest request) async {
    final render = renderTile;
    final body = await _body(request);
    final data = jsonDecode(body);
    if (data is! Map<String, dynamic> || data['widget'] is! Map) {
      return await _status(request, HttpStatus.badRequest);
    }
    if (render == null) {
      return await _status(request, HttpStatus.serviceUnavailable);
    }
    double dimension(Object? v, double max) =>
        (v is num ? v.toDouble() : 0).clamp(16, max).toDouble();
    final size = Size(
      dimension(data['width'], 1920),
      dimension(data['height'], 1200),
    );
    // Only the look is taken from the request; everything else about the
    // dashboard stays as saved.
    final look = DashboardSettings.fromJson({
      ...settings.toJson(),
      if (data['roundedCorners'] is bool)
        'roundedCorners': data['roundedCorners'],
      if (data['tileShadows'] is bool) 'tileShadows': data['tileShadows'],
    });
    final config = DashboardWidgetConfig.fromJson(
      (data['widget'] as Map).cast<String, dynamic>(),
    );
    keepSecrets(config, settings.everyWidget);
    final png = await render(
      TileRenderRequest(
        config: config,
        theme: themes.byId('${data['themeId'] ?? settings.themeId}'),
        settings: look,
        size: size,
      ),
    );
    if (png == null) {
      return await _status(request, HttpStatus.serviceUnavailable);
    }
    request.response.headers.contentType = ContentType('image', 'png');
    request.response.add(png);
    await request.response.close();
  }

  Future<void> _brightnessApi(HttpRequest request) async {
    final light = brightness;
    if (light == null) {
      return await _status(request, HttpStatus.serviceUnavailable);
    }
    if (request.method == 'PUT') {
      final data = jsonDecode(await _body(request));
      final v = data is Map ? data['value'] : null;
      if (v is! num) {
        return await _status(request, HttpStatus.badRequest);
      }
      light.set(v);
    } else if (request.method != 'GET') {
      return await _status(request, HttpStatus.methodNotAllowed);
    }
    return await _json(request, {
      'value': light.level,
      'min': BrightnessService.minimum,
      'max': 100,
    });
  }

  /// `notification` is the share chime, `speech` notes and reminders read
  /// aloud, `reader` news articles, `timer` the kitchen timers — each 0–100.
  /// `dnd` is Do Not Disturb, which mutes them all without changing them.
  Future<void> _volumeApi(HttpRequest request) async {
    final inbox = _config.config.shareInbox;
    if (request.method == 'PUT') {
      final data = jsonDecode(await _body(request));
      if (data is! Map) {
        return await _status(request, HttpStatus.badRequest);
      }
      double? level(String key) {
        final v = data[key];
        return v is num ? v.toDouble().clamp(0, 100) : null;
      }

      inbox.notificationVolume =
          level('notification') ?? inbox.notificationVolume;
      inbox.speechVolume = level('speech') ?? inbox.speechVolume;
      inbox.readerVolume = level('reader') ?? inbox.readerVolume;
      inbox.timerVolume = level('timer') ?? inbox.timerVolume;
      if (data['dnd'] is bool) inbox.dndMuted = data['dnd'] as bool;
      await _config.save();
    } else if (request.method != 'GET') {
      return await _status(request, HttpStatus.methodNotAllowed);
    }
    return await _json(request, {
      'notification': inbox.notificationVolume.round(),
      'speech': inbox.speechVolume.round(),
      'reader': inbox.readerVolume.round(),
      'timer': inbox.timerVolume.round(),
      'dnd': inbox.dndMuted,
    });
  }

  Future<void> _save(HttpRequest request) async {
    final body = await _body(request);
    final data = jsonDecode(body);
    if (data is! Map<String, dynamic>) {
      return await _status(request, HttpStatus.badRequest);
    }

    final incoming = DashboardSettings.fromJson(data);
    final current = settings;
    final saved = current.everyWidget;
    for (final w in incoming.widgets) {
      keepSecrets(w, saved);
    }
    // The editor owns the layout and the theme; it has no business changing
    // whether the mode exists or which port it is served on, both of which
    // belong to the kiosk's own settings screen — nor whether someone has
    // paused the pages on the panel itself.
    current.themeId = incoming.themeId;
    current.roundedCorners = incoming.roundedCorners;
    current.tileShadows = incoming.tileShadows;
    current.pageSeconds = incoming.pageSeconds;
    current.tapToFlip = incoming.tapToFlip;
    current.topBar = incoming.topBar;
    current.pages = incoming.pages;
    current.photoBackground = incoming.photoBackground;
    current.photoAlbum = incoming.photoAlbum;
    current.photoDim = incoming.photoDim;
    current.photoSeconds = incoming.photoSeconds;
    current.widgets = incoming.widgets;
    await _config.save();
    notifyListeners();

    await _json(request, {'ok': true, 'widgets': current.widgets.length});
  }

  /// What a secret setting — an API key, a password — is sent to the editor
  /// as. The key itself never leaves the panel: the editor shows this as
  /// dots and sends it back unchanged if it is left alone, and
  /// [keepSecrets] puts the saved key back in its place.
  static const secretMask = '••••••••';

  static Set<String> _secretKeys(String type) => {
    for (final o in WidgetRegistry.find(type)?.options ?? const [])
      if (o.kind == OptionKind.secret) o.key,
  };

  /// A dashboard's [json] with every secret setting that has a value shown
  /// as [secretMask].
  @visibleForTesting
  static Map<String, dynamic> maskSecrets(Map<String, dynamic> json) {
    Object? masked(Object? w) {
      if (w is! Map || w['options'] is! Map) return w;
      final options = w['options'] as Map;
      if (w['type'] == smartSlotType && options[slotWidgetsKey] is List) {
        return {
          ...w.cast<String, dynamic>(),
          'options': {
            ...options.cast<String, dynamic>(),
            slotWidgetsKey: [
              for (final e in options[slotWidgetsKey] as List) masked(e),
            ],
          },
        };
      }
      final secret = _secretKeys('${w['type']}');
      if (secret.isEmpty) return w;
      return {
        ...w.cast<String, dynamic>(),
        'options': {
          for (final e in options.entries)
            '${e.key}': secret.contains(e.key) && '${e.value ?? ''}'.isNotEmpty
                ? secretMask
                : e.value,
        },
      };
    }

    return {
      ...json,
      if (json['widgets'] is List)
        'widgets': [for (final w in json['widgets'] as List) masked(w)],
    };
  }

  /// Puts back the key saved for [w] wherever it has only [secretMask] —
  /// taken from the tile of the same id and type in [saved], and from no
  /// other, so a tile cannot borrow another's key. With none saved, the
  /// setting is left empty. For a smart slot, each of its widgets' keys:
  /// [saved] is the dashboard's `everyWidget`.
  @visibleForTesting
  static void keepSecrets(
    DashboardWidgetConfig w,
    List<DashboardWidgetConfig> saved,
  ) {
    for (final e in SlotEntry.of(w)) {
      keepSecrets(e.widget, saved);
    }
    final secret = _secretKeys(w.type);
    if (secret.isEmpty) return;
    final before = saved
        .where((s) => s.id == w.id && s.type == w.type)
        .firstOrNull;
    for (final key in secret) {
      if (w.options[key] != secretMask) continue;
      final kept = before?.options[key];
      if (kept == null) {
        w.options.remove(key);
      } else {
        w.options[key] = kept;
      }
    }
  }

  /// Album names for the editor, or nothing if they cannot be fetched.
  ///
  /// A failure here must not take the whole schema down with it: without the
  /// list the album picker falls back to its declared choices, but without a
  /// schema the editor cannot draw itself at all.
  /// Home Assistant's entities for the widget's picker. Set once the
  /// service exists; empty when Home Assistant is not set up or not
  /// answering — the editor then offers a text box's worth of nothing, and
  /// says so in the widget itself.
  Future<Map<String, String>> Function()? haEntities;

  Future<Map<String, String>> _haChoices() async {
    final fetch = haEntities;
    if (fetch == null) return const {};
    try {
      return await fetch().timeout(const Duration(seconds: 6));
    } catch (_) {
      return const {};
    }
  }

  /// What the Homey has, id to name, for the Homey widgets' pickers. Empty
  /// until Settings has its address and key.
  Future<Map<String, String>> Function()? homeyDevices;

  /// How many devices the Homey answered with, whether changes are arriving
  /// live, and what went wrong if anything did.
  Future<Map<String, dynamic>> Function()? homeyStatus;
  Future<Map<String, String>> Function()? homeyLights;
  Future<Map<String, String>> Function()? homeyZones;
  Future<Map<String, String>> Function()? homeyFlows;

  /// Widgets uploaded as Dart, and the build that makes them part of the
  /// app.
  CodeWidgets? codeWidgets;

  /// Says [message] with [code], in words for whoever is at the editor.
  Future<void> _say(HttpRequest request, int code, String message) {
    request.response
      ..statusCode = code
      ..headers.contentType = ContentType.text
      ..write(message);
    return request.response.close();
  }

  Future<void> _codeWidgetsApi(HttpRequest request, String path) async {
    final code = codeWidgets;
    if (code == null) return _status(request, HttpStatus.notFound);
    final name = request.uri.queryParameters['name'] ?? '';
    Future<void> state() => _json(request, {
      'enabled': settings.codeWidgets,
      'available': code.available,
      'installed': code.installed,
      'build': code.status(),
    });

    if (path == '/api/widgets/build' && request.method == 'GET') {
      return state();
    }
    if (path == '/api/widgets/code/example' && request.method == 'GET') {
      request.response.headers.set(
        'Content-Disposition',
        'attachment; filename="tide_curve.dart"',
      );
      return _serveAsset(
        request,
        'assets/dashboard/example_widget.dart',
        ContentType.text,
      );
    }
    if (path != '/api/widgets/code') {
      return _status(request, HttpStatus.notFound);
    }
    if (request.method == 'GET') {
      final source = code.source(name);
      if (source == null) return _status(request, HttpStatus.notFound);
      request.response
        ..headers.contentType = ContentType.text
        ..headers.set(
          'Content-Disposition',
          'attachment; filename="$name.dart"',
        )
        ..write(source);
      return request.response.close();
    }
    // Everything past here runs what was uploaded.
    if (!settings.codeWidgets) {
      return _say(
        request,
        HttpStatus.forbidden,
        'Widgets written in Dart are switched off. Switch them on at the '
        'panel: Settings → Dashboard → Widgets written in Dart.',
      );
    }
    final String? refused;
    switch (request.method) {
      case 'POST':
        refused = await code.install(name, await _body(request));
      case 'DELETE':
        refused = await code.remove(name);
      default:
        return _status(request, HttpStatus.methodNotAllowed);
    }
    if (refused != null) {
      return _say(request, HttpStatus.badRequest, refused);
    }
    request.response.statusCode = HttpStatus.accepted;
    return state();
  }

  /// The catalogue of add-ons and what of it is installed.
  Addons? addons;

  /// Which version of HomeCanvas the panel runs, and the others it could.
  AppUpdates? appUpdates;

  Future<void> _appApi(HttpRequest request, String path) async {
    final app = appUpdates;
    if (app == null) return _status(request, HttpStatus.notFound);
    Future<void> told({bool fresh = false}) async => _json(request, {
      ...await app.status(fresh: fresh),
      'build': app.code.status(),
    });
    if (path == '/api/app' && request.method == 'GET') {
      return told(fresh: request.uri.queryParameters['fresh'] == '1');
    }
    final String? refused;
    if (path == '/api/app/update' && request.method == 'POST') {
      final Object? body;
      try {
        body = jsonDecode(await _body(request));
      } on FormatException {
        return _status(request, HttpStatus.badRequest);
      }
      final branch = body is Map ? body['branch'] : null;
      if (branch is! String) return _status(request, HttpStatus.badRequest);
      refused = await app.switchTo(branch);
    } else if (path == '/api/app/rollback' && request.method == 'POST') {
      refused = await app.rollback();
    } else {
      return _status(request, HttpStatus.notFound);
    }
    if (refused != null) {
      return _say(request, HttpStatus.badRequest, refused);
    }
    return told();
  }

  Future<void> _addonsApi(HttpRequest request, String path) async {
    final addons = this.addons;
    if (addons == null) return _status(request, HttpStatus.notFound);
    Future<void> listed({bool fresh = false}) async => _json(request, {
      ...await addons.listing(
        {for (final w in settings.everyWidget) w.type},
        theme: settings.themeId,
        fresh: fresh,
      ),
      'build': addons.code.status(),
    });

    if (path == '/api/addons' && request.method == 'GET') {
      return listed(fresh: request.uri.queryParameters['fresh'] == '1');
    }
    final String? refused;
    if (path == '/api/addons/install' && request.method == 'POST') {
      final Object? body;
      try {
        body = jsonDecode(await _body(request));
      } on FormatException {
        return _status(request, HttpStatus.badRequest);
      }
      final ids = body is Map ? body['ids'] : null;
      if (ids is! List || !ids.every((i) => i is String)) {
        return _status(request, HttpStatus.badRequest);
      }
      refused = await addons.install(ids.cast<String>());
    } else if (path == '/api/addons' && request.method == 'DELETE') {
      refused = await addons.remove(request.uri.queryParameters['id'] ?? '');
    } else if (path == '/api/addons/libraries' && request.method == 'POST') {
      // Another library to list. Naming one runs nothing: what is in it is
      // installed only by asking for it, and code only with the panel's
      // own switch on.
      final Object? body;
      try {
        body = jsonDecode(await _body(request));
      } on FormatException {
        return _status(request, HttpStatus.badRequest);
      }
      final named = body is Map ? body['repo'] : null;
      if (named is! String) return _status(request, HttpStatus.badRequest);
      refused = await addons.checkLibrary(named.trim());
      if (refused == null) {
        settings.addonLibraries = [...settings.addonLibraries, named.trim()];
        await _config.save();
      }
    } else if (path == '/api/addons/libraries' && request.method == 'DELETE') {
      final named = (request.uri.queryParameters['repo'] ?? '').toLowerCase();
      settings.addonLibraries = [
        for (final r in settings.addonLibraries)
          if (r.toLowerCase() != named) r,
      ];
      await _config.save();
      refused = null;
    } else {
      return _status(request, HttpStatus.notFound);
    }
    if (refused != null) {
      return _say(request, HttpStatus.badRequest, refused);
    }
    return listed();
  }

  /// The widgets installed from files, for the editor to add to.
  CustomWidgets? customWidgets;

  Future<void> _widgetsApi(HttpRequest request, String path) async {
    final custom = customWidgets;
    if (custom == null) return _status(request, HttpStatus.notFound);
    final id = request.uri.queryParameters['id'] ?? '';
    Future<void> listed() => _json(request, {
      'widgets': [for (final s in custom.all) s.toJson()],
    });

    // The one to start from, and any installed one to change.
    if (path == '/api/widgets/example' && request.method == 'GET') {
      request.response.headers.set(
        'Content-Disposition',
        'attachment; filename="sea_state.json"',
      );
      return _serveAsset(
        request,
        'assets/dashboard/example-widget.json',
        ContentType.json,
      );
    }
    if (path == '/api/widgets/file' && request.method == 'GET') {
      final spec = custom.spec(id);
      if (spec == null) return _status(request, HttpStatus.notFound);
      request.response
        ..headers.contentType = ContentType.json
        ..headers.set(
          'Content-Disposition',
          'attachment; filename="${spec.id}.json"',
        )
        ..write(spec.source);
      return request.response.close();
    }
    if (path != '/api/widgets') return _status(request, HttpStatus.notFound);

    switch (request.method) {
      case 'GET':
        return listed();
      case 'POST':
        try {
          await custom.install(await _body(request));
        } on FormatException catch (e) {
          // In words, for whoever wrote the file.
          request.response
            ..statusCode = HttpStatus.badRequest
            ..headers.contentType = ContentType.text
            ..write(e.message);
          return request.response.close();
        }
        return listed();
      case 'DELETE':
        if (!await custom.remove(id)) {
          return _status(request, HttpStatus.notFound);
        }
        return listed();
    }
    return _status(request, HttpStatus.methodNotAllowed);
  }

  /// More pickers' lists, by the name a widget's option asks for them
  /// under: whoever supplies one puts it here.
  final Map<String, Future<Map<String, String>> Function()> extraLists = {};

  /// Every picker's list, asked for at once: what they take is the slowest
  /// of them, not all of them added up. The Homey lists share one look at
  /// it, which [homeyDevices] starts — so it is asked first.
  Future<Map<String, Map<String, String>>> _lists() async {
    final asked = {
      'albums': _albumChoices(),
      'haEntities': _haChoices(),
      'homeyDevices': _choices(homeyDevices),
      'homeyLights': _choices(homeyLights),
      'homeyZones': _choices(homeyZones),
      'homeyFlows': _choices(homeyFlows),
      for (final e in extraLists.entries) e.key: _choices(e.value),
      'voices': _voiceChoices(),
      'timerSounds': _timerSoundChoices(),
      'railcams': _choices(railcams),
    };
    return Map.fromIterables(asked.keys, await Future.wait(asked.values));
  }

  /// A picker's list, or nothing when whoever supplies it is not answering.
  Future<Map<String, String>> _choices(
    Future<Map<String, String>> Function()? fetch,
  ) async {
    if (fetch == null) return const {};
    try {
      return await fetch().timeout(const Duration(seconds: 6));
    } catch (_) {
      return const {};
    }
  }

  /// Railcam's cameras, id to name, for the Railcam widget's picker. Empty
  /// when the site is not answering.
  Future<Map<String, String>> Function()? railcams;

  /// The piper voices installed, for the news widget's speed settings.
  Future<Map<String, String>> Function()? voices;

  Future<Map<String, String>> _voiceChoices() async {
    final fetch = voices;
    if (fetch == null) return const {};
    try {
      return await fetch();
    } catch (_) {
      return const {};
    }
  }

  Future<Map<String, String>> _timerSoundChoices() async {
    final sounds = timerSounds;
    if (sounds == null) return TimerSounds.defaultChoices;
    try {
      return await sounds.choices();
    } catch (_) {
      return TimerSounds.defaultChoices;
    }
  }

  Future<void> _soundsApi(HttpRequest request, String path) async {
    final sounds = timerSounds;
    if (sounds == null) {
      return await _status(request, HttpStatus.serviceUnavailable);
    }
    final id = request.uri.queryParameters['id'] ?? '';

    // The sound itself, for the editor's play button.
    if (path == '/api/sounds/file' && request.method == 'GET') {
      final bytes = await sounds.bytes(id);
      if (bytes == null) {
        return await _status(request, HttpStatus.notFound);
      }
      final ext = id.toLowerCase();
      request.response.headers.contentType = ext.endsWith('.mp3')
          ? ContentType('audio', 'mpeg')
          : ext.endsWith('.ogg')
          ? ContentType('audio', 'ogg')
          : ContentType('audio', 'wav');
      request.response.add(bytes);
      await request.response.close();
      return;
    }
    // Played on the panel, to hear how loud it is in the room.
    if (path == '/api/sounds/play' && request.method == 'POST') {
      unawaited(sounds.play(id, volume: _config.config.shareInbox.timerVolume));
      return await _json(request, {'playing': id});
    }
    if (path != '/api/sounds') {
      return await _status(request, HttpStatus.notFound);
    }

    switch (request.method) {
      case 'GET':
        return await _json(request, {'choices': await sounds.choices()});
      case 'POST':
        // The file as the body, its name in the query: no multipart to
        // unpick, and the browser sends a File exactly like that.
        final name = request.uri.queryParameters['name'] ?? '';
        final body = BytesBuilder(copy: false);
        await for (final chunk in request) {
          body.add(chunk);
          if (body.length > TimerSounds.maxUploadBytes) {
            request.response.statusCode = HttpStatus.requestEntityTooLarge;
            request.response.write('That file is over 5 MB.');
            await request.response.close();
            return;
          }
        }
        try {
          final saved = await sounds.save(name, body.takeBytes());
          return await _json(request, {
            'id': saved,
            'choices': await sounds.choices(),
          });
        } on FormatException catch (e) {
          request.response.statusCode = HttpStatus.badRequest;
          request.response.write(e.message);
          await request.response.close();
          return;
        }
      case 'DELETE':
        if (!await sounds.delete(id)) {
          return await _status(request, HttpStatus.notFound);
        }
        return await _json(request, {'choices': await sounds.choices()});
    }
    return await _status(request, HttpStatus.methodNotAllowed);
  }

  Future<Map<String, String>> _albumChoices() async {
    final fetch = _albums;
    if (fetch == null) return const {};
    try {
      return await fetch();
    } catch (e) {
      debugPrint('Dashboard: could not list albums for the editor: $e');
      return const {};
    }
  }

  @override
  void dispose() {
    unawaited(_stop());
    signIn.dispose();
    super.dispose();
  }
}

/// A page or script of the app's own, as UTF-8 and gzipped.
class _Asset {
  _Asset(String text) : this._(utf8.encode(text));
  _Asset._(this.bytes) : gzipped = gzip.encode(bytes);

  final List<int> bytes;
  final List<int> gzipped;
}
