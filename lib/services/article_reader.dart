import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import 'article_text.dart';
import 'elevenlabs_tts.dart';
import 'plain_text.dart';
import 'tts_service.dart';
import 'http_client.dart';

/// Where the reader's words become sound. An interface so the reading —
/// fetching, chunking, looking ahead, pausing, skipping — can be tested
/// without piper or a speaker.
abstract class SpeechOutput {
  /// [text] as a sound file in [voice] (a voice's model path; null for the
  /// main voice), or null if it could not be made. With [cloud], in that
  /// ElevenLabs voice instead, where it can be.
  Future<File?> synthesise(
    String text, {
    String? voice,
    double speed = 1,
    ElevenLabsVoice? cloud,
  });

  /// Plays [file]; completes when it has finished or been stopped.
  Future<void> play(File file, double volume);
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
}

/// Piper for the voice — or ElevenLabs, when the news widget asks for it,
/// with piper whenever ElevenLabs can't — and a player of its own, so
/// reading does not disturb whatever else has a player, and can be paused
/// on its own.
class PiperSpeechOutput implements SpeechOutput {
  PiperSpeechOutput(this.tts, {ElevenLabsTts? elevenLabs})
    : elevenLabs = elevenLabs ?? ElevenLabsTts();

  final TtsService tts;
  final ElevenLabsTts elevenLabs;
  Player? _player;
  Completer<void>? _playing;
  StreamSubscription<bool>? _done;

  @override
  Future<File?> synthesise(
    String text, {
    String? voice,
    double speed = 1,
    ElevenLabsVoice? cloud,
  }) async {
    if (cloud != null) {
      final file = await elevenLabs.synthesise(text, cloud, speed: speed);
      if (file != null) return file;
    }
    return tts.synthesise(text, voice: voice, speed: speed);
  }

  @override
  Future<void> play(File file, double volume) async {
    final player = _player ??= Player();
    final playing = _playing = Completer<void>();
    await _done?.cancel();
    _done = player.stream.completed.listen((done) {
      if (done && !playing.isCompleted) playing.complete();
    });
    await player.setVolume(volume);
    await player.open(Media(file.path));
    await playing.future;
  }

  @override
  Future<void> pause() async => _player?.pause();

  @override
  Future<void> resume() async => _player?.play();

  @override
  Future<void> stop() async {
    await _player?.stop();
    final playing = _playing;
    if (playing != null && !playing.isCompleted) playing.complete();
  }

  void dispose() {
    _done?.cancel();
    _player?.dispose();
    _player = null;
  }
}

enum ReaderStatus { idle, fetching, reading, paused }

/// Reads a news article out loud, a paragraph at a time.
///
/// Tapping **Read aloud** on a headline fetches the page, takes the article
/// out of it ([ArticleText]) and reads it through piper, on the Pi. Each piece
/// is synthesised while the one before is being said, so the reading runs on
/// without a pause to think between paragraphs. When the page cannot be read
/// — a paywall, a video page, no network — it reads the feed's own summary
/// instead, and says so.
///
/// Anything playing is paused while it reads and carries on afterwards;
/// music under a voice is two things nobody can follow.
class ArticleReader extends ChangeNotifier {
  ArticleReader({
    required this.output,
    required this.volume,
    this.onStart,
    this.onEnd,
    this.voiceFor,
    this.voiceId,
    Future<String> Function(String url)? fetch,
  }) : _fetch = fetch ?? _fetchPage;

  /// A voice's id for settings ([TtsService.voiceId]), to look up its speed.
  final String Function(String voicePath)? voiceId;

  /// The voice for an article's author — the same one every time for the
  /// same name ([TtsService.voiceFor]). Null, or a null answer, is the main
  /// voice.
  final Future<String?> Function(String? author)? voiceFor;

  final SpeechOutput output;

  /// How loud, 0–100: the kiosk's speech volume, read at each piece so a
  /// change in Settings is heard straight away.
  final double Function() volume;

  /// [volume] for what is being read now, when it has one of its own.
  double Function()? _volume;

