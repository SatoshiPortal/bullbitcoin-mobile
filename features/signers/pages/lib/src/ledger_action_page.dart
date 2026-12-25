import '../generated/l10n/signers_localizations.dart';

import 'package:bull_ui/bull_ui.dart';

import 'signer_action_layout.dart';

import 'package:material_ui/material_ui.dart' show MaterialLocalizations;
import 'package:primitives/primitives.dart' show ScriptType;

/// What the Ledger screen is doing for the user.
enum LedgerOperation { importWallet, signTransaction, verifyAddress }

/// How far the Ledger operation has got.
enum LedgerStage { initial, scanning, connecting, processing, success, error }

/// How the phone reaches the Ledger, which words the instructions.
enum LedgerTransport { ios, androidBluetoothOrUsb, androidUsb }

/// Why a Ledger operation failed, as the user is told.
enum LedgerProblem {
  permissionDenied,
  bluetoothUnavailable,
  noDevicesFound,
  multipleDevicesFound,
  deviceNotFound,
  noConnection,
  deviceBusy,
  deviceMismatch,
  invalidPsbt,
  rejectedByUser,
  deviceLocked,
  bitcoinAppNotOpen,
  missingPsbt,
  missingAddress,
  missingDerivationPath,
  missingScriptType,
  unexpected,
}

/// The message that tells the user why a Ledger operation failed.
extension LedgerProblemCopy on LedgerProblem {
  String message(BuildContext context) {
    final copy = SignersLocalizations.of(context);
    return switch (this) {
      LedgerProblem.permissionDenied => copy.ledgerErrorPermissionDenied,
      LedgerProblem.bluetoothUnavailable =>
        copy.ledgerErrorBluetoothUnavailable,
      LedgerProblem.noDevicesFound => copy.ledgerErrorNoDevicesFound,
      LedgerProblem.multipleDevicesFound =>
        copy.ledgerErrorMultipleDevicesFound,
      LedgerProblem.deviceNotFound => copy.ledgerErrorDeviceNotFound,
      LedgerProblem.noConnection => copy.ledgerErrorNoConnection,
      LedgerProblem.deviceBusy => copy.ledgerErrorDeviceBusy,
      LedgerProblem.deviceMismatch => copy.ledgerErrorDeviceMismatch,
      LedgerProblem.invalidPsbt => copy.ledgerErrorInvalidPsbt,
      LedgerProblem.rejectedByUser => copy.ledgerErrorRejectedByUser,
      LedgerProblem.deviceLocked => copy.ledgerErrorDeviceLocked,
      LedgerProblem.bitcoinAppNotOpen => copy.ledgerErrorBitcoinAppNotOpen,
      LedgerProblem.missingPsbt => copy.ledgerErrorMissingPsbt,
      LedgerProblem.missingAddress => copy.ledgerErrorMissingAddress,
      LedgerProblem.missingDerivationPath =>
        copy.ledgerErrorMissingDerivationPath,
      LedgerProblem.missingScriptType => copy.ledgerErrorMissingScriptType,
      LedgerProblem.unexpected => copy.oopsSomethingWentWrong,
    };
  }
}

/// One Ledger operation (`i-hw-ledger`) on the shared signer layout.
///
/// The page owns its copy. The caller passes the operation, its stage and the
/// raw values to show, and keeps the device, permissions and navigation.
class LedgerActionPage extends StatelessWidget {
  final LedgerOperation operation;
  final LedgerStage stage;
  final LedgerTransport transport;

  /// The failure behind the screen; none reads as an unknown one when the
  /// operation failed.
  final LedgerProblem? problem;

  /// The Ledger being connected to, once it is known.
  final String? deviceName;

  /// The address to compare with the device screen while it is verified.
  final String? address;
  final ScriptType scriptType;
  final ValueChanged<ScriptType> onScriptTypeSelected;
  final VoidCallback onBack;
  final VoidCallback onStart;
  final VoidCallback onRetry;
  final VoidCallback onOpenSettings;

  const LedgerActionPage({
    super.key,
    required this.operation,
    required this.stage,
    required this.transport,
    required this.scriptType,
    required this.onScriptTypeSelected,
    required this.onBack,
    required this.onStart,
    required this.onRetry,
    required this.onOpenSettings,
    this.problem,
    this.deviceName,
    this.address,
  });

  /// Bluetooth denied or switched off: the page explains it in a notice
  /// rather than as a failed operation.
  bool get _bluetoothBlocked =>
      problem == LedgerProblem.permissionDenied ||
      problem == LedgerProblem.bluetoothUnavailable;

