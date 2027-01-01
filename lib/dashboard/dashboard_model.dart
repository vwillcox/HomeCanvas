/// The dashboard's stored shape: which widgets, where, and how they're set up.
///
/// Deliberately dumb — no Flutter, no services, no knowledge of what any
/// widget type actually does. A widget is a type name, a rectangle on the
/// grid, and a bag of options whose meaning belongs to whoever registered
/// that type. That is what lets a new widget be added without touching
/// anything here, the web editor, or the saved configuration format.
library;

import 'schedule.dart';
import 'smart_slot.dart';

/// The grid the panel is divided into.
///
/// Coordinates are in cells, not pixels, so a layout drawn on one screen
/// still makes sense on another. 12x8 divides the 1920x1200 panel into
/// 160x150 cells — fine enough to place things deliberately, coarse enough
/// that dragging snaps somewhere sensible.
class DashboardGrid {
  static const int columns = 12;
  static const int rows = 8;
}

/// One widget on the dashboard.
class DashboardWidgetConfig {
  /// Stable identity, so the editor can move a widget around without it being
  /// torn down and rebuilt.
  final String id;

  /// Which registered type this is. Unknown types are kept rather than
  /// discarded: a config written by a newer build, or with a widget still
  /// being developed, should survive a round trip through an older one.
  final String type;

  int x;
  int y;
  int width;
  int height;

  /// Which page this widget lives on, counted from zero.
  ///
  /// Every widget carries one rather than pages owning lists of widgets: it
  /// keeps the config a flat list, so a config written before pages existed
  /// loads as a single page without conversion, and moving a widget between
  /// pages is a field change rather than a restructure.
  int page;

  /// Whatever that widget type wants to remember — a feed URL, a format
  /// string, which fields to show. Opaque here.
  Map<String, dynamic> options;

  /// Appearance, handled for every widget by the frame that draws it rather
  /// than by the widgets themselves — so a new widget gets a font and a size
  /// control without asking for them, and can't forget to honour them.
  ///
  /// Empty family means the theme decides.
  String fontFamily;
  double fontScale;

  /// When it is shown — all the time unless set. A widget out of its hours
  /// leaves its space empty rather than the others moving up, so the page
  /// keeps its shape.
  Schedule schedule;

  DashboardWidgetConfig({
    required this.id,
    required this.type,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.page = 0,
    this.fontFamily = '',
    this.fontScale = 1.0,
    this.schedule = Schedule.always,
    Map<String, dynamic>? options,
  }) : options = options ?? <String, dynamic>{};

