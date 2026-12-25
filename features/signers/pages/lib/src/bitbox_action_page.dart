import '../generated/l10n/signers_localizations.dart';

import 'package:bull_ui/bull_ui.dart';

import 'signer_action_layout.dart';

import 'package:material_ui/material_ui.dart' show MaterialLocalizations;
import 'package:primitives/primitives.dart' show ScriptType;

/// What the BitBox screen is doing for the user.
enum BitBoxOperation {
  unlockDevice,
  pairDevice,
  importWallet,
  signTransaction,
  verifyAddress,
}

/// How far the BitBox operation has got.
enum BitBoxStage {
  initial,
  scanning,
  connecting,
  processing,
  pairingCode,
  password,
  addressVerification,
  success,
  error,
}

/// Why a BitBox operation failed, as the user is told.
enum BitBoxProblem {
  permissionDenied,
  bluetoothUnavailable,
  noDevicesFound,
  multipleDevicesFound,
  deviceNotFound,
  connectionTypeNotInitialized,
  deviceNotPaired,
  handshakeFailed,
  operationTimeout,
  connectionFailed,
  invalidResponse,
  operationCancelled,
  invalidParameters,
  unexpected,
}

/// The title of the snack bar that confirms a finished [operation].
extension BitBoxOperationSuccessCopy on BitBoxOperation {
  String successTitle(BuildContext context) {
    final copy = SignersLocalizations.of(context);
    return switch (this) {
      BitBoxOperation.unlockDevice => copy.bitboxActionUnlockDeviceSuccess,
      BitBoxOperation.pairDevice => copy.bitboxActionPairDeviceSuccess,
      BitBoxOperation.importWallet => copy.bitboxActionImportWalletSuccess,
      BitBoxOperation.signTransaction =>
        copy.bitboxActionSignTransactionSuccess,
      BitBoxOperation.verifyAddress => copy.bitboxActionVerifyAddressSuccess,
    };
  }
}

/// One BitBox operation (`i-hw-bitbox`) on the shared signer layout, with the
/// pairing code to compare against the device.
///
/// The page owns its copy. The caller passes the operation, its stage and the
/// raw values to show, and keeps the device, permissions and navigation.
class BitBoxActionPage extends StatelessWidget {
  final BitBoxOperation operation;
  final BitBoxStage stage;

  /// The failure behind a [BitBoxStage.error]; none reads as an unknown one.
  final BitBoxProblem? problem;

  /// Whether the device is reached over Bluetooth rather than USB.
  final bool bluetooth;

  /// The address to compare with the device screen while it is verified.
  final String? address;

  /// The code to compare with the device screen while pairing.
  final String? pairingCode;
  final ScriptType scriptType;
  final ValueChanged<ScriptType> onScriptTypeSelected;
  final VoidCallback onBack;
  final VoidCallback onStart;
  final VoidCallback onRetry;
  final VoidCallback onOpenSettings;

  const BitBoxActionPage({
    super.key,
    required this.operation,
    required this.stage,
    required this.bluetooth,
    required this.scriptType,
    required this.onScriptTypeSelected,
    required this.onBack,
    required this.onStart,
    required this.onRetry,
    required this.onOpenSettings,
    this.problem,
    this.address,
    this.pairingCode,
  });

  @override
  Widget build(BuildContext context) {
    final copy = SignersLocalizations.of(context);
    final title = _title(copy);
    final initial = stage == BitBoxStage.initial;
    final failed = stage == BitBoxStage.error;
    return SignerActionLayout(
      copy: SignerActionCopy(
        title: title,
        headline: copy.bitboxScreenConnectDevice,
        detail: bluetooth
            ? copy.bitboxScreenConnectSubtextBluetooth
            : copy.bitboxScreenConnectSubtext,
      ),
      stage: switch (stage) {
        BitBoxStage.initial => SignerActionStage.idle,
        BitBoxStage.success => SignerActionStage.success,
        BitBoxStage.error => SignerActionStage.failure,
        _ => SignerActionStage.busy,
      },
      status: _status(copy, title),
      details: switch ((address, pairingCode)) {
        (final address?, _) => SignerAddressCard(
          label: copy.bitboxScreenAddressToVerify,
          value: address,
          instruction: copy.bitboxScreenVerifyOnDevice,
        ),
        (_, final code?) => _PairingCode(
          value: code,
          instruction: copy.bitboxScreenWaitingConfirmation,
        ),
        _ => null,
      },
      walletType: operation == BitBoxOperation.importWallet && initial
          ? (
              label: copy.bitboxScreenSelectWalletType,
              selected: scriptType.name,
              onSelected: (value) =>
                  onScriptTypeSelected(ScriptType.fromName(value)),
              options: [
                (
                  value: ScriptType.bip84.name,
                  title: copy.bitboxScreenSegwitBip84,
                  subtitle: copy.bitboxScreenSegwitBip84Subtitle,
                ),
                (
                  value: ScriptType.bip49.name,
                  title: copy.bitboxScreenNestedSegwitBip49,
                  subtitle: copy.bitboxScreenNestedSegwitBip49Subtitle,
                ),
              ],
            )
          : null,
      onBack: onBack,
      primary: initial
          ? (label: _button(copy), onPressed: onStart)
          : failed
          ? (label: copy.bitboxScreenTryAgainButton, onPressed: onRetry)
          : null,
      permissions: failed && problem == BitBoxProblem.permissionDenied
          ? (
              label: copy.bitboxScreenManagePermissionsButton,
              onPressed: onOpenSettings,
            )
          : null,
      help: initial || failed
          ? (
              label: copy.bitboxScreenNeedHelpButton,
              onPressed: () => _showInstructions(context, copy),
            )
          : null,
    );
  }

