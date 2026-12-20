import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../app_version.dart';
import 'addons.dart';
import 'code_widgets.dart';

/// Which version of HomeCanvas the panel runs, and the others it could:
/// the newest of main — the stable one, what the installer fetches — and
/// the testing branches, which are still being worked on.
///
/// Switching is the builder's ([CodeWidgets.updateApp]): it fetches the
/// branch, builds it and starts it, and puts everything back if any of that
/// fails. What the panel ran before is kept in rollback.json, so a switch
/// that worked can be undone ([rollback]).
///
/// Only a copy that git fetched can switch — the installer's — and only
/// with no changes or commits of its own, which a switch would lose. A copy
/// put there from another computer is told which version is out, and that
/// it is updated the way it came.
class AppUpdates {
  AppUpdates({
    required this.code,
    this.appVersion = kAppVersion,
    Future<({int code, String out})> Function(List<String> args)? git,
    Future<List<int>> Function(String url, int most)? fetch,
  }) : _git = git ?? _gitIn(code.root),
       _fetch = fetch ?? Addons.download;

  /// The branch that is stable: everything else is a testing version.
  static const stable = 'main';

  /// Where HomeCanvas comes from, when the copy does not say.
  static const defaultRepo = 'vwillcox/HomeCanvas';

  final CodeWidgets code;
  final String appVersion;
  final Future<({int code, String out})> Function(List<String> args) _git;
  final Future<List<int>> Function(String url, int most) _fetch;

  static const _raw = 'https://raw.githubusercontent.com';
  static final _sha = RegExp(r'^[0-9a-f]{40}$');
  static final _repo = RegExp(
    r'github\.com[:/]([A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9_][A-Za-z0-9_.-]*?)(\.git)?/?$',
  );
  static final _version = RegExp(
    r'^version:\s*([0-9][0-9A-Za-z.+-]*)',
    multiLine: true,
  );

  /// What a build writes over, which is not a change of the panel's own.
  static const _rewritten = [
    'lib/dashboard/widgets/custom/custom_registry.dart',
    'linux/flutter/',
    'pubspec.lock',
  ];

  /// Branches that are nobody's version: Weblate's, which carries only
  /// translations on their way in.
  static bool _offered(String name) =>
      name != stable && !name.startsWith('weblate-') && isBranch(name);

  /// A name git would take for a branch, and nothing else: no option, no
  /// way up or out of refs/heads.
  static bool isBranch(String name) =>
      name.length <= 100 &&
      RegExp(
        r'^[A-Za-z0-9][A-Za-z0-9._-]*(/[A-Za-z0-9][A-Za-z0-9._-]*)*$',
      ).hasMatch(name) &&
      !name.contains('..') &&
      !name.endsWith('.lock') &&
      !name.endsWith('.');

  static Future<({int code, String out})> Function(List<String>) _gitIn(
    String? root,
  ) => (args) async {
    if (root == null) return (code: -1, out: '');
    Process process;
    try {
      process = await Process.start(
        'git',
        ['-C', root, ...args],
        // Never a prompt for a password nobody is there to type.
        environment: const {'GIT_TERMINAL_PROMPT': '0'},
      );
    } catch (_) {
      return (code: -1, out: '');
    }
    final out = process.stdout.transform(utf8.decoder).join();
    unawaited(process.stderr.drain<void>());
    final exit = await process.exitCode.timeout(
      const Duration(seconds: 25),
      onTimeout: () {
        process.kill();
        return -1;
      },
    );
    return (code: exit, out: (await out).trim());
  };

  // What the remote has, read at most every five minutes unless asked.
  Map<String, String>? _heads;
  final _versions = <String, String?>{};
  DateTime? _read;
  String? _error;

  /// Everything the page shows about HomeCanvas itself.
  Future<Map<String, dynamic>> status({bool fresh = false}) async {
    final local = await _local();
    await _remote(local, fresh: fresh);
    final branch = local.branch;
    final heads = _heads ?? const <String, String>{};
    final upstream = branch == null ? null : heads[branch];
    final latest = _versions[stable];
    final current = branch == null || branch == stable
        ? latest
        : _versions[branch];
    final bool update;
    if (!local.git || branch == null) {
      // A copy without git is told about a newer stable version all the
      // same, to update the way it came.
      update = !local.git && latest != null && Addons.older(appVersion, latest);
    } else if (branch == stable) {
      update =
          upstream != null &&
          upstream != local.commit &&
          latest != null &&
          Addons.older(appVersion, latest);
    } else {
      update = upstream != null && upstream != local.commit;
    }
    // A testing version the stable one has caught up with: 2.1.2 out on a
    // panel that runs the test build 2.1.2-b. Offered as an update to main,
    // as a stable panel is offered it.
    final stableNewer =
        local.git &&
        branch != stable &&
        latest != null &&
        Addons.older(appVersion, latest);
    return {
      'version': appVersion,
      'git': local.git,
      'branch': branch,
      'commit': local.commit,
      'stable': stable,
      'testing': local.git && branch != stable,
      // A testing branch that has gone: merged, most likely, or dropped.
      'gone': local.git && branch != null && _heads != null && upstream == null,
      'canSwitch': local.why == null,
      'why': local.why,
      'latest': latest,
      'newest': current,
      'update': update,
      'stableNewer': stableNewer,
      'branches': [
        for (final e in heads.entries)
          if (_offered(e.key)) {'name': e.key, 'commit': e.value},
      ]..sort((a, b) => a['name']!.compareTo(b['name']!)),
      'rollback': rollbackPoint(),
      'error': _error,
    };
  }

