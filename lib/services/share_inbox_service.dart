import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

import '../config/app_config.dart' show ShareInboxSettings;
import 'config_service.dart';
import 'link_outbox.dart';
import 'panel_link.dart';
import 'parcel_carriers.dart';
import 'tts_service.dart';
import 'media_cache.dart';

/// What arrived. [notice] is the panel's own news rather than a share — a
/// Mastodon or Bluesky notification — given the same card and chime.
/// [parcel] is a tracking link or number, for the Parcels tile.
enum ShareType { link, text, image, gif, video, notice, parcel }

/// One thing someone shared to the kiosk from the companion app.
class SharedItem {
  final ShareType type;
  final String sender;

  /// The link URL or the raw text, for [ShareType.link]/[ShareType.text].
  final String? content;

  /// Local file path, for [ShareType.image]/[ShareType.gif]/[ShareType.video].
  final String? localPath;

  /// For [ShareType.notice]: what the card says, where a share says who it
  /// is from. [sender] is then where the notice is from — "Mastodon".
  /// For [ShareType.parcel]: what the sender called it, if anything.
  final String? title;

  /// For [ShareType.parcel]: the parcel [content] was found to be. For a
  /// [ShareType.notice], the parcel it is news of.
  final ParcelRef? parcel;

  SharedItem({
    required this.type,
    required this.sender,
    this.content,
    this.localPath,
    this.title,
    this.parcel,
  });
}

/// The cards that come up over whatever is on screen — what was shared from
/// a phone, and the panel's own news — queued for [IncomingShareOverlay] to
/// show, with their chime, read-aloud and Do Not Disturb.
///
/// What arrives from a phone is taken in by the **Phone sharing** add-on,
/// which hands it here with [add]. The panel's own news, Mastodon's and
/// Bluesky's among it, comes by [notice], add-on or not.
class ShareInboxService extends ChangeNotifier {
  /// The app gives it the panel's [link]; without one — a test — it makes
  /// its own, which listens on nothing.
  ShareInboxService(this._configService, {PanelLink? link})
    : link = link ?? _unheard(_configService);

  static PanelLink _unheard(ConfigService config) => PanelLink(
    config,
    outbox: LinkOutbox(
      senders: () => config.config.shareInbox.senderTokens.map((t) => t.name),
      persist: false,
    ),
  );

  final ConfigService _configService;

  /// The panel's port, which the deck arrives through.
  final PanelLink link;

  /// A request as the port would handle it, for StreamerDeck 1.0.1's test,
  /// which has a server of its own.
  @visibleForTesting
  Future<void> handle(HttpRequest request) => link.handle(request);

  Player? _chime;
  String? _chimePath;

  /// Reads notes aloud. Injected rather than constructed here so the inbox
  /// does not depend on speech existing at all.
  TtsService? speech;

  final List<SharedItem> _queue = [];

  /// Called when something lands. A hook rather than a dependency because the
  /// screen service is built after this one, and because the inbox has no
  /// business knowing how the panel is switched on.
  Future<void> Function()? onItemArrived;

  /// Told about each thing shared, so text can also go on the Notes board.
  void Function(SharedItem item)? onShared;

  LinkRoute? _onDeck;

  /// StreamerDeck on a computer, connecting to drive the deck (`GET
  /// /deck`): handed the request and whose token let it in. The deck is an
  /// add-on, StreamerDeck, which sets this once the app is up; null —
  /// without it — answers nobody.
  LinkRoute? get onDeck => _onDeck;
  set onDeck(LinkRoute? deck) {
    _onDeck = deck;
    link.route('GET', '/deck', deck);
    if (deck != null) link.use('streamerdeck');
  }

  ShareInboxSettings get _settings => _configService.config.shareInbox;

  SharedItem? get current => _queue.isEmpty ? null : _queue.first;
  int get pendingCount => _queue.length;

  Future<void> start() async {
    await _extractChimeAsset();
    // The queue is not kept across a restart, so any file still here belongs
    // to a share nobody can open any more.
    await clearFolder(sharedDir);
  }

  /// Where shared photos and videos are kept until they have been seen.
  static Directory get sharedDir =>
      Directory(p.join(HomeCanvasCache.root, 'shared'));

