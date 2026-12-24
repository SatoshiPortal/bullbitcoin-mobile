import 'dart:io' show Platform;

import 'package:bull_logger/bull_logger.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:signers_pages/signers_pages.dart'
    show
        LedgerActionPage,
        SignerActionCopy,
        SignerActionStage,
        SignerActionStatus;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show MaterialLocalizations;
import 'package:permission_handler/permission_handler.dart';
import 'package:primitives/primitives.dart'
    show NetworkEnv, Err, Result, ScriptType;
import 'package:screen_awake/screen_awake.dart';
import 'package:signers/src/ledger/domain/entities/ledger_device_entity.dart';
import 'package:signers/src/ledger/domain/ledger_failure.dart';
import 'package:signers/src/ledger/domain/usecases/connect_ledger_device_usecase.dart';
import 'package:signers/src/ledger/domain/usecases/disconnect_ledger_device_usecase.dart';
import 'package:signers/src/ledger/domain/usecases/dispose_ledger_connections_usecase.dart';
import 'package:signers/src/ledger/domain/usecases/scan_ledger_devices_usecase.dart';
import 'package:signers/src/ledger/domain/usecases/sign_psbt_ledger_usecase.dart';
import 'package:signers/src/ledger/domain/usecases/verify_address_ledger_usecase.dart';
import 'package:signers/src/ledger_flow/domain/read_ledger_account_usecase.dart';
import 'package:signers/src/ledger_flow/domain/signer_account.dart';
import 'package:signers/src/ledger_flow/ledger_action.dart';
import 'package:signers/src/ledger_flow/presentation/cubit/ledger_operation_cubit.dart';
import 'package:signers/src/ledger_flow/presentation/cubit/ledger_operation_state.dart';
import 'package:signers/src/ledger_flow/presentation/ledger_failure_l10n.dart';
import 'package:signers/src/signer_device.dart';
import 'package:signers/src/signers_l10n.dart';

class LedgerRouteParams {
  final NetworkEnv network;
  final String? psbt;
  final String? derivationPath;
  final String? address;
  final SignerDevice? requestedDeviceType;
  final ScriptType? scriptType;

  const LedgerRouteParams({
    required this.network,
    this.psbt,
    this.derivationPath,
    this.address,
    this.requestedDeviceType,
    this.scriptType,
  });
}

class LedgerActionView extends StatelessWidget {
  final GetIt services;
  final LedgerAction action;
  final LedgerRouteParams parameters;

  const LedgerActionView({
    super.key,
    required this.services,
    required this.action,
    required this.parameters,
  });

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => LedgerOperationCubit(
        network: parameters.network,
        scanLedgerDevicesUsecase: services<ScanLedgerDevicesUsecase>(),
        connectLedgerDeviceUsecase: services<ConnectLedgerDeviceUsecase>(),
        disconnectLedgerDeviceUsecase:
            services<DisconnectLedgerDeviceUsecase>(),
        disposeLedgerConnectionsUsecase:
            services<DisposeLedgerConnectionsUsecase>(),
        requestedDeviceType: parameters.requestedDeviceType,
      ),
      child: _LedgerActionBody(
        services: services,
        action: action,
        parameters: parameters,
      ),
    );
  }
}

class _LedgerActionBody extends StatefulWidget {
  final GetIt services;
  final LedgerAction action;
  final LedgerRouteParams parameters;

  const _LedgerActionBody({
    required this.services,
    required this.action,
    required this.parameters,
  });

  @override
  State<_LedgerActionBody> createState() => _LedgerActionBodyState();
}

class _LedgerActionBodyState extends State<_LedgerActionBody> {
  ScriptType _selectedScriptType = ScriptType.bip84;

