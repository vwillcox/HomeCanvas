import 'dart:io' show HttpRequest;

import 'package:flutter/widgets.dart';

/// What an add-on written in Dart can bring besides its widgets.
///
/// An add-on whose addon.json says `"starts": true` has, beside its
/// `widgetTypes`, a top-level function in its entry file:
///
/// ```dart
/// void start(AddonHost host) {
///   host.addSwitchable(MyHeater());
/// }
/// ```
///
/// The app calls it once, as it starts, with the add-on's own host. What it
/// adds counts only if `start` returns: one that throws is said in the log
/// and leaves nothing behind. Anything that is to run in the background —
/// a timer, a connection — starts here, and runs as long as the app does.
abstract class AddonHost {
  /// The add-on's name: "pc_control".
  String get id;

  /// One of the app's services — `ConfigService`, `HomeAssistantService`,
  /// the panel's `DeviceChannel` — or what an add-on [provide]d, by its
  /// type. Null when this panel has none.
  T? find<T extends Object>();

  /// Offers [value] to the app and to other add-ons, found by its type
  /// with [find]. The first add-on to offer a type keeps it.
  void provide<T extends Object>(T value);

  /// Something "turn … on" and "turn … off" can name, on its own or with
  /// the TV and the lights: "turn the PC off".
  void addSwitchable(Switchable thing);

  /// The [Switchable] another add-on added as [id], or null: how one
  /// add-on switches what another brings, if it is there.
  Switchable? switchable(String id);

  /// Hears what the panel itself has nothing for, before it goes to Home
  /// Assistant: [hear] is given what was said after the wake words, and
  /// returns what to show for it — "Heater on" — or null to let it go on.
  /// It may be asked twice about one thing said, once as each of the
  /// panel's two recognisers made it out.
  ///
  /// British English, as the panel's own commands are.
  void hear(String? Function(String heard) hear);

  /// A section of its own in Settings.
  void addSettings(AddonSettings section);

  /// Pages of its own on the panel's web address, for a browser on the home
  /// network to read: everything under `/addon/<id>/` is handed to [pages],
  /// with the rest of the path after that ("" for its front page). Only
  /// reading: GET and HEAD, never a change (see [addChanges]). They are there while the
  /// dashboard editor is switched on, on the editor's terms: the home
  /// network only, nothing from elsewhere let read them, and only by a
  /// browser signed in to the editor — or a paired device sending its token
  /// as a bearer token, for a script with no browser.
  void addPages(AddonPages pages);

  /// What those pages may change: a POST to `/addon/<id>/<rest>` is handed
  /// to [changes], as [addPages]' reads are. Stricter than reading: only a
  /// browser signed in to the editor, and only from a page on the panel's
  /// own address — never a paired device's token, nor a page from
  /// elsewhere. The add-on reads the body itself, however long it is, so it
  /// is the one to put a limit on it.
  void addChanges(AddonPages changes);

  /// Where those pages are, for sending to a phone or computer:
  /// "http://192.168.1.20/addon/note_taker/". Null while the editor is
  /// switched off, so there is no web address.
  String? get pagesAddress;
}

/// Answers a request for one of an add-on's pages: [rest] is its path
/// after `/addon/<id>/`. Writes and closes the response, and returns true;
/// or false, touching nothing, for the panel to say it isn't there.
typedef AddonPages = Future<bool> Function(HttpRequest request, String rest);

/// Something switched on and off by voice: "turn the PC off".
abstract class Switchable {
  /// What it is known by among the others: "pc". The first add-on to add
  /// an id keeps it.
  String get id;

  /// What it is called on screen when switched: "PC", for "PC off".
  String get label;

  /// The words that mean it, lower case: {"pc", "computer"}. Any one of
  /// them, said with "on" or "off", switches it.
  Set<String> get words;

  /// What each one of it is called, when there may be several: the
  /// computers by their names. Said instead of [words] — "turn omarchy
  /// off" — it switches that one.
  List<String> get names;

  /// Whether there is one to switch. When not, what was said goes to Home
  /// Assistant instead.
  bool get ready;

  /// Switches it, or the one called [named] — one of [names] as the voice
  /// hears it, word by word — and returns what to say when that went
  /// wrong, or null.
  Future<String?> setPower(bool on, {String? named});
}

/// The tabs of Settings, in order.
enum SettingsTab { photos, music, home, display, volumes, sharing, system }

/// A section in Settings that an add-on brings: a title, and what is in
/// it.
class AddonSettings {
  const AddonSettings({
    required this.tab,
    required this.title,
    required this.build,
  });

  /// The tab it is on, after that tab's own sections.
  final SettingsTab tab;

  /// Its title, asked for each time it is shown, so it follows a change of
  /// language.
  final String Function() title;

  final WidgetBuilder build;
}
