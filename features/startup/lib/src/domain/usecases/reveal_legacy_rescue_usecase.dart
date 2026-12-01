import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';

/// Submits the historical PIN and reads the recovery phrases it protects.
final class RevealLegacyRescueUsecase {
  final LegacyRescuePort _port;

  const RevealLegacyRescueUsecase(this._port);

  /// [pin] is ephemeral: it reaches the port for this call only and is never
  /// stored, emitted or logged.
  @useResult
  Future<Result<List<LegacyRescuePhrase>, LegacyRescueFailure>> execute(
    String pin,
  ) async {
    try {
      return await _port.reveal(pin);
    } on Exception {
      return const Err(LegacyRescueUnexpectedFailure());
    }
  }
}
