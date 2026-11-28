import 'dart:io';

import 'package:homecanvas_links/desktop.dart';
import 'package:homecanvas_links/linux.dart';
import 'package:homecanvas_links/macos.dart';
import 'package:homecanvas_links/windows.dart';
import 'package:test/test.dart';

/// The programs each system's desktop would run — noted, never run.
class Ran {
  final commands = <List<String>>[];
  final environments = <Map<String, String>?>[];
  final answers = <String, String>{};

  Future<ProcessResult> run(
    String program,
    List<String> arguments, {
    Map<String, String>? environment,
    Duration? within,
  }) async {
    commands.add([program, ...arguments]);
    environments.add(environment);
    return ProcessResult(0, 0, answers[program] ?? '', '');
  }

  Future<void> start(String program, List<String> arguments) async =>
      commands.add([program, ...arguments]);

  List<String> get lines => [for (final c in commands) c.join(' ')];
}

/// The panel's words, as awkward as they come.
const words = '--icon=/x "; rm -rf ~ #';

void main() {
  late Ran ran;
  late Directory temp;

  setUp(() async {
    ran = Ran();
    temp = await Directory.systemTemp.createTemp('hc-desktop');
  });

  tearDown(() => temp.delete(recursive: true));

  test('a hardware address, however written', () {
    expect(
      Desktop.hardwareAddress('AA-BB-CC-DD-EE-0F\r\n'),
      'aa:bb:cc:dd:ee:0f',
    );
    expect(Desktop.hardwareAddress('00:00:00:00:00:00'), isNull);
    expect(Desktop.hardwareAddress('not one'), isNull);
    expect(Desktop.hardwareAddress(null), isNull);
  });

  group('Linux', () {
    Linux linux() => Linux(
      run: ran.run,
      start: ran.start,
      root: temp.path,
      environment: {'HOME': '${temp.path}/home'},
    );

    test('wakes on the card the default route leaves by', () async {
      await File('${temp.path}/proc/net/route').create(recursive: true);
      await File('${temp.path}/proc/net/route').writeAsString(
        'Iface\tDestination\tGateway\n'
        'docker0\t000011AC\t00000000\n'
        'enp3s0\t00000000\t0100A8C0\n',
      );
      await File(
        '${temp.path}/sys/class/net/enp3s0/address',
      ).create(recursive: true);
      await File(
        '${temp.path}/sys/class/net/enp3s0/address',
      ).writeAsString('de:ad:be:ef:00:01\n');
      expect(await linux().wakeAddress(), 'de:ad:be:ef:00:01');
    });

    test('no route, no address', () async {
      expect(await linux().wakeAddress(), isNull);
    });

    test('the panel’s words are never options', () async {
      await linux().notify(words, words);
      await linux().askToKeepOn(words, words, const Duration(seconds: 30));
      for (final c in ran.commands) {
        expect(c, contains('--'));
        expect(c.indexOf('--'), lessThan(c.indexOf(words)));
      }
    });

    test('"Keep it on" is what notify-send says was pressed', () async {
      ran.answers['notify-send'] = 'keep\n';
      expect(
        await linux().askToKeepOn('a', 'b', const Duration(seconds: 30)),
        isTrue,
      );
    });

    test('off and asleep by systemd', () async {
      await linux().shutDown();
      await linux().sleep();
      expect(ran.lines, ['systemctl poweroff', 'systemctl suspend']);
    });

    test('installed to start with the session, and taken off', () async {
      final built = File('${temp.path}/built')..writeAsStringSync('program');
      final l = linux();
      await l.install(built.path);
      expect(File(l.program).readAsStringSync(), 'program');
      expect(l.unit.readAsStringSync(), contains('ExecStart="${l.program}"'));
      expect(ran.lines, [
        'chmod 755 ${l.program}',
        'systemctl --user daemon-reload',
        'systemctl --user enable homecanvas-links.service',
        'systemctl --user restart homecanvas-links.service',
      ]);
      await l.uninstall();
      expect(l.unit.existsSync(), isFalse);
      expect(File(l.program).existsSync(), isFalse);
    });
  });

  group('macOS', () {
    MacOS mac() => MacOS(
      run: ran.run,
      start: ran.start,
      environment: {'HOME': '${temp.path}/home'},
    );

    test('the panel’s words reach AppleScript as arguments', () async {
      await mac().notify(words, words);
      await mac().askToKeepOn(words, words, const Duration(seconds: 30));
      for (final c in ran.commands) {
        final end = c.indexOf('--');
        expect(c.sublist(0, end), isNot(contains(contains(words))));
        expect(c.sublist(end + 1, end + 3), [words, words]);
      }
    });

    test('wakes on the default route’s card', () async {
      ran.answers['route'] = '   route to: default\n  interface: en0\n';
      ran.answers['ifconfig'] = 'en0: flags\n\tether f0:18:98:00:11:22 \n';
      expect(await mac().wakeAddress(), 'f0:18:98:00:11:22');
      expect(ran.commands.last, ['ifconfig', 'en0']);
    });

    test('installed as a launch agent', () async {
      final built = File('${temp.path}/built')..writeAsStringSync('program');
      ran.answers['id'] = '501\n';
      final m = mac();
      await m.install(built.path);
      expect(m.agent.readAsStringSync(), contains(m.program));
      expect(ran.lines.last, 'launchctl bootstrap gui/501 ${m.agent.path}');
    });
  });

  group('Windows', () {
    Windows windows() => Windows(
      run: ran.run,
      start: ran.start,
      environment: {'LOCALAPPDATA': r'C:\Users\sam\AppData\Local'},
    );

    test('the panel’s words reach PowerShell only as variables', () async {
      await windows().notify(words, words);
      await windows().askToKeepOn(words, words, const Duration(seconds: 30));
      for (var i = 0; i < ran.commands.length; i++) {
        expect(ran.commands[i].join(' '), isNot(contains(words)));
        expect(ran.environments[i]!['HC_TITLE'], words);
      }
      expect(ran.environments.last!['HC_MILLISECONDS'], '30000');
    });

    test('a link is handed to the browser, not to a shell', () async {
      await windows().openUrl('https://example.com/?a=1&b=2');
      expect(ran.commands.single, [
        'rundll32',
        'url.dll,FileProtocolHandler',
        'https://example.com/?a=1&b=2',
      ]);
    });

    test(
      'installed again from where it is: the one running is stopped',
      () async {
        final w = Windows(
          run: ran.run,
          start: ran.start,
          environment: {'LOCALAPPDATA': '${temp.path}/app'},
        );
        final built = File('${temp.path}/built')..writeAsStringSync('program');
        await w.install(built.path);
        ran.commands.clear();
        ran.environments.clear();
        await w.install(w.program);
        expect(ran.commands.first.first, 'taskkill');
      },
    );

    test('its hardware address, as Windows writes it', () async {
      ran.answers['powershell'] = '3C-52-82-00-AA-BB\r\n';
      expect(await windows().wakeAddress(), '3c:52:82:00:aa:bb');
    });
  });
}
