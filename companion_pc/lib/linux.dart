import 'dart:io';

import 'desktop.dart';

/// Linux: notify-send, xdg-open and systemd.
class Linux extends Desktop {
  Linux({
    super.run,
    super.start,
    String? root,
    Map<String, String>? environment,
  }) : _root = root ?? '',
       _env = environment ?? Platform.environment;

  /// Where /proc and /sys are, for a test.
  final String _root;
  final Map<String, String> _env;

  static const service = 'homecanvas-links.service';

  @override
  Future<void> openUrl(String url) => start('xdg-open', [url]);

  @override
  Future<void> notify(String title, String body) async {
    await run('notify-send', [
      '-a',
      'HomeCanvas',
      '-i',
      'web-browser',
      // What follows is the panel's words, never an option.
      '--',
      title,
      body,
    ], within: const Duration(seconds: 5));
  }

  @override
  Future<bool> askToKeepOn(String title, String body, Duration time) async {
    final result = await run('notify-send', [
      '-a',
      'HomeCanvas',
      '-u',
      'critical',
      '-i',
      'system-shutdown',
      '-t',
      '${time.inMilliseconds}',
      '-A',
      'keep=Keep it on',
      '--wait',
      '--',
      title,
      body,
    ], within: time + const Duration(seconds: 5));
    return '${result.stdout}'.trim() == 'keep';
  }

  @override
  Future<void> shutDown() => must('systemctl', ['poweroff']);

  @override
  Future<void> sleep() => must('systemctl', ['suspend']);

  @override
  Future<String?> wakeAddress() async {
    try {
      final routes = await File('$_root/proc/net/route').readAsLines();
      for (final line in routes.skip(1)) {
        final fields = line.split(RegExp(r'\s+'));
        if (fields.length > 1 && fields[1] == '00000000') {
          return Desktop.hardwareAddress(
            await File(
              '$_root/sys/class/net/${fields[0]}/address',
            ).readAsString(),
          );
        }
      }
    } on FileSystemException {
      // No such card, or not a real one.
    }
    return null;
  }

  String get _home => _env['HOME']!;

  String get _configHome => (_env['XDG_CONFIG_HOME'] ?? '').isNotEmpty
      ? _env['XDG_CONFIG_HOME']!
      : '$_home/.config';

  String get program => '$_home/.local/bin/homecanvas-links';

  File get unit => File('$_configHome/systemd/user/$service');

  /// Tied to the graphical session, since what it does is open a browser
  /// there.
  String unitText() =>
      '''
[Unit]
Description=Open links sent from the HomeCanvas panel
After=graphical-session.target
PartOf=graphical-session.target

[Service]
ExecStart="$program"
Restart=always
RestartSec=10

[Install]
WantedBy=graphical-session.target
''';

  @override
  Future<String> install(String from) async {
    await place(from, program);
    await must('chmod', ['755', program]);
    await unit.parent.create(recursive: true);
    await unit.writeAsString(unitText());
    await must('systemctl', ['--user', 'daemon-reload']);
    await must('systemctl', ['--user', 'enable', service]);
    // Restarted rather than started: an older one may be running.
    await must('systemctl', ['--user', 'restart', service]);
    return 'Running, and it will start when you sign in. To see what it is '
        'doing: journalctl --user -u homecanvas-links -f';
  }

  @override
  Future<String> uninstall() async {
    await run('systemctl', ['--user', 'disable', '--now', service]);
    if (await unit.exists()) await unit.delete();
    await run('systemctl', ['--user', 'daemon-reload']);
    if (await File(program).exists()) await File(program).delete();
    return 'Removed. The pairing is kept, in case you set it up again.';
  }
}
