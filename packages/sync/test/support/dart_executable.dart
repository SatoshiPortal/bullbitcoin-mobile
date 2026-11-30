import 'dart:io';

/// The Dart VM of the SDK running the tests, so a signal reaches the VM itself.
String get dartExecutable {
  final executable = File(Platform.resolvedExecutable);
  if (executable.uri.pathSegments.last.split('.').first != 'flutter_tester') {
    return executable.path;
  }
  final cache = executable.parent.parent.parent.parent;
  return '${cache.path}/dart-sdk/bin/${Platform.isWindows ? 'dart.exe' : 'dart'}';
}
