import 'dart:io';

import 'desktop.dart';

/// Windows: rundll32, PowerShell and the sign-in Run key. Built and tested
/// by CI only; not yet tried on a Windows computer.
///
/// The PowerShell scripts never change: what the panel says reaches them in
/// the environment, so none of it can be run.
class Windows extends Desktop {
  Windows({super.run, super.start, Map<String, String>? environment})
    : _env = environment ?? Platform.environment;

  final Map<String, String> _env;

  static const runKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const runValue = 'HomeCanvasLinks';

  Future<ProcessResult> _powershell(
    String script, {
    Map<String, String>? environment,
    Duration? within,
  }) => run(
    'powershell',
    ['-NoProfile', '-NonInteractive', '-Command', script],
    environment: environment,
    within: within,
  );

  @override
  Future<void> openUrl(String url) =>
      start('rundll32', ['url.dll,FileProtocolHandler', url]);

  static const notifyScript = r'''
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$icon = New-Object System.Windows.Forms.NotifyIcon
$icon.Icon = [System.Drawing.SystemIcons]::Information
$icon.Visible = $true
$icon.ShowBalloonTip(5000, $env:HC_TITLE, $env:HC_BODY, 'None')
Start-Sleep -Seconds 6
$icon.Dispose()
''';

  @override
  Future<void> notify(String title, String body) => _powershell(
    notifyScript,
    environment: {'HC_TITLE': title, 'HC_BODY': body},
    within: const Duration(seconds: 15),
  );

  /// A small window that stays on top. Enter keeps the computer on.
  static const keepOnScript = r'''
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$form = New-Object System.Windows.Forms.Form
$form.Text = $env:HC_TITLE
$form.TopMost = $true
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.ClientSize = New-Object System.Drawing.Size(420, 140)
$label = New-Object System.Windows.Forms.Label
$label.Text = $env:HC_TITLE + [Environment]::NewLine + $env:HC_BODY
$label.SetBounds(20, 20, 380, 60)
$button = New-Object System.Windows.Forms.Button
$button.Text = 'Keep it on'
$button.SetBounds(150, 90, 120, 32)
$button.Add_Click({ $script:kept = $true; $form.Close() })
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = [int]$env:HC_MILLISECONDS
$timer.Add_Tick({ $form.Close() })
$form.Controls.AddRange(@($label, $button))
$form.AcceptButton = $button
$timer.Start()
[void]$form.ShowDialog()
if ($script:kept) { Write-Output 'keep' }
''';

  @override
  Future<bool> askToKeepOn(String title, String body, Duration time) async {
    final result = await _powershell(
      keepOnScript,
      environment: {
        'HC_TITLE': title,
        'HC_BODY': body,
        'HC_MILLISECONDS': '${time.inMilliseconds}',
      },
      within: time + const Duration(seconds: 15),
    );
    return '${result.stdout}'.trim() == 'keep';
  }

  @override
  Future<void> shutDown() => must('shutdown', ['/s', '/t', '0']);

  @override
  Future<void> sleep() async {
    // Not rundll32 powrprof: with hibernation on, that hibernates.
    final result = await _powershell(
      'Add-Type -AssemblyName System.Windows.Forms; '
      r"[void][System.Windows.Forms.Application]::SetSuspendState('Suspend', $false, $false)",
    );
    if (result.exitCode != 0) {
      throw StateError('Could not sleep: ${'${result.stderr}'.trim()}');
    }
  }

  @override
  Future<String?> wakeAddress() async {
    final result = await _powershell(
      "(Get-NetRoute -DestinationPrefix '0.0.0.0/0' | "
      'Sort-Object -Property RouteMetric | Select-Object -First 1 | '
      'Get-NetAdapter).MacAddress',
      within: const Duration(seconds: 20),
    );
    return Desktop.hardwareAddress('${result.stdout}');
  }

  String get _folder => '${_env['LOCALAPPDATA']}\\HomeCanvas';

  String get program => '$_folder\\homecanvas-links.exe';

  String get logFile => '$_folder\\homecanvas-links.log';

  /// Without `conhost --headless` a console window would sit open from
  /// sign-in on.
  List<String> get command => [
    '--headless',
    '"$program"',
    'run',
    '--log',
    '"$logFile"',
  ];

  /// Stops a copy already running, but not this one.
  Future<void> _stop() => run('taskkill', [
    '/F',
    '/IM',
    'homecanvas-links.exe',
    '/FI',
    'PID ne $pid',
  ]);

  @override
  Future<String> install(String from) async {
    // Stopped even when run from where it goes: one already collecting would
    // leave two, each with its own notice.
    await _stop();
    if (File(from).absolute.path != File(program).absolute.path) {
      await place(from, program);
    }
    await must('reg', [
      'add',
      runKey,
      '/v',
      runValue,
      '/t',
      'REG_SZ',
      '/d',
      'conhost.exe ${command.join(' ')}',
      '/f',
    ]);
    await start('conhost.exe', [
      '--headless',
      program,
      'run',
      '--log',
      logFile,
    ]);
    return 'Running, and it will start when you sign in. What it is doing '
        'is in $logFile';
  }

  @override
  Future<String> uninstall() async {
    await run('reg', ['delete', runKey, '/v', runValue, '/f']);
    await _stop();
    return 'Removed: it no longer starts when you sign in. The program, at '
        '$program, and the pairing can be deleted by hand.';
  }
}
