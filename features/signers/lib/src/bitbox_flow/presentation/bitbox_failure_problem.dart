import 'package:signers_pages/signers_pages.dart' show BitBoxProblem;
import 'package:signers/src/bitbox/domain/errors/bitbox_failure.dart';

/// The user-facing problem each [BitBoxFailure] stands for. The page words it,
/// and the `sealed` switch makes a missing case a compile error.
extension BitBoxFailureProblem on BitBoxFailure {
  BitBoxProblem get problem => switch (this) {
    PermissionDeniedBitBoxFailure() => BitBoxProblem.permissionDenied,
    BluetoothUnavailableBitBoxFailure() => BitBoxProblem.bluetoothUnavailable,
    NoDevicesFoundBitBoxFailure() => BitBoxProblem.noDevicesFound,
    MultipleDevicesFoundBitBoxFailure() => BitBoxProblem.multipleDevicesFound,
    DeviceNotFoundBitBoxFailure() => BitBoxProblem.deviceNotFound,
    ConnectionTypeNotInitializedBitBoxFailure() =>
      BitBoxProblem.connectionTypeNotInitialized,
    DeviceNotPairedBitBoxFailure() => BitBoxProblem.deviceNotPaired,
    HandshakeFailedBitBoxFailure() => BitBoxProblem.handshakeFailed,
    OperationTimeoutBitBoxFailure() => BitBoxProblem.operationTimeout,
    ConnectionFailedBitBoxFailure() => BitBoxProblem.connectionFailed,
    InvalidResponseBitBoxFailure() => BitBoxProblem.invalidResponse,
    OperationCancelledBitBoxFailure() => BitBoxProblem.operationCancelled,
    InvalidParametersBitBoxFailure() => BitBoxProblem.invalidParameters,
    BitBoxUnexpectedFailure() => BitBoxProblem.unexpected,
  };
}
