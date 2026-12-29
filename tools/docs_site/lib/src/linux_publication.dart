import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

final _libc = DynamicLibrary.open('libc.so.6');
final _errno = _libc
    .lookupFunction<Pointer<Int> Function(), Pointer<Int> Function()>(
      '__errno_location',
    );
final _open = _libc
    .lookupFunction<
      Int Function(Pointer<Utf8>, Int, VarArgs<(UnsignedInt,)>),
      int Function(Pointer<Utf8>, int, int)
    >('open');
final _flock = _libc
    .lookupFunction<Int Function(Int, Int), int Function(int, int)>('flock');
final _close = _libc.lookupFunction<Int Function(Int), int Function(int)>(
  'close',
);
final _renameat2 = _libc
    .lookupFunction<
      Int Function(Int, Pointer<Utf8>, Int, Pointer<Utf8>, UnsignedInt),
      int Function(int, Pointer<Utf8>, int, Pointer<Utf8>, int)
    >('renameat2');

/// Holds a kernel lock on a stable inode until [action] and cleanup finish.
/// Do not unlink the lock file on release: another process could have it open.
Future<T> withPublicationLock<T>(
  String path,
  Future<T> Function() action,
) async {
  // Linux x86-64 open(2) flags. No truncation or symlink following, and close
  // the descriptor when a child execs.
  const writeOnly = 0x1;
  const create = 0x40;
  const nonBlock = 0x800;
  const noFollow = 0x20000;
  const closeOnExec = 0x80000;
  const ownerReadWrite = 0x180; // 0600
  final fd = using((arena) {
    final nativePath = path.toNativeUtf8(allocator: arena);
    final errno = _errno();
    final descriptor = _open(
      nativePath,
      writeOnly | create | nonBlock | noFollow | closeOnExec,
      ownerReadWrite,
    );
    if (descriptor < 0) {
      throw FileSystemException(
        'Could not open the site publication lock',
        path,
        OSError('open', errno.value),
      );
    }
    return descriptor;
  });
  try {
    const exclusive = 2;
    const noWait = 4;
    const unlock = 8;
    const wouldBlock = 11;
    final errno = _errno();
    if (_flock(fd, exclusive | noWait) != 0) {
      final code = errno.value;
      throw FileSystemException(
        code == wouldBlock
            ? 'Another process is already building this site'
            : 'Could not lock site publication',
        path,
        OSError('flock', code),
      );
    }
    try {
      return await action();
    } finally {
      // A forked child can still hold the descriptor until it execs.
      _flock(fd, unlock);
    }
  } finally {
    _close(fd);
  }
}

/// Only the publication transaction calls this, after validating both paths.
void renameSiteAtomically(
  String from,
  String to, {
  required bool replaceExisting,
}) {
  const atFdcwd = -100;
  const renameNoReplace = 1;
  const renameExchange = 2;
  using((arena) {
    final source = from.toNativeUtf8(allocator: arena);
    final destination = to.toNativeUtf8(allocator: arena);
    final errno = _errno();
    if (_renameat2(
          atFdcwd,
          source,
          atFdcwd,
          destination,
          replaceExisting ? renameExchange : renameNoReplace,
        ) !=
        0) {
      throw FileSystemException(
        'Atomic site publication failed',
        to,
        OSError('renameat2', errno.value),
      );
    }
  });
}
