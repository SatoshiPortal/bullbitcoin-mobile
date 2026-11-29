import 'dart:io';

import 'package:signers/src/signer_device.dart';
import 'package:signers/src/ledger/domain/entities/ledger_device_entity.dart';
import 'package:signers/src/ledger/domain/ledger_failure.dart';
import 'package:signers/src/ledger/domain/usecases/connect_ledger_device_usecase.dart';
import 'package:signers/src/ledger/domain/usecases/disconnect_ledger_device_usecase.dart';
import 'package:signers/src/ledger/domain/usecases/dispose_ledger_connections_usecase.dart';
import 'package:signers/src/ledger_flow/domain/read_ledger_account_usecase.dart';
import 'package:signers/src/ledger/domain/usecases/scan_ledger_devices_usecase.dart';
import 'package:signers/src/ledger/domain/usecases/sign_psbt_ledger_usecase.dart';
import 'package:signers/src/ledger/domain/usecases/verify_address_ledger_usecase.dart';
import 'package:bull_ui/bull_ui.dart' show BullThemeX;
import 'package:signers/src/signers_l10n.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart'
    show NetworkEnv, Err, Result, ScriptType;
import 'package:signers/src/ledger_flow/domain/signer_account.dart';
import 'package:signers/src/ledger_flow/ledger_action.dart';
import 'package:signers/src/ledger_flow/presentation/cubit/ledger_operation_cubit.dart';
import 'package:signers/src/ledger_flow/presentation/cubit/ledger_operation_state.dart';
import 'package:signers/src/ledger_flow/presentation/ledger_failure_l10n.dart';
import 'package:get_it/get_it.dart';
import 'package:screen_awake/screen_awake.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButtonSize,
        BullBottomSheet,
        BullButton,
        BullFadingLinearProgress,
        BullInstructionsSheet,
        BullSelectableList,
        BullSelectableListItem,
        BullShapesX,
        BullSnackBar,
        BullText,
        BullTopBar,
        BullTypographyX,
        Gap;
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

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

class LedgerActionScreen extends StatelessWidget {
  final GetIt services;
  final LedgerAction action;
  final LedgerRouteParams parameters;

  const LedgerActionScreen({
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
      child: _LedgerActionView(
        services: services,
        action: action,
        parameters: parameters,
      ),
    );
  }
}

class _LedgerActionView extends StatefulWidget {
  final GetIt services;
  final LedgerAction action;
  final LedgerRouteParams parameters;

  const _LedgerActionView({
    required this.services,
    required this.action,
    required this.parameters,
  });

  @override
  State<_LedgerActionView> createState() => _LedgerActionViewState();
}