  String _title(SignersLocalizations copy) => switch (operation) {
    BitBoxOperation.unlockDevice => copy.bitboxActionUnlockDeviceTitle,
    BitBoxOperation.pairDevice => copy.bitboxActionPairDeviceTitle,
    BitBoxOperation.importWallet => copy.bitboxActionImportWalletTitle,
    BitBoxOperation.signTransaction => copy.bitboxActionSignTransactionTitle,
    BitBoxOperation.verifyAddress => copy.bitboxActionVerifyAddressTitle,
  };

  String _button(SignersLocalizations copy) => switch (operation) {
    BitBoxOperation.unlockDevice => copy.bitboxActionUnlockDeviceButton,
    BitBoxOperation.pairDevice => copy.bitboxActionPairDeviceButton,
    BitBoxOperation.importWallet => copy.bitboxActionImportWalletButton,
    BitBoxOperation.signTransaction => copy.bitboxActionSignTransactionButton,
    BitBoxOperation.verifyAddress => copy.bitboxActionVerifyAddressButton,
  };

  /// The live status under the instructions; none before the user starts.
  SignerActionStatus? _status(
    SignersLocalizations copy,
    String title,
  ) => switch (stage) {
    BitBoxStage.initial => null,
    BitBoxStage.scanning => (
      title: copy.bitboxScreenScanning,
      detail: bluetooth
          ? copy.bitboxScreenScanningSubtextBluetooth
          : copy.bitboxScreenScanningSubtext,
    ),
    BitBoxStage.connecting => (
      title: copy.bitboxScreenConnecting,
      detail: copy.bitboxScreenConnectingSubtext,
    ),
    BitBoxStage.processing => (
      title: switch (operation) {
        BitBoxOperation.unlockDevice => copy.bitboxActionUnlockDeviceProcessing,
        BitBoxOperation.pairDevice => copy.bitboxActionPairDeviceProcessing,
        BitBoxOperation.importWallet => copy.bitboxActionImportWalletProcessing,
        BitBoxOperation.signTransaction =>
          copy.bitboxActionSignTransactionProcessing,
        BitBoxOperation.verifyAddress =>
          copy.bitboxActionVerifyAddressProcessing,
      },
      detail: switch (operation) {
        BitBoxOperation.unlockDevice =>
          copy.bitboxActionUnlockDeviceProcessingSubtext,
        BitBoxOperation.pairDevice =>
          copy.bitboxActionPairDeviceProcessingSubtext,
        BitBoxOperation.importWallet =>
          copy.bitboxActionImportWalletProcessingSubtext,
        BitBoxOperation.signTransaction =>
          copy.bitboxActionSignTransactionProcessingSubtext,
        BitBoxOperation.verifyAddress =>
          copy.bitboxActionVerifyAddressProcessingSubtext,
      },
    ),
    BitBoxStage.pairingCode => (
      title: copy.bitboxScreenPairingCode,
      detail: copy.bitboxScreenPairingCodeSubtext,
    ),
    BitBoxStage.password => (
      title: copy.bitboxScreenEnterPassword,
      detail: copy.bitboxScreenEnterPasswordSubtext,
    ),
    BitBoxStage.addressVerification => (
      title: copy.bitboxScreenVerifyAddress,
      detail: copy.bitboxScreenVerifyAddressSubtext,
    ),
    BitBoxStage.success => (
      title: switch (operation) {
        BitBoxOperation.unlockDevice => copy.bitboxActionUnlockDeviceSuccess,
        BitBoxOperation.pairDevice => copy.bitboxActionPairDeviceSuccess,
        BitBoxOperation.importWallet => copy.bitboxActionImportWalletSuccess,
        BitBoxOperation.signTransaction =>
          copy.bitboxActionSignTransactionSuccess,
        BitBoxOperation.verifyAddress => copy.bitboxActionVerifyAddressSuccess,
      },
      detail: switch (operation) {
        BitBoxOperation.unlockDevice =>
          copy.bitboxActionUnlockDeviceSuccessSubtext,
        BitBoxOperation.pairDevice => copy.bitboxActionPairDeviceSuccessSubtext,
        BitBoxOperation.importWallet =>
          copy.bitboxActionImportWalletSuccessSubtext,
        BitBoxOperation.signTransaction =>
          copy.bitboxActionSignTransactionSuccessSubtext,
        BitBoxOperation.verifyAddress =>
          copy.bitboxActionVerifyAddressSuccessSubtext,
      },
    ),
    BitBoxStage.error => (
      title: copy.bitboxScreenActionFailed(title),
      detail: _problemMessage(copy),
    ),
  };

