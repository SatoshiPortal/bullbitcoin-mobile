import 'package:electrum/electrum.dart';
import 'package:mempool/mempool.dart';
import 'package:primitives/primitives.dart';
import 'package:wizard/src/domain/wizard_failure.dart';

typedef WizardServerProbe =
    Future<Result<void, WizardServerProbeFailure>> Function({
      required String address,
      required bool enableSsl,
      required BitcoinNetwork network,
    });

abstract final class ProbeWizardServerUsecase {
  static Future<Result<void, WizardServerProbeFailure>> electrum({
    required String address,
    required bool enableSsl,
    required BitcoinNetwork network,
  }) async {
    final result = await ElectrumServerProbe.check(
      address: address,
      enableSsl: enableSsl,
      network: network,
    );
    return result.mapErr(
      (failure) => WizardServerProbeFailure(switch (failure) {
        ElectrumProbeFailure(kind: ElectrumProbeFailureKind.tls) => .tls,
        ElectrumProbeFailure(kind: ElectrumProbeFailureKind.timeout) =>
          .timeout,
        ElectrumProbeFailure(kind: ElectrumProbeFailureKind.wrongNetwork) ||
        ElectrumUnsupportedNetworkFailure() => .wrongNetwork,
        ElectrumProbeFailure(kind: ElectrumProbeFailureKind.notElectrum) ||
        ElectrumInvalidEndpointFailure() => .invalidProtocol,
        _ => .unreachable,
      }),
    );
  }

  static Future<Result<void, WizardServerProbeFailure>> mempool({
    required String address,
    required bool enableSsl,
    required BitcoinNetwork network,
  }) async {
    final result = await MempoolServerProbe.check(
      address: address,
      enableSsl: enableSsl,
      network: network,
    );
    return result.mapErr(
      (failure) => WizardServerProbeFailure(switch (failure) {
        MempoolValidationConnectionErrorFailure(tls: true) => .tls,
        MempoolValidationTimeoutFailure() => .timeout,
        MempoolValidationNetworkMismatchFailure() ||
        MempoolUnsupportedNetworkFailure() => .wrongNetwork,
        MempoolValidationNotMempoolServerFailure() ||
        MempoolValidationInvalidResponseFailure() ||
        MempoolInvalidUrlFailure() => .invalidProtocol,
        _ => .unreachable,
      }),
    );
  }
}
