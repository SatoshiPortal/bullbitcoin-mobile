import 'dart:io';

import 'package:path/path.dart' as p;

File write(Directory directory, String relative, String text) {
  final file = File(p.join(directory.path, relative));
  file.parent.createSync(recursive: true);
  return file..writeAsStringSync(text);
}

String run(String executable, List<String> arguments, {Directory? cwd}) {
  final result = Process.runSync(
    executable,
    arguments,
    workingDirectory: cwd?.path,
  );
  if (result.exitCode != 0) {
    throw StateError(
      '$executable $arguments: ${result.stdout}${result.stderr}',
    );
  }
  return (result.stdout as String).trim();
}

final class TestRepo {
  final Directory directory;

  TestRepo(this.directory) {
    directory.createSync();
    git(['init', '--quiet']);
    git(['config', 'user.name', 'Docs site fixture']);
    git(['config', 'user.email', 'fixture@example.invalid']);
    git(['config', 'core.hooksPath', '.git/unused-hooks']);
    git(['config', 'commit.gpgsign', 'false']);
  }

  File file(String path, String text) => write(directory, path, text);

  String git(List<String> args) => run('git', args, cwd: directory);

  String commit() {
    git(['add', '.']);
    git(['commit', '-qm', 'Fixture']);
    return git(['rev-parse', 'HEAD']);
  }
}
