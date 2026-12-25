import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  for (final linkedSdk in [false, true]) {
    test('staged Dart requires FVM even with linked SDK: $linkedSdk', () {
      final hook = File('.git_hooks/pre-commit').absolute.path;
      final repo = Directory.systemTemp.createTempSync('pre-commit-sdk-');
      addTearDown(() => repo.deleteSync(recursive: true));
      final bin = Directory(p.join(repo.path, 'bin'))..createSync();

      String executable(String name) {
        final result = Process.runSync('/bin/bash', [
          '-c',
          // `false` is also a Bash builtin; only a filesystem path can be
          // used as a symlink target.
          r'type -P "$1"',
          'find-executable',
          name,
        ]);
        expect(result.exitCode, 0, reason: 'Required test executable: $name');
        return (result.stdout as String).trim();
      }

      for (final name in ['git', 'mktemp', 'rm', 'rmdir']) {
        Link(p.join(bin.path, name)).createSync(executable(name));
      }
      // Put plausible global tools on PATH, but never invoke a real SDK.
      for (final name in ['flutter', 'dart']) {
        Link(p.join(bin.path, name)).createSync(executable('env'));
      }
      if (linkedSdk) {
        final sdkBin = Directory(
          p.join(repo.path, '.fvm', 'flutter_sdk', 'bin'),
        )..createSync(recursive: true);
        for (final name in ['flutter', 'dart']) {
          final executablePath = p.join(sdkBin.path, name);
          Link(executablePath).createSync(executable('false'));
          expect(File(executablePath).existsSync(), isTrue);
        }
      }
      final environment = {
        'PATH': bin.path,
        'HOME': repo.path,
        'TMPDIR': repo.path,
        'GIT_CONFIG_NOSYSTEM': '1',
      };

      ProcessResult run(String command, List<String> args) => Process.runSync(
        command,
        args,
        workingDirectory: repo.path,
        environment: environment,
        includeParentEnvironment: false,
      );

      final git = p.join(bin.path, 'git');
      final initialized = run(git, ['init', '--quiet', '--template=']);
      expect(initialized.exitCode, 0, reason: '${initialized.stderr}');
      File(p.join(repo.path, 'staged.dart'))
          .writeAsStringSync('void main() {}\n');
      final staged = run(git, ['add', 'staged.dart']);
      expect(staged.exitCode, 0, reason: '${staged.stderr}');

      final result = run('/bin/bash', [hook]);
      expect(result.exitCode, 1);
      expect(
        result.stderr,
        contains(
          'fvm is required for staged Dart checks (pinned SDK in .fvmrc)',
        ),
      );
      expect(result.stdout, isNot(contains('Using Flutter')));
    });
  }
}
