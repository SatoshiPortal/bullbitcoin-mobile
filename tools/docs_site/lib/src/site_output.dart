import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'linux_publication.dart';

const siteMarker = '.bull_docs_site';

/// Builds privately on the same filesystem, then publishes in one syscall.
/// The destination stays a real directory (also when it already exists).
Future<T> publishSite<T>({
  required String out,
  required String repo,
  required Future<T> Function(Directory work, Directory site) build,
}) async {
  if (!Platform.isLinux) {
    throw UnsupportedError('Site publication requires Linux');
  }
  final path = p.normalize(p.absolute(out));
  for (final protected in [repo, Platform.environment['HOME']]) {
    if (protected == null || protected.isEmpty) continue;
    final absolute = p.canonicalize(protected);
    if (path == absolute || p.isWithin(path, absolute)) {
      throw StateError('Refusing unsafe output: $path');
    }
  }
  if (path == '/') throw StateError('Refusing unsafe output: $path');
  _checkDestination(path);
  final parent = Directory(p.dirname(path))..createSync(recursive: true);
  final lockId = sha256.convert(utf8.encode(p.basename(path)));
  return withPublicationLock(
    p.join(parent.path, '.bull_docs_site-$lockId.lock'),
    () async {
      _checkDestination(path);
      final work = parent.createTempSync('.bull_docs_site-');
      try {
        _mark(work);
        final site = Directory(p.join(work.path, 'site'))..createSync();
        _mark(site);
        final result = await build(work, site);
        final existing = _checkDestination(path);
        if (!_hasMarker(site.path)) {
          throw StateError('Staged site lost its ownership marker');
        }
        // NOREPLACE protects against a non-cooperating writer creating the
        // destination. EXCHANGE leaves the old site in staging for cleanup.
        renameSiteAtomically(site.path, path, replaceExisting: existing);
        return result;
      } finally {
        _clean(work);
      }
    },
  );
}

bool _checkDestination(String path) {
  for (var cursor = path; cursor != '/'; cursor = p.dirname(cursor)) {
    final type = FileSystemEntity.typeSync(cursor, followLinks: false);
    if (type != FileSystemEntityType.notFound &&
        type != FileSystemEntityType.directory) {
      throw StateError('Output component is not a real directory: $cursor');
    }
  }
  if (!Directory(path).existsSync()) return false;
  if (!_hasMarker(path)) {
    throw StateError('Refusing to replace $path without a regular $siteMarker');
  }
  return true;
}

void _mark(Directory directory) =>
    File(p.join(directory.path, siteMarker))
        .writeAsStringSync('bull_docs_site\n');

bool _hasMarker(String directory) =>
    FileSystemEntity.typeSync(directory, followLinks: false) ==
        FileSystemEntityType.directory &&
    FileSystemEntity.typeSync(
          p.join(directory, siteMarker),
          followLinks: false,
        ) ==
        FileSystemEntityType.file;

void _clean(Directory work) {
  try {
    final site = p.join(work.path, 'site');
    if (!_hasMarker(work.path) ||
        (FileSystemEntity.typeSync(site, followLinks: false) !=
                FileSystemEntityType.notFound &&
            !_hasMarker(site))) {
      throw StateError('Unmarked site or staging directory');
    }
    // Dart's recursive deletion unlinks symlinks instead of traversing them.
    work.deleteSync(recursive: true);
  } on Exception catch (error) {
    stderr.writeln('Could not clean private staging ${work.path}: $error');
  } on StateError catch (error) {
    stderr.writeln('Could not clean private staging ${work.path}: $error');
  }
}
