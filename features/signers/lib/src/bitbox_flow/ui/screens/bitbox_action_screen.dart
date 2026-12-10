import 'dart:io' show Platform;

import 'package:bull_logger/bull_logger.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show Icons, MaterialLocalizations;
import 'package:permission_handler/permission_handler.dart';
import 'package:primitives/primitives.dart'
    show NetworkEnv, Err, Ok, Result, ScriptType;
import 'package:screen_awake/screen_awake.dart';
import 'package:signers/src/bitbox/domain/errors/bitbox_failure.dart';
import 'package:signers/src/bitbox/domain/repositories/bitbox_device_repository.dart';
import 'package:signers/src/bitbox/domain/usecases/connect_bitbox_device_usecase.dart';
import 'package:signers/src/bitbox/domain/usecases/pair_bitbox_device_usecase.dart';
import 'package:signers/src/bitbox/domain/usecases/scan_bitbox_devices_usecase.dart';
import 'package:signers/src/bitbox/domain/usecases/unlock_bitbox_device_usecase.dart';
import 'package:signers/src/bitbox_flow/bitbox_action.dart';
import 'package:signers/src/bitbox_flow/domain/disconnect_bitbox_device_usecase.dart';
import 'package:signers/src/bitbox_flow/domain/dispose_bitbox_connections_usecase.dart';
import 'package:signers/src/bitbox_flow/domain/read_bitbox_account_usecase.dart';
import 'package:signers/src/bitbox_flow/domain/sign_psbt_bitbox_usecase.dart';
import 'package:signers/src/bitbox_flow/domain/verify_address_bitbox_usecase.dart';
import 'package:signers/src/bitbox_flow/presentation/bitbox_failure_l10n.dart';
import 'package:signers/src/bitbox_flow/presentation/cubit/bitbox_operation_cubit.dart';
import 'package:signers/src/bitbox_flow/presentation/cubit/bitbox_operation_state.dart';
import 'package:signers/src/ledger_flow/domain/signer_account.dart';
import 'package:signers/src/signer_device.dart';
import 'package:signers/src/signers_l10n.dart';

bool get _usesBluetoothTransport => !Platform.isAndroid;

class BitBoxRouteParams {
  final NetworkEnv network;
  final String? psbt;
  final String? derivationPath;
  final String? address;
  final SignerDevice? requestedDeviceType;
  final ScriptType? scriptType;

  const BitBoxRouteParams({
    required this.network,
    this.psbt,
    this.derivationPath,
    this.address,
    this.requestedDeviceType,
    this.scriptType,
  });
}

class BitBoxActionScreen extends StatelessWidget {
  final GetIt services;
  final BitBoxAction action;
  final BitBoxRouteParams parameters;

  const BitBoxActionScreen({
    super.key,
    required this.services,
    required this.action,
    required this.parameters,
  });

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => BitBoxOperationCubit(
        disconnect: services<DisconnectBitBoxDeviceUsecase>(),
        dispose: services<DisposeBitBoxConnectionsUsecase>(),
        network: parameters.network,
        scanBitBoxDevicesUsecase: services<ScanBitBoxDevicesUsecase>(),
        connectBitBoxDeviceUsecase: services<ConnectBitBoxDeviceUsecase>(),
      ),
      child: _BitBoxActionBody(
        services: services,
        action: action,
        parameters: parameters,
      ),
    );
  }
}

class _BitBoxActionBody extends StatefulWidget {
  final GetIt services;
  final BitBoxAction action;
  final BitBoxRouteParams parameters;

  const _BitBoxActionBody({
    required this.services,
    required this.action,
    required this.parameters,
  });

  @override
  State<_BitBoxActionBody> createState() => _BitBoxActionBodyState();
}

class _BitBoxActionBodyState extends State<_BitBoxActionBody> {
  ScriptType _selectedScriptType = ScriptType.bip84;