  @override
  Widget build(BuildContext context) =>
      BlocConsumer<LedgerOperationCubit, LedgerOperationState>(
        listener: (context, state) {
          if (state.isSuccess) {
            if (!context.mounted) return;
            context.read<LedgerOperationCubit>().reset();
            _handleSuccess(context, state.result);
          } else if (state.isError && !_isBluetoothBlocked(state.failure)) {
            BullSnackBar.show(
              context,
              message: _getErrorMessage(context, state.failure),
            );
          }
        },
        builder: (context, state) {
          final loc = context.loc;
          final cubit = context.read<LedgerOperationCubit>();
          final address = widget.parameters.address;
          final bluetooth =
              widget.parameters.requestedDeviceType?.supportsBluetooth ?? true;
          return ScreenAwakeScope(
            enabled: !state.isInitial && !state.isSuccess && !state.isError,
            child: LedgerActionPage(
              copy: SignerActionCopy(
                title: widget.action.getTitle(context),
                headline: loc.ledgerConnectTitle,
                detail: Platform.isIOS
                    ? loc.ledgerInstructionsIos
                    : bluetooth
                    ? loc.ledgerInstructionsAndroidDual
                    : loc.ledgerInstructionsAndroidUsb,
              ),
              notice: _isBluetoothBlocked(state.failure)
                  ? _getErrorMessage(context, state.failure)
                  : null,
              status: _isBluetoothBlocked(state.failure)
                  ? null
                  : _statusFor(context, state),
              stage: switch (state.status) {
                LedgerOperationStatus.initial => SignerActionStage.idle,
                LedgerOperationStatus.scanning ||
                LedgerOperationStatus.connecting ||
                LedgerOperationStatus.processing => SignerActionStage.busy,
                LedgerOperationStatus.success => SignerActionStage.success,
                LedgerOperationStatus.error => SignerActionStage.failure,
              },
              address:
                  widget.action is VerifyAddressLedgerAction &&
                      state.isProcessing &&
                      address != null
                  ? (label: loc.ledgerVerifyAddressLabel, value: address)
                  : null,
              walletType:
                  widget.action is ImportWalletLedgerAction && state.isInitial
                  ? (
                      label: loc.ledgerWalletTypeSelectTitle,
                      selected: _selectedScriptType.name,
                      onSelected: (value) => setState(
                        () => _selectedScriptType = ScriptType.fromName(value),
                      ),
                      options: [
                        (
                          value: ScriptType.bip84.name,
                          title: loc.ledgerWalletTypeSegwit,
                          subtitle: loc.ledgerWalletTypeSegwitDescription,
                        ),
                        (
                          value: ScriptType.bip49.name,
                          title: loc.ledgerWalletTypeNestedSegwit,
                          subtitle: loc.ledgerWalletTypeNestedSegwitDescription,
                        ),
                        (
                          value: ScriptType.bip44.name,
                          title: loc.ledgerWalletTypeLegacy,
                          subtitle: loc.ledgerWalletTypeLegacyDescription,
                        ),
                      ],
                    )
                  : null,
              onBack: () => Navigator.of(context).pop(),
              primary: switch (state.status) {
                LedgerOperationStatus.initial => (
                  label: widget.action.getButtonText(context),
                  onPressed: () => _startOperation(context),
                ),
                // Denied access is fixed in Settings: that comes first, and
                // Try Again follows for when the user is back.
                LedgerOperationStatus.error
                    when state.failure is LedgerPermissionDeniedFailure =>
                  (
                    label: loc.ledgerButtonManagePermissions,
                    onPressed: _openAppSettings,
                  ),
                LedgerOperationStatus.error => (
                  label: loc.ledgerButtonTryAgain,
                  onPressed: cubit.reset,
                ),
                _ => null,
              },
              permissions:
                  state.isError &&
                      state.failure is LedgerPermissionDeniedFailure
                  ? (label: loc.ledgerButtonTryAgain, onPressed: cubit.reset)
                  : null,
              help: state.isInitial || state.isError
                  ? (
                      label: loc.ledgerButtonNeedHelp,
                      onPressed: () => _showInstructions(context),
                    )
                  : null,
            ),
          );
        },
      );

  /// Bluetooth denied or switched off: the page explains it in a notice
  /// rather than as a failed operation.
  static bool _isBluetoothBlocked(LedgerFailure? failure) =>
      failure is LedgerPermissionDeniedFailure ||
      failure is LedgerBluetoothUnavailableFailure;

  /// The live status under the instructions; none before the user starts.
  SignerActionStatus? _statusFor(
    BuildContext context,
    LedgerOperationState state,
  ) {
    final loc = context.loc;
    return switch (state.status) {
      LedgerOperationStatus.initial => null,
      LedgerOperationStatus.scanning => (
        title: loc.ledgerScanningTitle,
        detail: loc.ledgerScanningMessage,
      ),
      LedgerOperationStatus.connecting => (
        title: switch (state.connectedDevice) {
          final device? => loc.ledgerConnectingMessage(device.name),
          null => loc.ledgerConnectingSubtext,
        },
        detail: loc.ledgerConnectingSubtext,
      ),
      LedgerOperationStatus.processing => (
        title: widget.action.getProcessingText(context),
        detail: widget.action.getProcessingSubtext(context),
      ),
      LedgerOperationStatus.success => (
        title: widget.action.getSuccessText(context),
        detail: widget.action.getSuccessSubtext(context),
      ),
      LedgerOperationStatus.error => (
        title: loc.ledgerActionFailedMessage(widget.action.getTitle(context)),
        detail: _getErrorMessage(context, state.failure),
      ),
    };
  }