  String _problemMessage(SignersLocalizations copy) {
    final problem = this.problem;
    if (bluetooth) {
      switch (problem) {
        case BitBoxProblem.permissionDenied:
          return copy.bitboxErrorBluetoothPermissionDenied;
        case BitBoxProblem.bluetoothUnavailable:
          return copy.bitboxErrorBluetoothUnavailable;
        case BitBoxProblem.noDevicesFound:
          return copy.bitboxErrorNoBleDevicesFound;
        case BitBoxProblem.multipleDevicesFound:
          return copy.bitboxErrorMultipleBleDevicesFound;
        default:
          break;
      }
    }
    return switch (problem) {
      null => copy.bitboxScreenUnknownError,
      BitBoxProblem.permissionDenied => copy.bitboxErrorPermissionDenied,
      BitBoxProblem.bluetoothUnavailable =>
        copy.bitboxErrorBluetoothUnavailable,
      BitBoxProblem.noDevicesFound => copy.bitboxErrorNoDevicesFound,
      BitBoxProblem.multipleDevicesFound =>
        copy.bitboxErrorMultipleDevicesFound,
      BitBoxProblem.deviceNotFound => copy.bitboxErrorDeviceNotFound,
      BitBoxProblem.connectionTypeNotInitialized =>
        copy.bitboxErrorConnectionTypeNotInitialized,
      BitBoxProblem.deviceNotPaired => copy.bitboxErrorDeviceNotPaired,
      BitBoxProblem.handshakeFailed => copy.bitboxErrorHandshakeFailed,
      BitBoxProblem.operationTimeout => copy.bitboxErrorOperationTimeout,
      BitBoxProblem.connectionFailed => copy.bitboxErrorConnectionFailed,
      BitBoxProblem.invalidResponse => copy.bitboxErrorInvalidResponse,
      BitBoxProblem.operationCancelled => copy.bitboxErrorOperationCancelled,
      BitBoxProblem.invalidParameters => copy.bitboxErrorOperationFailed,
      BitBoxProblem.unexpected => copy.oopsSomethingWentWrong,
    };
  }

  void _showInstructions(BuildContext context, SignersLocalizations copy) {
    BullInstructionsSheet.show(
      context,
      title: bluetooth
          ? copy.bitboxScreenTroubleshootingBluetoothTitle
          : copy.bitboxScreenTroubleshootingTitle,
      subtitle: bluetooth
          ? copy.bitboxScreenTroubleshootingBluetoothSubtitle
          : copy.bitboxScreenTroubleshootingSubtitle,
      closeTooltip: MaterialLocalizations.of(context).closeButtonTooltip,
      instructions: [
        copy.bitboxScreenTroubleshootingStep1,
        if (bluetooth) ...[
          copy.bitboxScreenTroubleshootingBluetoothStep1,
          copy.bitboxScreenTroubleshootingBluetoothStep2,
          copy.bitboxScreenTroubleshootingBluetoothStep3,
        ] else ...[
          copy.bitboxScreenTroubleshootingStep2,
          copy.bitboxScreenTroubleshootingStep3,
        ],
      ],
    );
  }
}

class _PairingCode extends StatelessWidget {
  final String value;
  final String instruction;

  const _PairingCode({required this.value, required this.instruction});

  @override
  Widget build(BuildContext context) {
    final type = context.bullType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(BullSpacing.page),
          decoration: BoxDecoration(
            color: context.bull.surfaceBright,
            borderRadius: BorderRadius.circular(context.bullShapes.card),
            border: Border.all(color: context.bull.outline),
          ),
          child: BullText(
            value,
            textAlign: TextAlign.center,
            style: type.subtitle.copyWith(
              fontFamily: type.mono.fontFamily,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
            ),
            color: context.bull.text,
          ),
        ),
        const Gap(BullSpacing.xs),
        BullText(
          instruction,
          textAlign: TextAlign.center,
          style: type.label,
          color: context.bull.textMuted,
        ),
      ],
    );
  }
}
