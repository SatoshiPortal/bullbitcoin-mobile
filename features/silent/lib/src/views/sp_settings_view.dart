import 'dart:async';

import 'package:silent_pages/silent_pages.dart'
    show
        SpBackendSubmit,
        SpHeaderValidationDisplay,
        SpMinScanAmountSheet,
        SpNotificationsSheet,
        SpServerSheet,
        SpSettingsNetwork,
        SpSettingsPage;
import 'package:bull_ui/bull_ui.dart'
    show BullBottomSheet, BullConfirmDialog, BullSnackBar;
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/sp_config.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_failure_l10n.dart';
import 'package:silent/src/presentation/sp_notification_console_text.dart';
import 'package:silent/src/presentation/sp_settings_cubit.dart';
import 'package:silent/src/presentation/sp_settings_state.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/sp_router.dart';
import 'package:silent/src/widgets/sp_backend_config_form.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class SpSettingsView extends StatefulWidget {
  const SpSettingsView({super.key, required this.exitRedirectPath});

  /// Destination after deletion or when settings was opened without a back stack.
  final String exitRedirectPath;

  @override
  State<SpSettingsView> createState() => _SpSettingsViewState();
}

class _SpSettingsViewState extends State<SpSettingsView> {
  @override
  void initState() {
    super.initState();
    scheduleMicrotask(() async {
      if (!mounted) return;
      final settingsCubit = context.read<SpSettingsCubit>();
      final network = context.read<SpCubit>().state.network;
      // initFromNetwork surfaces any config-load failure into the cubit state
      // (shown inline); await it so the future is not silently dropped.
      await settingsCubit.initFromNetwork(network);
    });
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<SpCubit, SpState>(
      listenWhen: (previous, current) => previous.network != current.network,
      listener: (context, state) {
        unawaited(
          context.read<SpSettingsCubit>().initFromNetwork(state.network),
        );
      },
      child: BlocConsumer<SpSettingsCubit, SpSettingsState>(
        listenWhen: (previous, current) => !previous.saved && current.saved,
        listener: (context, state) {
          unawaited(context.read<SpCubit>().reloadAfterBackendChange());
        },
        builder: (context, state) {
          final spState = context.watch<SpCubit>().state;
          // A revoke tears down the session a save is recreating, so the
          // wallet actions are blocked while a save runs, not only while the
          // SP cubit is busy.
          final disabled =
              spState.isLoading || spState.isScanning || state.isSaving;
          return SpSettingsPage(
            onBack: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(widget.exitRedirectPath);
              }
            },
            minScanAmountSat: state.minScanAmountSat,
            autoScanEnabled: spState.isAutoScanEnabled,
            // Usable while a scan runs: turning scanning off is how it stops.
            onAutoScanChanged: spState.isLoading || state.isSaving
                ? null
                : (value) {
                    // A wallet that was never scanned is asked where to start
                    // first, on the Scan screen.
                    if (value && !spState.hasScannedBefore) {
                      unawaited(context.pushNamed(SpRoute.spScan.name));
                      return;
                    }
                    unawaited(
                      context.read<SpCubit>().setAutoScanEnabled(
                        isEnabled: value,
                      ),
                    );
                  },
            headerValidationStatus: switch (spState.headerValidationStatus) {
              SpHeaderValidationStatus.idle => SpHeaderValidationDisplay.idle,
              SpHeaderValidationStatus.validating =>
                switch (spState.headerValidationPhase) {
                  SpHeaderValidationPhase.replay =>
                    SpHeaderValidationDisplay.checkingSavedHeaders,
                  SpHeaderValidationPhase.initialSync =>
                    SpHeaderValidationDisplay.syncingHeaders,
                  null => SpHeaderValidationDisplay.validatingIdle,
                },
              SpHeaderValidationStatus.reconnecting =>
                SpHeaderValidationDisplay.reconnecting,
              SpHeaderValidationStatus.valid => SpHeaderValidationDisplay.valid,
              SpHeaderValidationStatus.failed =>
                SpHeaderValidationDisplay.failed,
              SpHeaderValidationStatus.invalidChain =>
                SpHeaderValidationDisplay.invalidChain,
            },
            onServers: () => _openServers(context),
            onMinScan: disabled || !state.initialized
                ? null
                : () => _editMinScanAmount(context, state.minScanAmountSat),
            onScan: () => context.pushNamed(SpRoute.spScan.name),
            onHeaderValidation: () =>
                context.pushNamed(SpRoute.spHeaderValidation.name),
            onClear: disabled ? null : () => _clearScanState(context),
            onConsole: () => _openConsole(context),
            onDelete: disabled
                ? null
                : () => _deleteWallet(context, widget.exitRedirectPath),
            isBusy: state.isSaving || state.isFetchingDefaults,
            error: state.error?.toTranslated(context),
          );
        },
      ),
    );
  }
}

/// The server sheet (prototype `sp-settings` "Server settings"): Save asks
/// first (prototype `sp-save`), then closes the sheet once the save lands.
Future<void> _openServers(BuildContext context) {
  final settingsCubit = context.read<SpSettingsCubit>();
  final spCubit = context.read<SpCubit>();
  return BullBottomSheet.show<void>(
    context: context,
    avoidKeyboard: true,
    child: MultiBlocProvider(
      providers: [
        BlocProvider.value(value: settingsCubit),
        BlocProvider.value(value: spCubit),
      ],
      child: Builder(
        builder: (sheetContext) => SpServerSheet(
          title: sheetContext.silentLoc.silentSettingsBackendConfig,
          child: _BackendConfigSection(
            onSaved: () => Navigator.of(sheetContext).pop(),
          ),
        ),
      ),
    ),
  );
}

