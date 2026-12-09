import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'package:home_canvas/models/immich_models.dart';
import 'package:home_canvas/services/media_source.dart';

/// A made-up server, in the shape Immich builds its links.
class _Source with ImmichUrls implements MediaSource {
  @override
  String get baseUrl => 'http://photos.example';
  @override
  Map<String, String> get authHeaders => const {};
}

/// Two frames, red then blue, looping: a GIF as small as one can be.
final _twoFrames = base64.decode(
  'R0lGODlhAgACAPAAAP8AAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAAAgACAA'
  'ACAoRRACH5BAAKAAAALAAAAAACAAIAgAAA/wAAAAIChFEAOw==',
);

Asset _asset(Map<String, dynamic> extra) =>
    Asset.fromJson({'id': 'a1', 'type': 'IMAGE', ...extra});

void main() {
  final source = _Source();

  group('a GIF is known', () {
    test('by the type Immich gives it', () {
      final a = _asset({
        'originalFileName': 'cat',
        'originalMimeType': 'image/gif',
      });
      expect(a.isGif, isTrue);
      expect(a.mimeType, 'image/gif');
    });

    test('by its name, when the server leaves the type out', () {
      expect(_asset({'originalFileName': 'DANCE.GIF'}).isGif, isTrue);
    });

    test('and nothing else is taken for one', () {
      expect(
        _asset({
          'originalFileName': 'IMG_0001.jpg',
          'originalMimeType': 'image/jpeg',
        }).isGif,
        isFalse,
      );
      expect(_asset({}).isGif, isFalse);
      // A clip that only has .gif in its name is still a video.
      expect(
        Asset.fromJson({
          'id': 'v1',
          'type': 'VIDEO',
          'originalFileName': 'clip.gif',
        }).isGif,
        isFalse,
      );
    });
  });

  group('the viewer shows', () {
    test('a GIF from its original, which moves', () {
      final gif = _asset({'originalMimeType': 'image/gif'});
      expect(source.shownUrl(gif), source.originalUrl('a1'));
      // If the original won't come, its still is better than nothing.
      expect(source.shownFallbackUrl(gif), source.previewUrl('a1'));
    });

    test('a photo from its preview, as before', () {
      final photo = _asset({'originalMimeType': 'image/jpeg'});
      expect(source.shownUrl(photo), source.previewUrl('a1'));
      expect(source.shownFallbackUrl(photo), source.originalUrl('a1'));
    });
  });

  testWidgets('the engine reads every frame of a GIF', (tester) async {
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(_twoFrames);
      expect(codec.frameCount, 2);
      expect(codec.repetitionCount, -1); // loops for ever
      codec.dispose();
    });
  });
}