  /// Called as reading begins and after it ends, however it ends — for
  /// pausing the music and bringing it back.
  final VoidCallback? onStart;
  final VoidCallback? onEnd;

  final Future<String> Function(String url) _fetch;

  ReaderStatus _status = ReaderStatus.idle;
  ReaderStatus get status => _status;
  bool get active => _status != ReaderStatus.idle;

  String _title = '';
  String get title => _title;

  /// Who wrote it, when the page says.
  String? _author;
  String? get author => _author;

  /// The voice this reading is in, and how fast.
  String? _voice;
  double _speed = 1;

  /// The ElevenLabs voice this reading is in, if it is one.
  ElevenLabsVoice? _cloud;

  /// The link being read, so the news tile can mark its headline.
  String? _link;
  String? get link => _link;

  /// The feed's summary is being read, because the page could not be.
  bool _summaryOnly = false;
  bool get summaryOnly => _summaryOnly;

  List<String> _chunks = const [];
  int _index = 0;

  /// How far through: the piece being said, and how many there are.
  int get position => _index;
  int get total => _chunks.length;

  /// Each reading gets a number; anything still running from an older one
  /// sees the number has moved on and stops quietly.
  int _run = 0;
  bool _skipping = false;
  bool _started = false;

  /// Reads the article at [link], or [summary] if it cannot be fetched.
  /// [speeds] is each voice's pace by id ("main", "en_GB-alan-medium"), from
  /// the news widget's settings; [sayAuthor] adds "By …" after the headline.
  Future<void> read({
    required String title,
    String? link,
    String? summary,
    String? source,
    Map<String, double> speeds = const {},
    bool sayAuthor = true,
    ElevenLabsVoice? cloud,
  }) async {
    // Taking over from a reading already going, the music stays paused
    // rather than coming back for a moment in between.
    final taking = _started;
    final run = ++_run;
    if (taking) await output.stop();
    _title = plainText(title);
    _volume = null;
    _author = null;
    _voice = null;
    _cloud = cloud;
    _link = link;
    _summaryOnly = false;
    _chunks = const [];
    _index = 0;
    _set(ReaderStatus.fetching);
    if (!taking) {
      _started = true;
      onStart?.call();
    }

    Article? article;
    if (link != null) {
      try {
        final page = await _fetch(link);
        Article? extract(String p) =>
            ArticleText.extract(p, fallbackTitle: title);
        // A real news page, hundreds of kilobytes of HTML, is picked apart
        // on another isolate: long enough to parse to stall the screen. A
        // small one is not worth the hand-over.
        article = page.length > 64 * 1024
            ? await compute(extract, page)
            : extract(page);
      } catch (e) {
        debugPrint('Reader: could not fetch $link: $e');
      }
    }
    if (run != _run) return;

    final parts = <String>['$_title.'];
    if (article != null) {
      _author = article.author;
      // An ElevenLabs reading is all in the one voice chosen for it.
      _voice = cloud == null ? await voiceFor?.call(_author) : null;
      if (run != _run) return;
      if (_author != null && sayAuthor) parts.add('By $_author.');
      if (source != null && source.isNotEmpty) parts.add('From $source.');
      parts.addAll(article.paragraphs);
    } else if (summary != null && summary.trim().isNotEmpty) {
      _summaryOnly = true;
      parts.add("The article itself couldn't be read, so here is the summary.");
      parts.add(ArticleText.clean(summary));
    } else {
      parts.add("Sorry, there's nothing here that can be read out.");
    }
    // Whatever the source — the page, its embedded text, the feed's summary,
    // the headline — nothing encoded reaches the voice.
    final id = _voice == null ? 'main' : (voiceId?.call(_voice!) ?? 'main');
    _speed = speeds[id] ?? 1;
    _chunks = speakableChunks(
      parts.map(speakable).where((p) => p.isNotEmpty).toList(),
    );
    _set(ReaderStatus.reading);
    await _readFrom(run);
  }

