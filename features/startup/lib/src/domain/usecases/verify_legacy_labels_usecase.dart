import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';

/// Proves the user reselected the exact saved labels document.
final class VerifyLegacyLabelsUsecase {
  final LegacyLabelsVerifyPort _port;

  const VerifyLegacyLabelsUsecase(this._port);

  @useResult
  Future<Result<void, LegacyRescueFailure>> execute() async {
    try {
      return await _port.verify();
    } on Exception {
      return const Err(LegacyRescueLabelsFileUnreadableFailure());
    }
  }
}
