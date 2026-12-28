import 'dart:ffi' as ffi;

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;

ExternalLibrary nativeAssetsLibrary() => _NativeAssetLibrary();

class _NativeAssetLibrary implements ExternalLibrary {
  @override
  final ffi.DynamicLibrary ffiDynamicLibrary = ffi.DynamicLibrary.codeAsset(
    'package:ark/src/rust/frb_generated.io.dart',
  );

  @override
  final String debugInfo = 'Native Assets: scuttle';
}

_IsolateCount? _isolateCount;

/// Registers the calling isolate with this native library.
///
/// The library counts the isolates that use it and stops delivering results once the last one exits. flutter_rust_bridge 2.13 registers an isolate only with the first of its libraries that starts there, so an isolate that started another one first is missing from this count, and the exit of a background isolate then ends delivery to it for good. Remove once flutter_rust_bridge registers each library separately.
void countIsolate() => _isolateCount ??= _IsolateCount(
  nativeAssetsLibrary().ffiDynamicLibrary.lookupFunction<
    ffi.Pointer<ffi.NativeFinalizerFunction> Function(),
    ffi.Pointer<ffi.NativeFinalizerFunction> Function()
  >('frb_create_shutdown_callback')(),
);

final class _IsolateCount implements ffi.Finalizable {
  final ffi.NativeFinalizer _finalizer;

  _IsolateCount(ffi.Pointer<ffi.NativeFinalizerFunction> release)
    : _finalizer = ffi.NativeFinalizer(release) {
    _finalizer.attach(this, ffi.nullptr);
  }
}