  /// Switches to the newest of [branch]: main, or a testing branch the
  /// remote has. Null when the builder has started; otherwise why not.
  Future<String?> switchTo(String branch) async {
    if (!isBranch(branch)) return 'That is no name for a branch.';
    final local = await _local();
    if (local.why != null) return _words(local.why!);
    if (branch != stable) {
      await _remote(local, fresh: true);
      if (!(_heads ?? const {}).containsKey(branch) || !_offered(branch)) {
        return _error ?? 'There is no testing version called $branch.';
      }
    }
    return code.updateApp(branch);
  }

  /// Back to what the panel ran before its last switch.
  Future<String?> rollback() async {
    if (rollbackPoint() == null) {
      return 'There is no version from before the last update to go back to.';
    }
    final local = await _local();
    if (local.why == 'copy' || local.why == 'changes') {
      return _words(local.why!);
    }
    return code.rollbackApp();
  }

  /// What the panel ran before its last switch, as the builder noted it.
  Map<String, dynamic>? rollbackPoint() {
    try {
      final j = jsonDecode(
        File(p.join(code.state, 'rollback.json')).readAsStringSync(),
      );
      if (j is Map<String, dynamic> && _sha.hasMatch('${j['commit']}')) {
        return {
          'branch': j['branch'] is String ? j['branch'] : null,
          'commit': j['commit'],
          'version': j['version'] is String ? j['version'] : null,
          'at': j['at'] is String ? j['at'] : null,
        };
      }
    } catch (_) {}
    return null;
  }

  static String _words(String why) => switch (why) {
    'copy' =>
      'This copy of HomeCanvas was put on the panel from another computer, '
          'not downloaded with git, so it cannot fetch another version itself.',
    'commits' =>
      'This copy of HomeCanvas has commits of its own, so it is not '
          'switched from here.',
    _ =>
      'This copy of HomeCanvas has changes of its own, so it is not '
          'switched from here.',
  };

  /// The copy on the panel: whether git fetched it, where it is, and why
  /// it cannot switch, if it cannot.
  Future<
    ({bool git, String? branch, String? commit, String? repo, String? why})
  >
  _local() async {
    final head = await _git(['rev-parse', 'HEAD']);
    if (code.root == null || head.code != 0 || !_sha.hasMatch(head.out)) {
      return (git: false, branch: null, commit: null, repo: null, why: 'copy');
    }
    final branch = await _git(['symbolic-ref', '--short', '-q', 'HEAD']);
    final origin = await _git(['remote', 'get-url', 'origin']);
    // Names alone, staged or not. Not `status --porcelain`: its lines begin
    // with the status, often a space, and [_git] trims what git prints, so
    // the first file lost its first letter and no longer matched
    // [_rewritten]. A panel whose build had rewritten the widget list was
    // told it had changes of its own, and could not update.
    final changed = await _git(['diff', '--name-only', 'HEAD']);
    final own = await _git([
      'rev-list',
      '-n',
      '1',
      'HEAD',
      '--not',
      '--remotes',
    ]);
    final changes = LineSplitter.split(
      changed.out,
    ).where((f) => f.isNotEmpty && !_rewritten.any(f.startsWith));
    return (
      git: true,
      branch: branch.code == 0 && branch.out.isNotEmpty ? branch.out : null,
      commit: head.out,
      repo: _repo.firstMatch(origin.out)?.group(1),
      why: changes.isNotEmpty
          ? 'changes'
          : own.out.isNotEmpty
          ? 'commits'
          : null,
    );
  }

  /// The remote's branches and the versions that matter: stable's, and
  /// that of the branch the panel is on.
  Future<void> _remote(
    ({bool git, String? branch, String? commit, String? repo, String? why})
    local, {
    bool fresh = false,
  }) async {
    final read = _read;
    if (!fresh &&
        read != null &&
        DateTime.now().difference(read) < const Duration(minutes: 5)) {
      return;
    }
    _error = null;
    if (local.git) {
      final listed = await _git(['ls-remote', '--heads', 'origin']);
      if (listed.code == 0) {
        _heads = {
          for (final line in LineSplitter.split(listed.out))
            if (line.split('\t') case [
              final sha,
              final ref,
            ] when _sha.hasMatch(sha) && ref.startsWith('refs/heads/'))
              ref.substring('refs/heads/'.length): sha,
        };
      } else {
        _error = 'Where HomeCanvas comes from could not be reached.';
      }
    }
    final repo = local.repo ?? defaultRepo;
    for (final branch in {stable, ?local.branch}) {
      _versions[branch] = await _versionOf(repo, branch);
    }
    _read = DateTime.now();
  }

  Future<String?> _versionOf(String repo, String branch) async {
    try {
      final bytes = await _fetch(
        '$_raw/$repo/${Uri.encodeFull(branch)}/pubspec.yaml',
        64 * 1024,
      );
      return _version
          .firstMatch(utf8.decode(bytes))
          ?.group(1)
          ?.split('+')
          .first;
    } catch (_) {
      return null;
    }
  }
}