  @override
  Widget build(
    BuildContext context,
  ) => BlocConsumer<BitBoxOperationCubit, BitBoxOperationState>(
    listener: (context, state) {
      if (state.isSuccess) {
        BullSnackBar.show(
          context,
          message: widget.action.toSuccessText(context),
        );
        if (widget.action == const BitBoxAction.importWallet()) {
          if (state.result is SignerAccount && state.connectedDevice != null) {
            _returnAccount(context, state.result as SignerAccount);
          }
        } else if (widget.action == const BitBoxAction.verifyAddress()) {
          Navigator.of(context).pop();
        } else if (widget.action == const BitBoxAction.signTransaction()) {
          Navigator.of(context).pop(state.result);
        }
      }
    },
    builder: (context, state) {
      final loc = context.loc;
      final cubit = context.read<BitBoxOperationCubit>();
      final address =
          state.isShowingAddressVerification &&
              widget.action == const BitBoxAction.verifyAddress()
          ? state.result as String?
          : null;
      return ScreenAwakeScope(
        enabled: !state.isInitial && !state.isSuccess && !state.isError,
        child: BitBoxActionView(
          copy: SignerActionCopy(
            title: widget.action.toTitle(context),
            headline: _getMainTextForState(context, state),
            detail: _getSubTextForState(context, state),
          ),
          icon: _icon(state.status, bluetooth: _usesBluetoothTransport),
          address: address == null
              ? null
              : (
                  label: loc.bitboxScreenAddressToVerify,
                  value: address,
                  instruction: loc.bitboxScreenVerifyOnDevice,
                ),
          pairingCode: state.isShowingPairingCode
              ? (
                  value: state.result?.toString() ?? '',
                  instruction: loc.bitboxScreenWaitingConfirmation,
                )
              : null,
          walletType:
              widget.action == const BitBoxAction.importWallet() &&
                  state.isInitial
              ? (
                  label: loc.bitboxScreenWalletTypeLabel,
                  value: _walletTypeLabel(context),
                  onPressed: () => _showScriptTypeSelection(context),
                )
              : null,
          onBack: () => Navigator.of(context).pop(),
          primary: switch (state.status) {
            BitBoxOperationStatus.initial => (
              label: widget.action.toButtonText(context),
              onPressed: () => _executeAction(context),
            ),
            BitBoxOperationStatus.error => (
              label: loc.bitboxScreenTryAgainButton,
              onPressed: cubit.reset,
            ),
            _ => null,
          },
          permissions:
              state.isError && state.failure is PermissionDeniedBitBoxFailure
              ? (
                  label: loc.bitboxScreenManagePermissionsButton,
                  onPressed: _openAppSettings,
                )
              : null,
          help: state.isInitial || state.isError
              ? (
                  label: loc.bitboxScreenNeedHelpButton,
                  onPressed: () => _showInstructions(context),
                )
              : null,
        ),
      );
    },
  );

  IconData _icon(BitBoxOperationStatus status, {required bool bluetooth}) =>
      switch (status) {
        BitBoxOperationStatus.initial =>
          bluetooth ? Icons.bluetooth : Icons.usb,
        BitBoxOperationStatus.scanning => Icons.search,
        BitBoxOperationStatus.connecting => Icons.link,
        BitBoxOperationStatus.processing => Icons.sync,
        BitBoxOperationStatus.showingPairingCode => Icons.security,
        BitBoxOperationStatus.waitingForPassword => Icons.lock,
        BitBoxOperationStatus.showingAddressVerification => Icons.verified_user,
        BitBoxOperationStatus.success => Icons.check_circle,
        BitBoxOperationStatus.error => Icons.error,
      };

  Future<void> _executeAction(BuildContext context) async {
    final cubit = context.read<BitBoxOperationCubit>();

    if (widget.action == const BitBoxAction.importWallet()) {
      await _executeImportWithPairing(cubit);
    } else if (widget.action == const BitBoxAction.verifyAddress()) {
      await _executeVerifyAddress(cubit);
    } else if (widget.action == const BitBoxAction.signTransaction()) {
      await _executeSignTransaction(cubit);
    }
  }

  void _returnAccount(BuildContext context, SignerAccount account) {
    if (context.mounted) {
      context.pop(account);
    }
  }

  Future<void> _executeVerifyAddress(BitBoxOperationCubit cubit) async {
    await cubit.executeOperation(() async {
      final readiness = await _ensureDeviceReady(cubit);
      if (!mounted) return const Ok(null);
      if (readiness case Err(:final failure)) return Err(failure);

      final device = cubit.state.connectedDevice;
      if (device == null) return const Err(DeviceNotFoundBitBoxFailure());
      final address = widget.parameters.address;
      final derivationPath = widget.parameters.derivationPath;
      final scriptType = widget.parameters.scriptType ?? ScriptType.bip84;

      if (address == null || derivationPath == null) {
        return const Err(
          InvalidParametersBitBoxFailure(
            'verify requested without address/derivationPath',
          ),
        );
      }

      cubit.showAddressVerification(address);

      return widget.services<VerifyAddressBitBoxUsecase>().execute(
        network: widget.parameters.network,
        device: device,
        address: address,
        derivationPath: derivationPath,
        scriptType: scriptType,
      );
    });
  }