class _LedgerActionViewState extends State<_LedgerActionView> {
  ScriptType _selectedScriptType = ScriptType.bip84;

  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bull.background,
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(
          title: widget.action.getTitle(context),
          color: context.bull.background,
          onBack: () => Navigator.of(context).pop(),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: BlocSelector<LedgerOperationCubit, LedgerOperationState, bool>(
            selector: (state) =>
                state.status == LedgerOperationStatus.scanning ||
                state.status == LedgerOperationStatus.connecting,
            builder: (context, busy) => BullFadingLinearProgress(
              trigger: busy,
              backgroundColor: context.bull.background,
              foregroundColor: context.bull.primary,
            ),
          ),
        ),
      ),
      body: BlocConsumer<LedgerOperationCubit, LedgerOperationState>(
        listener: (context, state) {
          if (state.isSuccess) {
            if (!context.mounted) return;
            context.read<LedgerOperationCubit>().reset();
            _handleSuccess(context, state.result);
          } else if (state.isError) {
            BullSnackBar.show(
              context,
              message: _getErrorMessage(context, state.failure),
            );
          }
        },
        builder: (context, state) {
          return ScreenAwakeScope(
            enabled: !state.isInitial && !state.isSuccess && !state.isError,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: Center(
                  child: Column(
                    children: [
                      const Gap(32),
                      _buildMainContent(context, state),
                      const Gap(32),
                      _buildActionButtons(context, state),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMainContent(BuildContext context, LedgerOperationState state) {
    return Column(
      children: [
        _buildnIconsForState(context, state),
        const Gap(24),
        BullText(
          _getMainTextForState(context, state),
          textAlign: .center,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
        ),
        const Gap(16),
        BullText(
          _getSubTextForState(context, state),
          textAlign: .center,
          color: context.bull.textMuted,
          style: context.bullType.body,
        ),
        if (widget.action is VerifyAddressLedgerAction && state.isProcessing)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: _buildAddressDisplay(context),
          ),
        if (widget.action is ImportWalletLedgerAction && state.isInitial)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: _buildScriptTypeButton(context),
          ),
      ],
    );
  }

  Widget _buildnIconsForState(
    BuildContext context,
    LedgerOperationState state,
  ) {
    if (state.status == LedgerOperationStatus.initial) {
      return Row(
        mainAxisSize: .min,
        children: [
          if (widget.parameters.requestedDeviceType?.supportsBluetooth ?? true)
            Icon(Icons.bluetooth, size: 60, color: context.bull.primary),
        ],
      );
    }

    if (state.status == LedgerOperationStatus.scanning ||
        state.status == LedgerOperationStatus.connecting) {
      final usb = switch ((state.status, state.connectedDevice)) {
        (LedgerOperationStatus.connecting, final device?) =>
          device.connectionType == LedgerConnectionType.usb,
        _ =>
          !(widget.parameters.requestedDeviceType?.supportsBluetooth ?? true),
      };
      return Icon(
        usb ? Icons.usb : Icons.bluetooth_searching,
        size: 80,
        color: context.bull.primary,
      );
    }

    IconData icon;
    switch (state.status) {
      case LedgerOperationStatus.processing:
        icon = _getProcessingIcon();
      case LedgerOperationStatus.success:
        icon = Icons.check_circle;
      case LedgerOperationStatus.error:
        icon = Icons.error;
      default:
        return Container();
    }

    return Icon(icon, size: 80, color: context.bull.primary);
  }

  Widget _buildActionButtons(BuildContext context, LedgerOperationState state) {
    return Column(
      children: [
        if (state.isInitial)
          BullButton.primary(
            onPressed: () => _startOperation(context),
            label: widget.action.getButtonText(context),
          ),
        if (state.isError) ...[
          BullButton.primary(
            onPressed: () => context.read<LedgerOperationCubit>().reset(),
            label: context.loc.ledgerButtonTryAgain,
          ),
          if (state.failure is LedgerPermissionDeniedFailure) ...[
            const Gap(16),
            BullButton.secondary(
              onPressed: () => _openAppSettings(),
              label: context.loc.ledgerButtonManagePermissions,
            ),
          ],
        ],
        const Gap(16),
        if (state.isInitial || state.isError)
          BullButton.secondary(
            size: BullButtonSize.small,
            label: context.loc.ledgerButtonNeedHelp,
            onPressed: () => _showInstructions(context),
          ),
      ],
    );
  }

  Widget _buildAddressDisplay(BuildContext context) {
    final address = widget.parameters.address;

    if (address == null) return const SizedBox.shrink();

    return Column(
      children: [
        BullText(
          context.loc.ledgerVerifyAddressLabel,
          style: context.bullType.body,
          color: context.bull.textMuted,
        ),
        const Gap(8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.bull.surface,
            borderRadius: BorderRadius.circular(context.bullShapes.card),
            border: Border.all(color: context.bull.border, width: 1),
          ),
          child: SelectableText(
            address
                .replaceAllMapped(
                  RegExp('.{1,4}'),
                  (match) => '${match.group(0)} ',
                )
                .trim(),
            style: context.bullType.subtitle,
          ),
        ),
      ],
    );
  }

  Widget _buildScriptTypeButton(BuildContext context) {
    return Column(
      children: [
        BullText(
          context.loc.ledgerWalletTypeLabel,
          style: context.bullType.body,
          color: context.bull.textMuted,
        ),
        const Gap(12),
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: context.bull.surface,
            borderRadius: BorderRadius.circular(context.bullShapes.input),
            border: Border.all(color: context.bull.border, width: 1),
          ),
          child: Material(
            color: context.bull.transparent,
            child: Semantics(
              label: context.loc.ledgerWalletTypeLabel,
              value: _getScriptTypeDisplayName(context, _selectedScriptType),
              button: true,
              enabled: true,
              excludeSemantics: true,
              onTap: () => _showScriptTypeSelection(context),
              child: InkWell(
                borderRadius: BorderRadius.circular(context.bullShapes.input),
                onTap: () => _showScriptTypeSelection(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    mainAxisAlignment: .spaceBetween,
                    children: [
                      Expanded(
                        child: BullText(
                          _getScriptTypeDisplayName(
                            context,
                            _selectedScriptType,
                          ),
                          style: context.bullType.body
                              .copyWith(fontWeight: FontWeight.w500)
                              .copyWith(fontWeight: .w500),
                        ),
                      ),
                      Icon(
                        Icons.arrow_drop_down,
                        color: context.bull.textMuted,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _getScriptTypeDisplayName(
    BuildContext context,
    ScriptType scriptType,
  ) {
    switch (scriptType) {
      case ScriptType.bip84:
        return context.loc.ledgerWalletTypeSegwit;
      case ScriptType.bip49:
        return context.loc.ledgerWalletTypeNestedSegwit;
      case ScriptType.bip44:
        return context.loc.ledgerWalletTypeLegacy;
    }
  }

  Future<void> _showScriptTypeSelection(BuildContext context) async {
    final scriptTypeItems = [
      BullSelectableListItem(
        value: 'bip84',
        title: context.loc.ledgerWalletTypeSegwit,
        subtitle1: context.loc.ledgerWalletTypeSegwitDescription,
        subtitle2: '',
      ),
      BullSelectableListItem(
        value: 'bip49',
        title: context.loc.ledgerWalletTypeNestedSegwit,
        subtitle1: context.loc.ledgerWalletTypeNestedSegwitDescription,
        subtitle2: '',
      ),
      BullSelectableListItem(
        value: 'bip44',
        title: context.loc.ledgerWalletTypeLegacy,
        subtitle1: context.loc.ledgerWalletTypeLegacyDescription,
        subtitle2: '',
      ),
    ];

    final selected = await BullBottomSheet.show<String>(
      context: context,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                const Gap(16),
                BullText(
                  context.loc.ledgerWalletTypeSelectTitle,
                  style: context.bullType.subtitle.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Gap(16),
                BullSelectableList(
                  selectedValue: _selectedScriptType.name,
                  items: scriptTypeItems,
                ),
                const Gap(24),
              ],
            ),
          ),
        ),
      ),
    );

    if (selected != null) {
      final newScriptType = ScriptType.fromName(selected);
      if (newScriptType != _selectedScriptType) {
        setState(() => _selectedScriptType = newScriptType);
      }
    }
  }

  IconData _getProcessingIcon() {
    switch (widget.action) {
      case ImportWalletLedgerAction():
        return Icons.download;
      case SignTransactionLedgerAction():
        return Icons.edit;
      case VerifyAddressLedgerAction():
        return Icons.verified_user;
    }
  }

  String _getMainTextForState(
    BuildContext context,
    LedgerOperationState state,
  ) {
    switch (state.status) {
      case LedgerOperationStatus.initial:
        return context.loc.ledgerConnectTitle;
      case LedgerOperationStatus.scanning:
        return context.loc.ledgerScanningTitle;
      case LedgerOperationStatus.connecting:
        return switch (state.connectedDevice) {
          final device? => context.loc.ledgerConnectingMessage(device.name),
          null => context.loc.ledgerConnectingSubtext,
        };
      case LedgerOperationStatus.processing:
        return widget.action.getProcessingText(context);
      case LedgerOperationStatus.success:
        return widget.action.getSuccessText(context);
      case LedgerOperationStatus.error:
        return context.loc.ledgerActionFailedMessage(
          widget.action.getTitle(context),
        );
    }
  }

  String _getSubTextForState(BuildContext context, LedgerOperationState state) {
    switch (state.status) {
      case LedgerOperationStatus.initial:
        return Platform.isIOS
            ? context.loc.ledgerInstructionsIos
            : (widget.parameters.requestedDeviceType?.supportsBluetooth ==
                  false)
            ? context.loc.ledgerInstructionsAndroidUsb
            : context.loc.ledgerInstructionsAndroidDual;
      case LedgerOperationStatus.scanning:
        return context.loc.ledgerScanningMessage;
      case LedgerOperationStatus.connecting:
        return context.loc.ledgerConnectingSubtext;
      case LedgerOperationStatus.processing:
        return widget.action.getProcessingSubtext(context);
      case LedgerOperationStatus.success:
        return widget.action.getSuccessSubtext(context);
      case LedgerOperationStatus.error:
        return _getErrorMessage(context, state.failure);
    }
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

    if (psbt == null) {
      return const Err(LedgerMissingPsbtFailure());
    }

    if (derivationPath == null) {
      return const Err(LedgerMissingDerivationPathFailure());
    }

    if (scriptType == null) {
      return const Err(LedgerMissingScriptTypeFailure());
    }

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

    if (address == null) {
      return const Err(LedgerMissingAddressFailure());
    }

    if (derivationPath == null) {
      return const Err(LedgerMissingDerivationPathFailure());
    }

    if (scriptType == null) {
      return const Err(LedgerMissingScriptTypeFailure());
    }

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
        context.pop(result);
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
      log.warning('Could not open app settings', error: e);
    }
  }

  String _getErrorMessage(BuildContext context, LedgerFailure? failure) {
    // Translate only: the typed failure carries no raw text, and the raw
    // device/SDK reason was already logged at the repository boundary.
    return failure?.toTranslated(context) ?? context.loc.oopsSomethingWentWrong;
  }
}
