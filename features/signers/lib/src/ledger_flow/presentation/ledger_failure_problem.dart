import 'package:signers_pages/signers_pages.dart' show LedgerProblem;
import 'package:signers/src/ledger/domain/ledger_failure.dart';

/// The user-facing problem each [LedgerFailure] stands for. The page words it,
/// and the `sealed` switch makes a missing case a compile error. The typed
/// failure carries no raw text, so nothing from the device or SDK reaches the
/// user.
extension LedgerFailureProblem on LedgerFailure {
  LedgerProblem get problem => switch (this) {
    LedgerPermissionDeniedFailure() => LedgerProblem.permissionDenied,
    LedgerBluetoothUnavailableFailure() => LedgerProblem.bluetoothUnavailable,
    LedgerNoDevicesFoundFailure() => LedgerProblem.noDevicesFound,
    LedgerMultipleDevicesFoundFailure() => LedgerProblem.multipleDevicesFound,
    LedgerDeviceNotFoundFailure() => LedgerProblem.deviceNotFound,
    LedgerNoConnectionFailure() => LedgerProblem.noConnection,
    LedgerDeviceBusyFailure() => LedgerProblem.deviceBusy,
    LedgerDeviceMismatchFailure() => LedgerProblem.deviceMismatch,
    LedgerInvalidPsbtFailure() => LedgerProblem.invalidPsbt,
    LedgerRejectedByUserFailure() => LedgerProblem.rejectedByUser,
    LedgerDeviceLockedFailure() => LedgerProblem.deviceLocked,
    LedgerBitcoinAppNotOpenFailure() => LedgerProblem.bitcoinAppNotOpen,
    LedgerMissingPsbtFailure() => LedgerProblem.missingPsbt,
    LedgerMissingAddressFailure() => LedgerProblem.missingAddress,
    LedgerMissingDerivationPathFailure() => LedgerProblem.missingDerivationPath,
    LedgerMissingScriptTypeFailure() => LedgerProblem.missingScriptType,
    LedgerUnexpectedFailure() => LedgerProblem.unexpected,
  };
}
