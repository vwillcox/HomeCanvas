import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:home_canvas/services/feed_service.dart';

/// Real requests, to a server of the test's own.
void main() {
  const rss =
      '<rss version="2.0"><channel><title>T</title>'
      '<item><title>One</title></item></channel></rss>';

  test(
    'ready waits for a fetch already going, and forget lets it go',
    () async {
      HttpOverrides.global = null;
      var asked = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        asked++;
        await Future<void>.delayed(const Duration(milliseconds: 200));
        r.response.write(rss);
        await r.response.close();
      });
      addTearDown(() => server.close(force: true));
      final url = 'http://127.0.0.1:${server.port}/rss';
      final feeds = FeedService();
      addTearDown(feeds.dispose);

      // A tile asks, which starts a fetch and has nothing yet.
      expect(feeds.feed(url), isEmpty);
      await feeds.ready([url]);
      expect(feeds.feed(url).single.title, 'One');
      expect(asked, 1);

      // Fresh, so not asked for again.
      await feeds.ready([url]);
      expect(asked, 1);

      feeds.forget(url);
      expect(feeds.refreshedAt(url), isNull);
    },
  );

  test('ready gives up on a feed that never answers', () async {
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((_) {});
    addTearDown(() => server.close(force: true));
    final feeds = FeedService();
    addTearDown(feeds.dispose);
    final watch = Stopwatch()..start();
    await feeds.ready([
      'http://127.0.0.1:${server.port}/rss',
    ], within: const Duration(milliseconds: 300));
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });
}