  @override
  Widget build(BuildContext context) {
    final copy = SignersLocalizations.of(context);
    final initial = stage == LedgerStage.initial;
    final failed = stage == LedgerStage.error;
    final denied = failed && problem == LedgerProblem.permissionDenied;
    final problemMessage = (problem ?? LedgerProblem.unexpected).message(
      context,
    );
    return SignerActionLayout(
      copy: SignerActionCopy(
        title: _title(copy),
        headline: copy.ledgerConnectTitle,
        detail: switch (transport) {
          LedgerTransport.ios => copy.ledgerInstructionsIos,
          LedgerTransport.androidBluetoothOrUsb =>
            copy.ledgerInstructionsAndroidDual,
          LedgerTransport.androidUsb => copy.ledgerInstructionsAndroidUsb,
        },
      ),
      notice: _bluetoothBlocked ? problemMessage : null,
      status: _bluetoothBlocked ? null : _status(copy, problemMessage),
      stage: switch (stage) {
        LedgerStage.initial => SignerActionStage.idle,
        LedgerStage.scanning ||
        LedgerStage.connecting ||
        LedgerStage.processing => SignerActionStage.busy,
        LedgerStage.success => SignerActionStage.success,
        LedgerStage.error => SignerActionStage.failure,
      },
      details: switch (address) {
        final address? => SignerAddressCard(
          label: copy.ledgerVerifyAddressLabel,
          value: address,
        ),
        null => null,
      },
      walletType: operation == LedgerOperation.importWallet && initial
          ? (
              label: copy.ledgerWalletTypeSelectTitle,
              selected: scriptType.name,
              onSelected: (value) =>
                  onScriptTypeSelected(ScriptType.fromName(value)),
              options: [
                (
                  value: ScriptType.bip84.name,
                  title: copy.ledgerWalletTypeSegwit,
                  subtitle: copy.ledgerWalletTypeSegwitDescription,
                ),
                (
                  value: ScriptType.bip49.name,
                  title: copy.ledgerWalletTypeNestedSegwit,
                  subtitle: copy.ledgerWalletTypeNestedSegwitDescription,
                ),
                (
                  value: ScriptType.bip44.name,
                  title: copy.ledgerWalletTypeLegacy,
                  subtitle: copy.ledgerWalletTypeLegacyDescription,
                ),
              ],
            )
          : null,
      onBack: onBack,
      // Denied access is fixed in Settings: that comes first, and Try Again
      // follows for when the user is back.
      primary: initial
          ? (label: _button(copy), onPressed: onStart)
          : denied
          ? (
              label: copy.ledgerButtonManagePermissions,
              onPressed: onOpenSettings,
            )
          : failed
          ? (label: copy.ledgerButtonTryAgain, onPressed: onRetry)
          : null,
      permissions: denied
          ? (label: copy.ledgerButtonTryAgain, onPressed: onRetry)
          : null,
      help: initial || failed
          ? (
              label: copy.ledgerButtonNeedHelp,
              onPressed: () => _showInstructions(context, copy),
            )
          : null,
    );
  }

  String _title(SignersLocalizations copy) => switch (operation) {
    LedgerOperation.importWallet => copy.ledgerImportTitle,
    LedgerOperation.signTransaction => copy.ledgerSignTitle,
    LedgerOperation.verifyAddress => copy.ledgerVerifyTitle,
  };

  String _button(SignersLocalizations copy) => switch (operation) {
    LedgerOperation.importWallet => copy.ledgerImportButton,
    LedgerOperation.signTransaction => copy.ledgerSignButton,
    LedgerOperation.verifyAddress => copy.ledgerVerifyButton,
  };

  /// The live status under the instructions; none before the user starts.
  SignerActionStatus? _status(
    SignersLocalizations copy,
    String problem,
  ) => switch (stage) {
    LedgerStage.initial => null,
    LedgerStage.scanning => (
      title: copy.ledgerScanningTitle,
      detail: copy.ledgerScanningMessage,
    ),
    LedgerStage.connecting => (
      title: switch (deviceName) {
        final name? => copy.ledgerConnectingMessage(name),
        null => copy.ledgerConnectingSubtext,
      },
      detail: copy.ledgerConnectingSubtext,
    ),
    LedgerStage.processing => (
      title: switch (operation) {
        LedgerOperation.importWallet => copy.ledgerProcessingImport,
        LedgerOperation.signTransaction => copy.ledgerProcessingSign,
        LedgerOperation.verifyAddress => copy.ledgerProcessingVerify,
      },
      detail: switch (operation) {
        LedgerOperation.importWallet => copy.ledgerProcessingImportSubtext,
        LedgerOperation.signTransaction => copy.ledgerProcessingSignSubtext,
        LedgerOperation.verifyAddress => copy.ledgerProcessingVerifySubtext,
      },
    ),
    LedgerStage.success => (
      title: switch (operation) {
        LedgerOperation.importWallet => copy.ledgerSuccessImportTitle,
        LedgerOperation.signTransaction => copy.ledgerSuccessSignTitle,
        LedgerOperation.verifyAddress => copy.ledgerSuccessVerifyTitle,
      },
      detail: switch (operation) {
        LedgerOperation.importWallet => copy.ledgerSuccessImportDescription,
        LedgerOperation.signTransaction => copy.ledgerSuccessSignDescription,
        LedgerOperation.verifyAddress => copy.ledgerSuccessVerifyDescription,
      },
    ),
    LedgerStage.error => (
      title: copy.ledgerActionFailedMessage(_title(copy)),
      detail: problem,
    ),
  };

  void _showInstructions(BuildContext context, SignersLocalizations copy) {
    BullInstructionsSheet.show(
      context,
      title: copy.ledgerHelpTitle,
      subtitle: copy.ledgerHelpSubtitle,
      closeTooltip: MaterialLocalizations.of(context).closeButtonTooltip,
      instructions: [
        copy.ledgerHelpStep1,
        copy.ledgerHelpStep2,
        copy.ledgerHelpStep3,
        copy.ledgerHelpStep4,
        copy.ledgerHelpStep5,
      ],
    );
  }
}