  /// Clamped to the grid on the way in, so a hand-edited or stale config
  /// can't put a widget off-screen where it can't be dragged back.
  factory DashboardWidgetConfig.fromJson(Map<String, dynamic> j) {
    final w = (j['width'] as num?)?.toInt() ?? 3;
    final h = (j['height'] as num?)?.toInt() ?? 2;
    final width = w.clamp(1, DashboardGrid.columns);
    final height = h.clamp(1, DashboardGrid.rows);
    return DashboardWidgetConfig(
      id: j['id'] as String? ?? '',
      type: j['type'] as String? ?? '',
      x: ((j['x'] as num?)?.toInt() ?? 0).clamp(
        0,
        DashboardGrid.columns - width,
      ),
      y: ((j['y'] as num?)?.toInt() ?? 0).clamp(0, DashboardGrid.rows - height),
      width: width,
      height: height,
      // Absent means page one, which is what every pre-pages config is.
      page: ((j['page'] as num?)?.toInt() ?? 0).clamp(0, 99),
      fontFamily: j['fontFamily'] as String? ?? '',
      // Clamped so a hand-edited config can't produce text too small to read
      // or so large the tile shows one letter.
      fontScale: ((j['fontScale'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.5),
      options: (j['options'] as Map?)?.cast<String, dynamic>() ?? {},
      schedule: Schedule.fromJson(j['schedule']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type,
    'x': x,
    'y': y,
    'width': width,
    'height': height,
    'page': page,
    'fontFamily': fontFamily,
    'fontScale': fontScale,
    'options': options,
    if (!schedule.isAlways) 'schedule': schedule.toJson(),
  };

  /// True when this widget's cells overlap [other]'s.
  ///
  /// Widgets on different pages never overlap however their cells line up —
  /// they are never on screen together.
  bool overlaps(DashboardWidgetConfig other) =>
      page == other.page &&
      x < other.x + other.width &&
      other.x < x + width &&
      y < other.y + other.height &&
      other.y < y + height;
}

/// The dashboard as a whole.
class DashboardSettings {
  /// Whether there is a dashboard: always, since 2.0 — it is the kiosk's
  /// first screen. Still written to config.json, so an older build reading
  /// it shows one too.
  bool get enabled => true;

  /// Id of the theme to draw with. An unknown id falls back to the first
  /// built-in rather than failing, so deleting a custom theme leaves a
  /// working dashboard.
  String themeId;

  /// Port the web editor listens on. Separate from the Share Inbox's, so one
  /// can be exposed beyond the LAN without the other.
  int editorPort;

  /// The editor on port 80 as well, so its address needs no number:
  /// http://homecanvas.local. Taken when the Pi allows it and nothing else
  /// has it; otherwise the editor is on [editorPort] alone. 0 turns it off.
  /// scripts/setup-port-80.sh sets the Pi up, and shares the port with Home
  /// Assistant's Alexa bridge through [hueRelay] when that is already there.
  int webPort;

  /// Where Home Assistant's emulated_hue listens once it has given up port
  /// 80 — `http://192.168.1.40:8300` — for Alexa's requests to be passed on
  /// to. Empty when there is nothing to pass on.
  String hueRelay;

  /// Applied over whatever the theme says, so a look can be settled once and
  /// kept while trying themes out rather than re-chosen every time one is
  /// swapped.
  ///
  /// Rounded corners keep each theme's own radius — they differ on purpose —
  /// and fall back to a sensible one for a theme that is square by design.
  bool roundedCorners;
  bool tileShadows;

  /// Seconds between automatic page turns; 0 leaves it manual.
  int pageSeconds;

  /// The automatic page turn stopped from the page dots. Kept, so a panel
  /// someone paused stays paused through a restart — until the dots are
  /// tapped again. The panel's own, never the editor's to change.
  bool pagesPaused;

  /// Tap anywhere on the dashboard to go to the next page.
  ///
  /// Off by default: a dashboard full of tappable widgets would otherwise
  /// turn the page every time you pressed one of them.
  bool tapToFlip;

  /// The kiosk's top bar across the dashboard — back, the greeting and date,
  /// and the pages — matching every other screen. Off gives the widgets the
  /// whole panel, with a floating back button instead.
  bool topBar;

  /// Each page's own name and hours, by page number. Shorter than the number
  /// of pages is fine: a page without an entry is always shown.
  List<DashboardPage> pages;

  /// Your Immich photos behind the widgets, changing slowly, instead of the
  /// theme's plain background.
  bool photoBackground;

  /// An album to take them from; empty for the whole library.
  String photoAlbum;

  /// How much the photo is darkened, 0 to 0.9, so the widgets stay readable
  /// over a bright picture.
  double photoDim;

  /// Seconds each photo stays.
  int photoSeconds;

  List<DashboardWidgetConfig> widgets;

  /// Whether widgets may be uploaded as Dart and built into the app. Off
  /// unless switched on in Settings on the panel: what is uploaded is run,
  /// as the panel's own user, by anyone with a browser signed in to the
  /// editor. The panel's own, never the editor's to change.
  bool codeWidgets;

  /// Where the Add-ons page's catalogue is read from, as `owner/name` on
  /// GitHub; null for the catalogue the app comes with. What is installed
  /// from it is built into the panel and run, so like [codeWidgets] it is
  /// the panel's own: read from config.json, never taken from the editor.
  String? addonsRepo;

  /// Whether this panel has been given its Photo albums tile — see
  /// [offerAlbumsTile]. Once only: a tile taken off again stays off.
  bool albumsOffered;

  /// Third-party libraries of add-ons the Add-ons page lists beside the
  /// catalogue, each `owner/name` on GitHub. Added from that page. Nobody
  /// has checked what is in them: an add-on in Dart from one is installed
  /// only while [codeWidgets] is on.
  List<String> addonLibraries;

  /// Which of the web editor's panels, palette groups and list rows are
  /// folded or opened, as the editor names them. Kept here rather than in
  /// the browser so every device, and every address the panel answers to,
  /// finds the editor as it was left. Not part of the layout: the editor's
  /// Save leaves it alone.
  List<String> editorPanels;

  DashboardSettings({
    this.themeId = 'glass',
    this.editorPort = 8090,
    this.webPort = 80,
    this.hueRelay = '',
    this.roundedCorners = true,
    this.tileShadows = true,
    this.pageSeconds = 0,
    this.tapToFlip = false,
    this.pagesPaused = false,
    this.topBar = true,
    List<DashboardPage>? pages,
    this.photoBackground = false,
    this.photoAlbum = '',
    this.photoDim = 0.5,
    this.photoSeconds = 90,
    List<DashboardWidgetConfig>? widgets,
    this.codeWidgets = false,
    this.albumsOffered = false,
    this.addonsRepo,
    List<String>? addonLibraries,
    List<String>? editorPanels,
  }) : pages = pages ?? [],
       addonLibraries = addonLibraries ?? [],
       widgets = widgets ?? [],
       editorPanels = editorPanels ?? [];

  /// At most 500 names of at most 200 characters: it is only ever a list of
  /// headings and rows, and nothing sent to the editor's endpoint should be
  /// able to grow the config without bound.
  static List<String> cleanPanels(Object? v) => [
    if (v is List)
      for (final s in v.whereType<String>().take(500))
        if (s.isNotEmpty && s.length <= 200) s,
  ];

  factory DashboardSettings.fromJson(
    Map<String, dynamic> j,
  ) => DashboardSettings(
    themeId: j['themeId'] as String? ?? 'glass',
    editorPort: (j['editorPort'] as num?)?.toInt() ?? 8090,
    webPort: (j['webPort'] as num?)?.toInt() ?? 80,
    hueRelay: j['hueRelay'] as String? ?? '',
    // Migrated from the three-way settings these replaced.
    roundedCorners:
        j['roundedCorners'] as bool? ??
        (j['corners'] == null ? true : j['corners'] != 'square'),
    tileShadows:
        j['tileShadows'] as bool? ??
        (j['shadows'] == null ? true : j['shadows'] != 'off'),
    // Floored at 3s: anything quicker is unreadable, and a config typo
    // of 1 would make the panel strobe.
    pageSeconds: () {
      final v = (j['pageSeconds'] as num?)?.toInt() ?? 0;
      return v <= 0 ? 0 : v.clamp(3, 3600);
    }(),
    tapToFlip: j['tapToFlip'] as bool? ?? false,
    pagesPaused: j['pagesPaused'] as bool? ?? false,
    topBar: j['topBar'] as bool? ?? true,
    pages: [
      for (final p in (j['pages'] as List? ?? const []))
        DashboardPage.fromJson(p),
    ],
    photoBackground: j['photoBackground'] as bool? ?? false,
    photoAlbum: j['photoAlbum'] as String? ?? '',
    photoDim: ((j['photoDim'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 0.9),
    photoSeconds: ((j['photoSeconds'] as num?)?.toInt() ?? 90).clamp(15, 3600),
    widgets: ((j['widgets'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(DashboardWidgetConfig.fromJson)
        .where((w) => w.id.isNotEmpty && w.type.isNotEmpty)
        .toList(),
    codeWidgets: j['codeWidgets'] as bool? ?? false,
    albumsOffered: j['albumsOffered'] as bool? ?? false,
    addonsRepo: j['addonsRepo'] is String ? j['addonsRepo'] as String : null,
    addonLibraries: [
      for (final r
          in j['addonLibraries'] is List
              ? j['addonLibraries'] as List
              : const [])
        if (r is String) r,
    ],
    editorPanels: cleanPanels(j['editorPanels']),
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'themeId': themeId,
    'editorPort': editorPort,
    'webPort': webPort,
    'hueRelay': hueRelay,
    'roundedCorners': roundedCorners,
    'tileShadows': tileShadows,
    'pageSeconds': pageSeconds,
    'tapToFlip': tapToFlip,
    'pagesPaused': pagesPaused,
    'topBar': topBar,
    'pages': [for (final p in pages) p.toJson()],
    'photoBackground': photoBackground,
    'photoAlbum': photoAlbum,
    'photoDim': photoDim,
    'photoSeconds': photoSeconds,
    'widgets': widgets.map((w) => w.toJson()).toList(),
    'codeWidgets': codeWidgets,
    if (albumsOffered) 'albumsOffered': true,
    if (addonsRepo != null) 'addonsRepo': addonsRepo,
    if (addonLibraries.isNotEmpty) 'addonLibraries': addonLibraries,
    'editorPanels': editorPanels,
  };

  /// Every widget the dashboard has, those sharing a smart slot among them
  /// and the slots themselves not: what to look through for a kind of
  /// widget, or its settings.
  List<DashboardWidgetConfig> get everyWidget => [
    for (final w in widgets)
      if (w.type == smartSlotType)
        for (final e in SlotEntry.of(w)) e.widget
      else
        w,
  ];

  /// The corner radius to draw with, given what the theme asked for.
  double radiusOver(double themeRadius) =>
      roundedCorners ? (themeRadius > 0 ? themeRadius : 20) : 0;

  /// Whether to draw a shadow. The theme's own preference is a starting
  /// point, not a veto — this is the switch that decides.
  bool shadowOver(bool themeShadow) => tileShadows;

  /// The first free rectangle of [width]x[height] cells, scanning left to
  /// right then top to bottom, or null when the grid is full. Used to place a
  /// newly added widget somewhere sensible instead of on top of another.
  ({int x, int y})? firstFreeSlot(int width, int height, {int page = 0}) {
    for (var y = 0; y <= DashboardGrid.rows - height; y++) {
      for (var x = 0; x <= DashboardGrid.columns - width; x++) {
        final candidate = DashboardWidgetConfig(
          id: '',
          type: '',
          x: x,
          y: y,
          width: width,
          height: height,
          page: page,
        );
        if (!widgets.any(candidate.overlaps)) return (x: x, y: y);
      }
    }
    return null;
  }

  /// How many pages there are: enough to hold the highest page in use, and
  /// never fewer than one.
  ///
  /// Derived rather than stored, so a page cannot claim to exist after its
  /// last widget has been deleted or moved off it.
  int get pageCount {
    var highest = 0;
    for (final w in widgets) {
      if (w.page > highest) highest = w.page;
    }
    return highest + 1;
  }

  /// The widgets on [page], in configuration order.
  List<DashboardWidgetConfig> widgetsOn(int page) =>
      widgets.where((w) => w.page == page).toList();
}
