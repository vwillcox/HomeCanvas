import 'dart:io';

import 'package:flutter/foundation.dart';

import 'addon_host.dart';

/// An add-on's `start`: see [AddonHost].
typedef AddonStart = void Function(AddonHost host);

/// What the add-ons brought, beyond their widgets: the app's side of
/// [AddonHost].
///
/// The voice asks it for [switchables] and to [hearing], Settings asks it
/// for [settingsFor], and add-ons find each other's services through it.
/// They start once, as the app comes up (see `AddonStarter`): one added or
/// taken off is built into the app, which starts again.
class AddonAbilities {
  AddonAbilities({T? Function<T extends Object>()? lookup})
    : _lookup = lookup ?? _nothing;

  static T? _nothing<T extends Object>() => null;

  /// The app's own services, by type.
  T? Function<T extends Object>() _lookup;
  set lookup(T? Function<T extends Object>() to) => _lookup = to;

  final _provided = <Type, Object>{};
  final _switchables = <Switchable>[];
  final _hearers = <(String, String? Function(String))>[];
  final _settings = <AddonSettings>[];
  final _pages = <String, AddonPages>{};
  final _changes = <String, AddonPages>{};
  final _started = <String>[];

  /// The panel's web address, "http://192.168.1.20", while the dashboard
  /// editor is switched on; null while it is not. Set once the editor's
  /// service is there.
  String? Function() webAddress = () => null;

  /// Where [id]'s pages are, or null while there is no web address.
  String? pagesAddress(String id) {
    final web = webAddress();
    return web == null ? null : '$web/addon/$id/';
  }

  /// Answers [request] for `/addon/<id>/<rest>` from the add-on that has
  /// pages there; false when none does, or it has no such page, and the
  /// response is left for the panel to say so. A POST goes to what the
  /// add-on takes changes with, if it does; anything else but GET and HEAD
  /// is refused, and answered here.
  Future<bool> page(HttpRequest request) async {
    final match = _pagePath.firstMatch(request.uri.path);
    final id = match?.group(1);
    if (_pages[id] == null && _changes[id] == null) return false;
    final pages = switch (request.method) {
      'GET' || 'HEAD' => _pages[id],
      'POST' => _changes[id],
      _ => null,
    };
    if (pages == null) {
      request.response.statusCode = HttpStatus.methodNotAllowed;
      await request.response.close();
      return true;
    }
    try {
      return await pages(request, match!.group(2) ?? '');
    } catch (e) {
      debugPrint('Add-on ${match!.group(1)}: ${request.uri.path}: $e');
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
      return true;
    }
  }

  static final _pagePath = RegExp(r'^/addon/([a-z][a-z0-9_]*)(?:/(.*))?$');

  /// The add-ons started, in the order they were.
  List<String> get started => List.unmodifiable(_started);

  /// What "turn … on/off" can name, as the add-ons added them.
  List<Switchable> get switchables => List.unmodifiable(_switchables);

  Switchable? switchable(String id) =>
      _switchables.where((s) => s.id == id).firstOrNull;

  /// What the app offers ([provide] it before the add-ons start) or an
  /// add-on provided; otherwise the app's own service of that type.
  T? find<T extends Object>() => (_provided[T] as T?) ?? _lookup<T>();

  /// Offers [value], found by its type: the app's own abilities, such as
  /// the panel's device channel, offered before the add-ons start.
  void provide<T extends Object>(T value) =>
      _provided.putIfAbsent(T, () => value);

  /// The sections add-ons bring to [tab], in the order they were added.
  List<AddonSettings> settingsFor(SettingsTab tab) => [
    for (final s in _settings)
      if (s.tab == tab) s,
  ];

  /// Starts [builtIn], then [installed]. An installed add-on takes the
  /// place of a built-in one of the same name: how a part of the app moves
  /// out into the catalogue.
  void start({
    Map<String, AddonStart> builtIn = const {},
    Map<String, AddonStart> installed = const {},
  }) {
    final all = {
      for (final e in builtIn.entries)
        if (!installed.containsKey(e.key)) e.key: e.value,
      ...installed,
    };
    for (final MapEntry(key: id, value: start) in all.entries) {
      if (_started.contains(id)) continue;
      final host = _Host(this, id);
      try {
        start(host);
      } catch (e, stack) {
        debugPrint('Add-on $id did not start: $e\n$stack');
        continue;
      }
      host._commit();
      _started.add(id);
    }
  }

  /// What an add-on makes of [heard] — what was said after the wake words
  /// — the first that makes anything of it; null when none does.
  String? hearing(String heard) {
    if (heard.trim().isEmpty) return null;
    for (final (id, hear) in _hearers) {
      try {
        final shown = hear(heard);
        if (shown != null) return shown;
      } catch (e) {
        debugPrint('Add-on $id: $e');
      }
    }
    return null;
  }
}

/// One add-on's host. What it adds is kept to one side until its start has
/// returned, so one that throws halfway leaves nothing half-done behind.
class _Host implements AddonHost {
  _Host(this._to, this.id);

  final AddonAbilities _to;

  @override
  final String id;

  final _provided = <Type, Object>{};
  final _switchables = <Switchable>[];
  final _hearers = <String? Function(String)>[];
  final _settings = <AddonSettings>[];
  AddonPages? _pages;
  AddonPages? _changes;

  @override
  T? find<T extends Object>() => (_provided[T] as T?) ?? _to.find<T>();

  @override
  void provide<T extends Object>(T value) {
    if (_to._provided.containsKey(T)) {
      debugPrint('Add-on $id: a $T is provided already');
      return;
    }
    _provided.putIfAbsent(T, () => value);
  }

  @override
  void addSwitchable(Switchable thing) {
    if (_to.switchable(thing.id) != null ||
        _switchables.any((s) => s.id == thing.id)) {
      debugPrint('Add-on $id: "${thing.id}" is switched already');
      return;
    }
    _switchables.add(thing);
  }

  @override
  Switchable? switchable(String id) =>
      _switchables.where((s) => s.id == id).firstOrNull ?? _to.switchable(id);

  @override
  void hear(String? Function(String heard) hear) => _hearers.add(hear);

  @override
  void addSettings(AddonSettings section) => _settings.add(section);

  @override
  void addPages(AddonPages pages) => _pages = pages;

  @override
  void addChanges(AddonPages changes) => _changes = changes;

  @override
  String? get pagesAddress => _to.pagesAddress(id);

  void _commit() {
    _provided.forEach(
      (type, value) => _to._provided.putIfAbsent(type, () => value),
    );
    _to._switchables.addAll(_switchables);
    _to._hearers.addAll([for (final h in _hearers) (id, h)]);
    _to._settings.addAll(_settings);
    final pages = _pages;
    if (pages != null) _to._pages[id] = pages;
    final changes = _changes;
    if (changes != null) _to._changes[id] = changes;
  }
}
