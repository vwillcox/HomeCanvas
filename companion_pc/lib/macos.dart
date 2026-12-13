import 'dart:convert';
import 'dart:io';

import 'desktop.dart';

/// macOS: open, osascript, pmset and launchd. Built and tested by CI only;
/// not yet tried on a Mac.
class MacOS extends Desktop {
  MacOS({super.run, super.start, Map<String, String>? environment})
    : _env = environment ?? Platform.environment;

  final Map<String, String> _env;

  static const label = 'io.github.vwillcox.homecanvas-links';

  @override
  Future<void> openUrl(String url) => start('open', [url]);

  /// [script] run with [arguments] as its `argv`: the panel's words are
  /// never part of the script.
  Future<ProcessResult> _script(
    List<String> script,
    List<String> arguments, {
    Duration? within,
  }) => run('osascript', [
    for (final line in ['on run argv', ...script, 'end run']) ...['-e', line],
    '--',
    ...arguments,
  ], within: within);

  @override
  Future<void> notify(String title, String body) => _script(
    ['display notification (item 2 of argv) with title (item 1 of argv)'],
    [title, body],
    within: const Duration(seconds: 5),
  );

  @override
  Future<bool> askToKeepOn(String title, String body, Duration time) async {
    final result = await _script(
      [
        'set answer to display dialog (item 2 of argv) '
            'with title (item 1 of argv) buttons {"Keep it on"} '
            'giving up after ((item 3 of argv) as integer)',
        'return button returned of answer',
      ],
      [title, body, '${time.inSeconds}'],
      within: time + const Duration(seconds: 5),
    );
    return '${result.stdout}'.trim() == 'Keep it on';
  }

  @override
  Future<void> shutDown() => must('osascript', [
    '-e',
    'tell application "System Events" to shut down',
  ]);

  @override
  Future<void> sleep() => must('pmset', ['sleepnow']);

  @override
  Future<String?> wakeAddress() async {
    final route = await run('route', ['-n', 'get', 'default']);
    final card = RegExp(r'interface:\s*(\S+)').firstMatch('${route.stdout}');
    if (card == null) return null;
    final about = await run('ifconfig', [card.group(1)!]);
    return Desktop.hardwareAddress(
      RegExp(
        r'ether\s+([0-9a-fA-F:]{17})',
      ).firstMatch('${about.stdout}')?.group(1),
    );
  }

  String get _home => _env['HOME']!;

  String get program =>
      '$_home/Library/Application Support/homecanvas-links/homecanvas-links';

  File get agent => File('$_home/Library/LaunchAgents/$label.plist');

  String get logFile => '$_home/Library/Logs/homecanvas-links.log';

  String agentText() {
    String text(String s) =>
        const HtmlEscape(HtmlEscapeMode.element).convert(s);
    return '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array><string>${text(program)}</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>${text(logFile)}</string>
  <key>StandardErrorPath</key><string>${text(logFile)}</string>
</dict>
</plist>
''';
  }

  Future<String> _user() async => '${(await run('id', ['-u'])).stdout}'.trim();

  @override
  Future<String> install(String from) async {
    await place(from, program);
    await must('chmod', ['755', program]);
    await agent.parent.create(recursive: true);
    await agent.writeAsString(agentText());
    final domain = 'gui/${await _user()}';
    // Out first: an older one may be loaded. Nothing to unload is fine.
    await run('launchctl', ['bootout', '$domain/$label']);
    await must('launchctl', ['bootstrap', domain, agent.path]);
    return 'Running, and it will start when you sign in. To see what it is '
        'doing: tail -f "$logFile"';
  }

  @override
  Future<String> uninstall() async {
    await run('launchctl', ['bootout', 'gui/${await _user()}/$label']);
    if (await agent.exists()) await agent.delete();
    if (await File(program).exists()) await File(program).delete();
    return 'Removed. The pairing is kept, in case you set it up again.';
  }
}