  /// Reads [paragraphs] the panel put together itself — the day's brief —
  /// as an article is read: the music paused, the reading bar up under
  /// [title], in the main voice. An answer to something asked is said at
  /// the speech [volume], which is quieter at night, not an article's.
  Future<void> say({
    required String title,
    required List<String> paragraphs,
    double Function()? volume,
  }) async {
    final taking = _started;
    final run = ++_run;
    if (taking) await output.stop();
    _title = plainText(title);
    _volume = volume;
    _author = null;
    _voice = null;
    _cloud = null;
    _link = null;
    _summaryOnly = false;
    _speed = 1;
    _index = 0;
    _chunks = speakableChunks(
      paragraphs.map(speakable).where((p) => p.isNotEmpty).toList(),
    );
    if (_chunks.isEmpty) {
      if (taking) await _finish();
      return;
    }
    if (!taking) {
      _started = true;
      onStart?.call();
    }
    _set(ReaderStatus.reading);
    await _readFrom(run);
  }

  Future<void> _readFrom(int run) async {
    final voice = _voice;
    final speed = _speed;
    final cloud = _cloud;
    Future<File?>? next = output.synthesise(
      _chunks[_index],
      voice: voice,
      speed: speed,
      cloud: cloud,
    );
    try {
      while (run == _run && _index < _chunks.length) {
        final file = await next;
        // Start on the next piece while this one is said.
        next = _index + 1 < _chunks.length
            ? output.synthesise(
                _chunks[_index + 1],
                voice: voice,
                speed: speed,
                cloud: cloud,
              )
            : null;
        if (run != _run) {
          _discard(file);
          break;
        }
        if (file != null) {
          await output.play(file, (_volume ?? volume)());
          _discard(file);
        }
        if (run != _run) break;
        _skipping = false;
        _index++;
        notifyListeners();
      }
    } finally {
      if (next != null) unawaited(next.then(_discard));
      if (run == _run) await _finish();
    }
  }

  /// Holds the reading where it is.
  Future<void> pause() async {
    if (_status != ReaderStatus.reading) return;
    await output.pause();
    _set(ReaderStatus.paused);
  }

  Future<void> resume() async {
    if (_status != ReaderStatus.paused) return;
    await output.resume();
    _set(ReaderStatus.reading);
  }

  /// On to the next paragraph.
  Future<void> skip() async {
    if (_status != ReaderStatus.reading && _status != ReaderStatus.paused) {
      return;
    }
    if (_skipping) return;
    _skipping = true;
    if (_status == ReaderStatus.paused) _set(ReaderStatus.reading);
    await output.stop();
  }

  /// Stops reading altogether.
  Future<void> stop() async {
    if (!active) return;
    _run++;
    await output.stop();
    await _finish();
  }

  Future<void> _finish() async {
    _chunks = const [];
    _index = 0;
    _link = null;
    _author = null;
    _voice = null;
    _cloud = null;
    _skipping = false;
    _set(ReaderStatus.idle);
    if (_started) {
      _started = false;
      onEnd?.call();
    }
  }

  void _set(ReaderStatus s) {
    _status = s;
    notifyListeners();
  }

  static void _discard(File? f) {
    if (f == null) return;
    f.delete().catchError((_) => f);
  }

  /// A browser's user agent: some sites serve a stripped page, or nothing,
  /// to anything that does not look like one.
  static final Dio _dio = httpClient(
    responseType: ResponseType.bytes,
    headers: {
      'User-Agent':
          'Mozilla/5.0 (X11; Linux aarch64; rv:128.0) Gecko/20100101 '
          'Firefox/128.0',
      'Accept': 'text/html,application/xhtml+xml',
      'Accept-Language': 'en-GB,en;q=0.8',
    },
  );

  /// The most of a page taken: news pages run to a few hundred kilobytes,
  /// and a link can point at anything.
  static const int _maxPage = 5 * 1024 * 1024;

  static Future<String> _fetchPage(String url) async {
    final cancel = CancelToken();
    final r = await _dio.get<List<int>>(
      url,
      cancelToken: cancel,
      onReceiveProgress: (got, _) {
        if (got > _maxPage) cancel.cancel('page too large');
      },
    );
    final bytes = r.data;
    return bytes == null ? '' : utf8.decode(bytes, allowMalformed: true);
  }
}