  /// Empties [dir] of files, leaving the folder.
  @visibleForTesting
  static Future<void> clearFolder(Directory dir) async {
    try {
      if (!await dir.exists()) return;
      await for (final e in dir.list()) {
        if (e is File) {
          try {
            await e.delete();
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('ShareInbox: could not clear ${dir.path}: $e');
    }
  }

  /// Puts up a card of the panel's own — [title] on it, [text] when it is
  /// opened — with the chime a share gets, and wakes the screen for it,
  /// unless Do Not Disturb is on.
  ///
  /// A notice about [parcel] opens it, rather than [text]. One that is
  /// [first] goes in front of any cards already waiting: someone is waiting
  /// on it. It is returned, for [withdraw].
  SharedItem notice({
    required String from,
    required String title,
    required String text,
    ParcelRef? parcel,
    bool first = false,
  }) {
    final item = SharedItem(
      type: ShareType.notice,
      sender: from,
      title: title,
      content: text,
      parcel: parcel,
    );
    add(item, first: first);
    return item;
  }

  /// Takes [item]'s card down unopened, if it is still up or waiting: a
  /// notice that has stopped being true.
  void withdraw(SharedItem item) {
    if (_queue.remove(item)) notifyListeners();
  }

  /// Queues [item]'s card — in front of the rest when it is [first] — tells
  /// [onShared], and — unless Do Not Disturb is on — chimes, reads a note
  /// out if that is switched on, and wakes the screen.
  void add(SharedItem item, {bool first = false}) {
    if (first) {
      _queue.insert(0, item);
    } else {
      _queue.add(item);
    }
    notifyListeners();
    onShared?.call(item);
    if (!_settings.dndMuted) {
      unawaited(_playChime());
      unawaited(_speak(item));
    }
    // Left to decide for itself whether Do Not Disturb applies.
    unawaited(onItemArrived?.call());
  }

  /// Copied out of the asset bundle once on startup so media_kit can play it
  /// as a plain local file — the same, already-proven path every other
  /// sound/video in this app plays from, rather than relying on any
  /// asset-URI scheme support.
  Future<void> _extractChimeAsset() async {
    try {
      final bytes = await rootBundle.load('assets/sounds/incoming.wav');
      final path = p.join(HomeCanvasCache.root, 'incoming.wav');
      await File(path).writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      _chimePath = path;
    } catch (e) {
      debugPrint('ShareInbox could not extract chime asset: $e');
    }
  }

  /// Reads a shared note out, if that is switched on.
  ///
  /// Text only. A photo has nothing to read, and a link read aloud is a
  /// stream of letters nobody can follow — the chime already says something
  /// arrived, and the screen says what.
  Future<void> _speak(SharedItem item) async {
    if (!_settings.speakNotes) return;
    if (item.type != ShareType.text) return;
    final tts = speech;
    if (tts == null) return;
    final parts = TtsService.announcementParts(
      item.content ?? '',
      item.sender,
      withSender: _settings.speakSender,
    );
    if (parts.isEmpty) return;
    // After the chime rather than over it.
    await Future<void>.delayed(const Duration(milliseconds: 900));
    await tts.speakAll(parts, volume: _settings.speechOut);
  }

  Future<void> _playChime() async {
    final path = _chimePath;
    if (path == null) return;
    try {
      // Its own Player instance, separate from whatever's playing
      // music/video, so this volume is independent of that one.
      final chime = _chime ??= Player();
      await chime.setVolume(_settings.notificationOut);
      await chime.open(Media(path));
    } catch (e) {
      debugPrint('ShareInbox chime error: $e');
    }
  }

  /// Takes [current] off the queue, as it is opened. Its file stays until
  /// [discard] once it has been looked at.
  void dequeue() {
    if (_queue.isNotEmpty) _queue.removeAt(0);
    notifyListeners();
  }

  /// Turns [current] away unopened, and its file with it: there is no way
  /// back to a share once its card has gone.
  void dismiss() {
    final item = current;
    dequeue();
    if (item != null) unawaited(discard(item));
  }

  /// Deletes [item]'s photo or video, once it has been seen. Shares are
  /// shown once, not kept, and without this every one ever sent stayed on
  /// the disk.
  Future<void> discard(SharedItem item) async {
    final path = item.localPath;
    if (path == null) return;
    try {
      await File(path).delete();
    } catch (_) {}
  }

  @override
  void dispose() {
    _chime?.dispose();
    super.dispose();
  }
}
