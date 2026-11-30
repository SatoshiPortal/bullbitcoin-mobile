import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';

/// Reads one wallet's sealed secret after authorization.
final class ReadLegacyRescueSecretUsecase {
  final LegacyRescuePort _port;

  const ReadLegacyRescueSecretUsecase(this._port);

  @useResult
  Future<Result<LegacyRescueSecret, LegacyRescueFailure>> execute(
    LegacyRescueWalletRef wallet,
  ) async {
    try {
      return await _port.readSecret(wallet);
    } on Exception {
      return const Err(LegacyRescueSecretUnreadableFailure());
    }
  }
}
