import 'dart:io';

import 'package:homecanvas_links/collector.dart';
import 'package:homecanvas_links/desktop.dart';
import 'package:homecanvas_links/store.dart';

const version = '2.1.0-alpha.1';

const usage =
    '''
homecanvas-links $version — links from the HomeCanvas panel, and switching
this computer off when it asks.

  homecanvas-links setup ADDRESS TOKEN [NAME]
        pair with the panel: its address, and a token from its
        Settings → Sharing → Paired devices
  homecanvas-links install      start at sign-in, and now
  homecanvas-links              collect until stopped
  homecanvas-links --once       collect what is waiting, then stop
  homecanvas-links uninstall    stop starting at sign-in
  homecanvas-links --version
''';

Future<void> main(List<String> arguments) async {
  final args = [...arguments];
  var log = stdout.writeln as void Function(String);
  // Where there is no journal to keep what it says.
  final at = args.indexOf('--log');
  if (at >= 0 && at + 1 < args.length) {
    log = _toFile(File(args[at + 1]));
    args.removeRange(at, at + 2);
  }

  final store = Store(Store.defaultDir());
  final desktop = Desktop.here();
  final collector = Collector(store: store, desktop: desktop, log: log);

  switch (args) {
    case ['setup', final address, final token]:
      exitCode = await _setup(collector, address, token, null);
    case ['setup', final address, final token, final name]:
      exitCode = await _setup(collector, address, token, name);
    case [] || ['run']:
      exitCode = await collector.run();
    case ['--once']:
      exitCode = await collector.run(once: true);
    case ['install']:
      final program = Platform.resolvedExecutable;
      if (RegExp(r'[/\\]dart(vm)?(\.exe)?$').hasMatch(program)) {
        stderr.writeln('Install the built program, not one run by Dart.');
        exitCode = 64;
      } else if (await store.config() == null) {
        stderr.writeln('Set it up first: homecanvas-links setup ADDRESS TOKEN');
        exitCode = 64;
      } else {
        stdout.writeln(await desktop.install(program));
      }
    case ['uninstall']:
      stdout.writeln(await desktop.uninstall());
    case ['--version']:
      stdout.writeln(version);
    default:
      stderr.write(usage);
      exitCode = 64;
  }
}

/// Saves where the panel is, then asks it once, to say whether that works —
/// and so the panel lists this computer straight away.
Future<int> _setup(
  Collector collector,
  String address,
  String token,
  String? name,
) async {
  final store = collector.store;
  final config = Config.of(address, token, name);
  await store.saveConfig(config);
  final key = await store.deviceKey();
  stdout.writeln(
    'Saved. This computer\'s key is ${await store.deviceKeyId()}.',
  );
  try {
    // Nothing is acted on here: it is all still there for the run.
    await collector.collect(
      config,
      key,
      after: await store.after(),
      hold: Duration.zero,
    );
  } catch (e) {
    stderr.writeln(e is PanelRefused ? '$e' : 'Could not reach the panel: $e');
    return 1;
  }
  stdout.writeln(
    'The panel answered. To have it start when you sign in: '
    'homecanvas-links install',
  );
  return 0;
}

/// Appends to [file], starting it again past a quarter of a megabyte.
void Function(String) _toFile(File file) {
  try {
    file.parent.createSync(recursive: true);
    if (file.existsSync() && file.lengthSync() > 256 * 1024) {
      file.renameSync('${file.path}.old');
    }
  } on FileSystemException {
    // Said nowhere is better than not running.
  }
  return (message) {
    try {
      file.writeAsStringSync(
        '${DateTime.now().toIso8601String()} $message\n',
        mode: FileMode.append,
      );
    } on FileSystemException {
      // As above.
    }
  };
}