class _BackendConfigSection extends StatelessWidget {
  const _BackendConfigSection({required this.onSaved});

  final VoidCallback onSaved;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SpSettingsCubit>().state;
    final cubit = context.read<SpSettingsCubit>();
    final isWalletBusy = context.select(
      (SpCubit cubit) => cubit.state.isRevoking || cubit.state.isScanning,
    );

    return SpBackendConfigForm<SpSettingsState>(
      state: state,
      isBusy: state.isSaving,
      onFetchDefaults: cubit.fetchRegtestDefaults,
      onBlindbitChanged: cubit.setBlindbitUrl,
      onTestBlindbit: cubit.testBlindbit,
      onElectrumChanged: cubit.setElectrumUrl,
      onTestElectrum: cubit.testElectrum,
      // Network is fixed once the wallet exists: changing it would be a
      // different wallet. Read-only in settings; only editable at creation.
      networkField: SpSettingsNetwork(
        network: state.network.name,
        label: context.silentLoc.silentNetworkLabel,
        helperText: context.silentLoc.silentSettingsNetworkHelper,
      ),
      submit: SpBackendSubmit(
        onPressed: (!state.canSave || isWalletBusy)
            ? null
            : () async {
                final confirmed = await _confirm(
                  context,
                  title: context.silentLoc.silentSaveBackendConfigTitle,
                  content: context.silentLoc.silentSaveBackendConfigContent,
                  confirmLabel: context.silentLoc.save,
                );
                if (!confirmed || !context.mounted) return;
                await cubit.saveBackendConfig();
                // Saving unchanged servers succeeds without `saved`: close
                // the sheet on any save that ends without an error.
                if (context.mounted && cubit.state.error == null) onSaved();
              },
        label: context.silentLoc.save,
      ),
    );
  }
}

/// Minimum scan amount (prototype `sp-minscan`), saved once the sheet closes.
Future<void> _editMinScanAmount(BuildContext context, int currentAmount) async {
  final loc = context.silentLoc;
  final amount = await BullBottomSheet.show<int>(
    context: context,
    avoidKeyboard: true,
    child: Builder(
      builder: (sheetContext) => SpMinScanAmountSheet(
        title: loc.silentMinScanAmount,
        initialAmount: currentAmount,
        unitLabel: loc.silentSatsUnit,
        notes: [loc.silentMinScanAmountTradeoff, loc.silentMinScanAmountRescan],
        saveLabel: loc.save,
        isValid: (amount) =>
            amount >= 0 && amount <= SpConfig.maxMinScanAmountSat,
        onSave: (amount) => Navigator.of(sheetContext).pop(amount),
      ),
    ),
  );
  if (amount != null && context.mounted) {
    await context.read<SpSettingsCubit>().saveMinScanAmount(amount);
  }
}

/// Clear scan state (prototype `sp-clear`).
Future<void> _clearScanState(BuildContext context) async {
  final confirmed = await _confirm(
    context,
    title: context.silentLoc.silentClearScanStateTitle,
    content: context.silentLoc.silentClearScanStateContent,
    confirmLabel: context.silentLoc.silentClearButton,
  );
  if (!confirmed || !context.mounted) return;
  final ok = await context.read<SpCubit>().clearScanState();
  if (!context.mounted) return;
  final message = ok
      ? context.silentLoc.silentClearScanStateSuccess
      : context.read<SpCubit>().state.error?.toTranslated(context) ??
            context.silentLoc.oopsSomethingWentWrong;
  BullSnackBar.show(context, message: message);
}

/// Delete the wallet (prototype `sp-delete`), then leave Silent Payments.
Future<void> _deleteWallet(
  BuildContext context,
  String exitRedirectPath,
) async {
  final confirmed = await _confirm(
    context,
    title: context.silentLoc.silentDeleteWalletTitle,
    content: context.silentLoc.silentDeleteWalletContent,
    confirmLabel: context.silentLoc.delete,
  );
  if (!confirmed || !context.mounted) return;
  final deleted = await context.read<SpCubit>().revokeWallet();
  if (!context.mounted) return;
  if (!deleted) {
    final message =
        context.read<SpCubit>().state.error?.toTranslated(context) ??
        context.silentLoc.oopsSomethingWentWrong;
    BullSnackBar.show(context, message: message);
    return;
  }
  context.go(exitRedirectPath);
}

/// The notification log for debugging, live while the sheet is open.
Future<void> _openConsole(BuildContext context) {
  final cubit = context.read<SpSettingsCubit>();
  return BullBottomSheet.show<void>(
    context: context,
    child: BlocProvider.value(
      value: cubit,
      child: BlocBuilder<SpSettingsCubit, SpSettingsState>(
        builder: (context, state) => SpNotificationsSheet(
          title: context.silentLoc.silentNotificationsDebug,
          emptyLabel: context.silentLoc.silentNoNotifications,
          clearLabel: context.silentLoc.silentClearButton,
          lines: [
            for (final line in state.console)
              '${DateFormat.Hms().format(line.time)}  ${line.notification.consoleText}',
          ],
          onClear: state.console.isEmpty ? null : cubit.clearConsole,
        ),
      ),
    ),
  );
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String content,
  required String confirmLabel,
}) => BullConfirmDialog.show(
  context,
  title: title,
  message: content,
  confirmLabel: confirmLabel,
  cancelLabel: context.silentLoc.cancel,
);
