/// Test seams for `package:onion`.
///
/// `OnionCore.initMock` takes an `OnionCoreApi`: the generated bridge surface a
/// test implements to answer native calls without FFI. `onion.dart` does not
/// export it, because production code must never name or implement the bridge
/// API, so this library is the one place it is published.
///
/// ```dart
/// import 'package:onion/onion.dart';
/// import 'package:onion/testing.dart';
///
/// OnionCore.initMock(api: _FakeBridge());
/// addTearDown(OnionCore.dispose);
/// ```
library;

export 'src/rust/frb_generated.dart' show OnionCoreApi;