  Future<void> _executeSignTransaction(BitBoxOperationCubit cubit) async {
    await cubit.executeOperation(() async {
      final readiness = await _ensureDeviceReady(cubit);
      if (!mounted) return const Ok(null);
      if (readiness case Err(:final failure)) return Err(failure);

      final device = cubit.state.connectedDevice;
      if (device == null) return const Err(DeviceNotFoundBitBoxFailure());
      final psbt = widget.parameters.psbt;
      final derivationPath = widget.parameters.derivationPath;
      final scriptType = widget.parameters.scriptType ?? ScriptType.bip84;

      if (psbt == null || derivationPath == null) {
        return const Err(
          InvalidParametersBitBoxFailure(
            'sign requested without psbt/derivationPath',
          ),
        );
      }

      return widget.services<SignPsbtBitBoxUsecase>().execute(
        device,
        network: widget.parameters.network,
        psbt: psbt,
        derivationPath: derivationPath,
        scriptType: scriptType,
      );
    });
  }

  Future<Result<void, BitBoxFailure>> _ensureDeviceReady(
    BitBoxOperationCubit cubit,
  ) async {
    final device = cubit.state.connectedDevice;
    if (device == null) return const Err(DeviceNotFoundBitBoxFailure());
    final repository = widget.services<BitBoxDeviceRepository>();

    final fingerprint = await repository.getMasterFingerprint(device);
    if (!mounted) return const Ok(null);
    if (fingerprint case Err()) {
      cubit.showWaitingForPassword();

      final String pairingCode;
      switch (await widget.services<UnlockBitBoxDeviceUsecase>().execute(
        device,
      )) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          pairingCode = value;
      }

      if (!mounted) return const Ok(null);
      if (pairingCode.isNotEmpty) {
        cubit.showPairingCode(pairingCode);

        if (await widget.services<PairBitBoxDeviceUsecase>().execute(device)
            case Err(:final failure)) {
          return Err(failure);
        }
      }
    }
    cubit.showProcessing();
    return const Ok(null);
  }

  Future<void> _executeImportWithPairing(BitBoxOperationCubit cubit) async {
    await cubit.executeOperation(() async {
      final readiness = await _ensureDeviceReady(cubit);
      if (!mounted) return const Ok(null);
      if (readiness case Err(:final failure)) return Err(failure);

      final device = cubit.state.connectedDevice;
      if (device == null) return const Err(DeviceNotFoundBitBoxFailure());

      return widget.services<ReadBitBoxAccountUsecase>().execute(
        network: widget.parameters.network,
        device: device,
        scriptType: _selectedScriptType,
      );
    });
  }

  String _walletTypeLabel(BuildContext context) =>
      switch (_selectedScriptType) {
        ScriptType.bip84 => context.loc.bitboxScreenSegwitBip84,
        ScriptType.bip49 => context.loc.bitboxScreenNestedSegwitBip49,
        _ => '',
      };

  Future<void> _showScriptTypeSelection(BuildContext context) async {
    final loc = context.loc;
    final navigator = Navigator.of(context);
    final selected = await BullBottomSheet.show<String>(
      context: context,
      child: SignerWalletTypeSheet(
        title: loc.bitboxScreenSelectWalletType,
        selectedValue: _selectedScriptType.name,
        onSelected: navigator.pop<String>,
        items: [
          BullSelectableListItem(
            value: 'bip84',
            title: loc.bitboxScreenSegwitBip84,
            subtitle1: loc.bitboxScreenSegwitBip84Subtitle,
            subtitle2: '',
          ),
          BullSelectableListItem(
            value: 'bip49',
            title: loc.bitboxScreenNestedSegwitBip49,
            subtitle1: loc.bitboxScreenNestedSegwitBip49Subtitle,
            subtitle2: '',
          ),
        ],
      ),
    );

    if (mounted && selected != null) {
      final newScriptType = ScriptType.fromName(selected);
      if (newScriptType != _selectedScriptType) {
        setState(() => _selectedScriptType = newScriptType);
      }
    }
  }

  void _showInstructions(BuildContext context) {
    final loc = context.loc;
    final bluetooth = _usesBluetoothTransport;
    BullInstructionsSheet.show(
      context,
      title: bluetooth
          ? loc.bitboxScreenTroubleshootingBluetoothTitle
          : loc.bitboxScreenTroubleshootingTitle,
      subtitle: bluetooth
          ? loc.bitboxScreenTroubleshootingBluetoothSubtitle
          : loc.bitboxScreenTroubleshootingSubtitle,
      closeTooltip: MaterialLocalizations.of(context).closeButtonTooltip,
      instructions: [
        loc.bitboxScreenTroubleshootingStep1,
        if (bluetooth) ...[
          loc.bitboxScreenTroubleshootingBluetoothStep1,
          loc.bitboxScreenTroubleshootingBluetoothStep2,
          loc.bitboxScreenTroubleshootingBluetoothStep3,
        ] else ...[
          loc.bitboxScreenTroubleshootingStep2,
          loc.bitboxScreenTroubleshootingStep3,
        ],
      ],
    );
  }

  Future<void> _openAppSettings() async {
    try {
      await openAppSettings();
    } catch (e) {
      log.warning('Could not open app settings', error: e);
    }
  }

  String _getMainTextForState(
    BuildContext context,
    BitBoxOperationState state,
  ) => switch (state.status) {
    BitBoxOperationStatus.initial => context.loc.bitboxScreenConnectDevice,
    BitBoxOperationStatus.scanning => context.loc.bitboxScreenScanning,
    BitBoxOperationStatus.connecting => context.loc.bitboxScreenConnecting,
    BitBoxOperationStatus.processing => widget.action.toProcessingText(context),
    BitBoxOperationStatus.showingPairingCode =>
      context.loc.bitboxScreenPairingCode,
    BitBoxOperationStatus.waitingForPassword =>
      context.loc.bitboxScreenEnterPassword,
    BitBoxOperationStatus.showingAddressVerification =>
      context.loc.bitboxScreenVerifyAddress,
    BitBoxOperationStatus.success => widget.action.toSuccessText(context),
    BitBoxOperationStatus.error => context.loc.bitboxScreenActionFailed(
      widget.action.toTitle(context),
    ),
  };

  String _getSubTextForState(
    BuildContext context,
    BitBoxOperationState state,
  ) => switch (state.status) {
    BitBoxOperationStatus.initial =>
      _usesBluetoothTransport
          ? context.loc.bitboxScreenConnectSubtextBluetooth
          : context.loc.bitboxScreenConnectSubtext,
    BitBoxOperationStatus.scanning =>
      _usesBluetoothTransport
          ? context.loc.bitboxScreenScanningSubtextBluetooth
          : context.loc.bitboxScreenScanningSubtext,
    BitBoxOperationStatus.connecting =>
      context.loc.bitboxScreenConnectingSubtext,
    BitBoxOperationStatus.processing => widget.action.toProcessingSubText(
      context,
    ),
    BitBoxOperationStatus.showingPairingCode =>
      context.loc.bitboxScreenPairingCodeSubtext,
    BitBoxOperationStatus.waitingForPassword =>
      context.loc.bitboxScreenEnterPasswordSubtext,
    BitBoxOperationStatus.showingAddressVerification =>
      context.loc.bitboxScreenVerifyAddressSubtext,
    BitBoxOperationStatus.success => widget.action.toSuccessSubText(context),
    BitBoxOperationStatus.error => _getErrorTextForState(context, state),
  };

  String _getErrorTextForState(
    BuildContext context,
    BitBoxOperationState state,
  ) {
    if (_usesBluetoothTransport) {
      switch (state.failure) {
        case PermissionDeniedBitBoxFailure():
          return context.loc.bitboxErrorBluetoothPermissionDenied;
        case BluetoothUnavailableBitBoxFailure():
          return context.loc.bitboxErrorBluetoothUnavailable;
        case NoDevicesFoundBitBoxFailure():
          return context.loc.bitboxErrorNoBleDevicesFound;
        case MultipleDevicesFoundBitBoxFailure():
          return context.loc.bitboxErrorMultipleBleDevicesFound;
        default:
          break;
      }
    }

    return state.failure?.toTranslated(context) ??
        context.loc.bitboxScreenUnknownError;
  }
}
