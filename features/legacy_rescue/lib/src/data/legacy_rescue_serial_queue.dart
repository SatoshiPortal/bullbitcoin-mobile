import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';

/// Serializes the asynchronous operations of one legacy rescue adapter.
///
/// Every call touches the same native engine and the same in-flight session, so
/// they run one at a time in call order. A body that throws — a bridge the
/// adapter does not own — becomes the rescue's bounded catch-all instead of
/// leaking a foreign type or crashing the terminal screen.
final class LegacyRescueSerialQueue {
  Future<void> _tail = Future<void>.value();

  Future<Result<T, LegacyRescueFailure>> run<T>(
    Future<Result<T, LegacyRescueFailure>> Function() body,
  ) {
    final completer = Completer<Result<T, LegacyRescueFailure>>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await body());
      } on Exception {
        completer.complete(
          Err<T, LegacyRescueFailure>(const LegacyRescueUnexpectedFailure()),
        );
      }
    });
    return completer.future;
  }
}