  Future<void> _startOperation(BuildContext context) async {
    final cubit = context.read<LedgerOperationCubit>();
    await cubit.executeOperation(() {
      final connectedDevice = cubit.connectedDevice;
      if (connectedDevice == null) {
        return Future.value(const Err(LedgerNoConnectionFailure()));
      }
      return _executeAction(connectedDevice);
    });
  }

  Future<Result<dynamic, LedgerFailure>> _executeAction(
    LedgerDeviceEntity device,
  ) {
    switch (widget.action) {
      case ImportWalletLedgerAction():
        return _executeImportWallet(device);
      case SignTransactionLedgerAction():
        return _executeSignTransaction(device);
      case VerifyAddressLedgerAction():
        return _executeVerifyAddress(device);
    }
  }

  Future<Result<SignerAccount, LedgerFailure>> _executeImportWallet(
    LedgerDeviceEntity device,
  ) {
    return widget.services<ReadLedgerAccountUsecase>().execute(
      network: widget.parameters.network,
      device: device,
      scriptType: _selectedScriptType,
    );
  }

  Future<Result<String, LedgerFailure>> _executeSignTransaction(
    LedgerDeviceEntity device,
  ) async {
    final psbt = widget.parameters.psbt;
    final derivationPath = widget.parameters.derivationPath;
    final scriptType = widget.parameters.scriptType;
    if (psbt == null) return const Err(LedgerMissingPsbtFailure());
    if (derivationPath == null) {
      return const Err(LedgerMissingDerivationPathFailure());
    }
    if (scriptType == null) return const Err(LedgerMissingScriptTypeFailure());

    return widget.services<SignPsbtLedgerUsecase>().execute(
      device,
      network: widget.parameters.network,
      psbt: psbt,
      derivationPath: derivationPath,
      scriptType: scriptType,
    );
  }

  Future<Result<bool, LedgerFailure>> _executeVerifyAddress(
    LedgerDeviceEntity device,
  ) async {
    final address = widget.parameters.address;
    final derivationPath = widget.parameters.derivationPath;
    final scriptType = widget.parameters.scriptType;
    if (address == null) return const Err(LedgerMissingAddressFailure());
    if (derivationPath == null) {
      return const Err(LedgerMissingDerivationPathFailure());
    }
    if (scriptType == null) return const Err(LedgerMissingScriptTypeFailure());

    return widget.services<VerifyAddressLedgerUsecase>().execute(
      network: widget.parameters.network,
      device: device,
      address: address,
      derivationPath: derivationPath,
      scriptType: scriptType,
    );
  }

  void _handleSuccess(BuildContext context, Object? result) {
    switch (widget.action) {
      case ImportWalletLedgerAction():
      case SignTransactionLedgerAction():
        context.pop(result);
      case VerifyAddressLedgerAction():
        BullSnackBar.show(
          context,
          message: context.loc.ledgerSuccessAddressVerified,
        );
        context.pop();
    }
  }

  void _showInstructions(BuildContext context) {
    BullInstructionsSheet.show(
      context,
      title: context.loc.ledgerHelpTitle,
      subtitle: context.loc.ledgerHelpSubtitle,
      closeTooltip: MaterialLocalizations.of(context).closeButtonTooltip,
      instructions: [
        context.loc.ledgerHelpStep1,
        context.loc.ledgerHelpStep2,
        context.loc.ledgerHelpStep3,
        context.loc.ledgerHelpStep4,
        context.loc.ledgerHelpStep5,
      ],
    );
  }

  Future<void> _openAppSettings() async {
    try {
      await openAppSettings();
    } catch (e) {
      log.warning('Could not open app settings', error: e.runtimeType);
    }
  }

  String _getErrorMessage(BuildContext context, LedgerFailure? failure) {
    // Translate only: the typed failure carries no raw text, and the raw
    // device/SDK reason was already logged at the repository boundary.
    return failure?.toTranslated(context) ?? context.loc.oopsSomethingWentWrong;
  }
}
