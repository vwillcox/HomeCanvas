import 'dart:io';

import 'linux.dart';
import 'macos.dart';
import 'windows.dart';

/// Runs a program and waits for it. Every program the helper runs goes
/// through one of these — so a test can stand in for it, and never switch
/// the computer it runs on off.
typedef Run =
    Future<ProcessResult> Function(
      String program,
      List<String> arguments, {
      Map<String, String>? environment,
      Duration? within,
    });

/// Starts a program and leaves it running.
typedef Start = Future<void> Function(String program, List<String> arguments);

Future<ProcessResult> runProgram(
  String program,
  List<String> arguments, {
  Map<String, String>? environment,
  Duration? within,
}) async {
  final process = await Process.start(
    program,
    arguments,
    environment: environment,
  );
  final out = process.stdout.transform(systemEncoding.decoder).join();
  final err = process.stderr.transform(systemEncoding.decoder).join();
  var code = process.exitCode;
  if (within != null) {
    code = code.timeout(
      within,
      onTimeout: () {
        process.kill();
        return -1;
      },
    );
  }
  final exit = await code;
  return ProcessResult(process.pid, exit, await out, await err);
}

Future<void> startProgram(String program, List<String> arguments) =>
    Process.start(program, arguments, mode: ProcessStartMode.detached);

/// What the helper asks of the computer it is on.
abstract class Desktop {
  Desktop({this.run = runProgram, this.start = startProgram});

  final Run run;
  final Start start;

  factory Desktop.here() {
    if (Platform.isWindows) return Windows();
    if (Platform.isMacOS) return MacOS();
    return Linux();
  }

  /// Opens a web page in the browser.
  Future<void> openUrl(String url);

  /// A passing notice.
  Future<void> notify(String title, String body);

  /// A notice with a "Keep it on" button, up for [time]: true when it was
  /// pressed. Returns as soon as the notice is gone, however it went.
  Future<bool> askToKeepOn(String title, String body, Duration time);

  Future<void> shutDown();

  Future<void> sleep();

  /// The hardware address of the card the default route leaves by — the one
  /// a Wake-on-LAN packet from the panel would reach — or null.
  Future<String?> wakeAddress();

  /// Has the helper, now at [program], start at sign-in, and now.
  Future<String> install(String program);

  /// Stops that.
  Future<String> uninstall();

  /// [address] as the panel takes it, "aa:bb:cc:dd:ee:ff", or null when it
  /// is not one.
  static String? hardwareAddress(String? address) {
    final a = address?.trim().toLowerCase().replaceAll('-', ':');
    if (a == null || !RegExp(r'^([0-9a-f]{2}:){5}[0-9a-f]{2}$').hasMatch(a)) {
      return null;
    }
    return a == '00:00:00:00:00:00' ? null : a;
  }

  /// [run], and a [StateError] when the program fails.
  Future<void> must(String program, List<String> arguments) async {
    final result = await run(program, arguments);
    if (result.exitCode != 0) {
      throw StateError(
        '$program ${arguments.join(' ')} failed: '
        '${'${result.stderr}'.trim()}',
      );
    }
  }

  /// Copies the running helper to [to], unless it is already there.
  Future<void> place(String from, String to) async {
    if (File(from).absolute.path == File(to).absolute.path) return;
    await File(to).parent.create(recursive: true);
    // Beside it and then over it: a running program cannot be written into.
    final part = '$to.part';
    await File(from).copy(part);
    await File(part).rename(to);
  }
}
