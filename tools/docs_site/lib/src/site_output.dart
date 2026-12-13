import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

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
    // NOREPLACE keeps a concurrent first publication (or unrelated directory)
    // from being silently clobbered. EXCHANGE leaves the old site in staging.
    const renameNoReplace = 1;
    const renameExchange = 2;
    _rename(site.path, path, existing ? renameExchange : renameNoReplace);
    return result;
  } finally {
    _clean(work);
  }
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

void _rename(String from, String to, int flags) {
  final libc = DynamicLibrary.open('libc.so.6');
  final rename = libc
      .lookupFunction<
        Int Function(Int, Pointer<Utf8>, Int, Pointer<Utf8>, UnsignedInt),
        int Function(int, Pointer<Utf8>, int, Pointer<Utf8>, int)
      >('renameat2');
  final errno = libc
      .lookupFunction<Pointer<Int> Function(), Pointer<Int> Function()>(
        '__errno_location',
      );
  using((arena) {
    final source = from.toNativeUtf8(allocator: arena);
    final destination = to.toNativeUtf8(allocator: arena);
    final error = errno();
    const atFdcwd = -100;
    if (rename(atFdcwd, source, atFdcwd, destination, flags) != 0) {
      throw FileSystemException(
        'Atomic site publication failed',
        to,
        OSError('renameat2', error.value),
      );
    }
  });
}
