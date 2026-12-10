import 'dart:async';

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullConfirmDialog,
        BullInputText,
        BullSettingsEntryItem,
        BullSnackBar,
        BullThemeX,
        Gap;
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/domain/sp_config.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_failure_l10n.dart';
import 'package:silent/src/presentation/sp_notification_console_text.dart';
import 'package:silent/src/presentation/sp_settings_cubit.dart';
import 'package:silent/src/presentation/sp_settings_state.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/ui/sp_router.dart';
import 'package:silent/src/ui/widgets/sp_backend_config_form.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class SpSettingsScreen extends StatefulWidget {
  const SpSettingsScreen({super.key, required this.exitRedirectPath});

  /// Destination after deletion or when settings was opened without a back stack.
  final String exitRedirectPath;

  @override
  State<SpSettingsScreen> createState() => _SpSettingsScreenState();
}

class _SpSettingsScreenState extends State<SpSettingsScreen> {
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
          final loc = context.silentLoc;
          return SpSettingsPage(
            onBack: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(widget.exitRedirectPath);
              }
            },
            copy: (
              title: loc.silentSettingsTitle,
              backendTitle: loc.silentSettingsBackendConfig,
              walletTitle: loc.silentWalletManagement,
              consoleTitle: loc.silentNotificationsDebug,
              consoleEmpty: loc.silentNoNotifications,
              clearConsole: loc.silentClearButton,
            ),
            backendForm: const _BackendConfigSection(),
            walletEntries: _walletEntries(context, widget.exitRedirectPath),
            consoleLines: [
              for (final line in state.console)
                '${DateFormat.Hms().format(line.time)}  ${line.notification.consoleText}',
            ],
            onClearConsole: state.console.isEmpty
                ? null
                : context.read<SpSettingsCubit>().clearConsole,
            isBusy: state.isSaving || state.isFetchingDefaults,
          );
        },
      ),
    );
  }
}

class _BackendConfigSection extends StatelessWidget {
  const _BackendConfigSection();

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
      networkField: TextFormField(
        key: ValueKey('settings_network_${state.network.name}'),
        initialValue: state.network.name,
        enabled: false,
        decoration: InputDecoration(
          labelText: context.silentLoc.silentNetworkLabel,
          helperText: context.silentLoc.silentSettingsNetworkHelper,
        ),
      ),
      submit: BullButton.primary(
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
              },
        label: context.silentLoc.silentSaveBackendConfigButton,
      ),
    );
  }
}

List<Widget> _walletEntries(BuildContext context, String exitRedirectPath) {
  final isLoading = context.select((SpCubit cubit) => cubit.state.isLoading);
  final isScanning = context.select((SpCubit cubit) => cubit.state.isScanning);
  // A revoke tears down the session a save is recreating, so the delete entry
  // is blocked while a save runs, not only while the SP cubit is busy.
  final (isSaving, initialized, minScanAmount) = context.select(
    (SpSettingsCubit cubit) => (
      cubit.state.isSaving,
      cubit.state.initialized,
      cubit.state.minScanAmountSat,
    ),
  );
  final disabled = isLoading || isScanning || isSaving;

  return [
    BullSettingsEntryItem(
      icon: Icons.account_balance_wallet,
      title: context.silentLoc.silentOpenWallet,
      onTap: () => context.pushNamed(SpRoute.spWalletDetail.name),
    ),
    BullSettingsEntryItem(
      icon: Icons.toll,
      title: context.silentLoc.coinsTitle,
      onTap: () => context.pushNamed(SpRoute.spCoins.name),
    ),
    BullSettingsEntryItem(
      icon: Icons.search,
      title: context.silentLoc.silentScan,
      onTap: () => context.pushNamed(SpRoute.spScan.name),
    ),
    BullSettingsEntryItem(
      icon: Icons.verified_outlined,
      title: context.silentLoc.silentHeaderValidationTitle,
      onTap: () => context.pushNamed(SpRoute.spHeaderValidation.name),
    ),
    BullSettingsEntryItem(
      icon: Icons.autorenew,
      title: context.silentLoc.silentAutoScanEntry,
      subtitle: context.select((SpCubit c) => c.state.isAutoScanEnabled)
          ? context.silentLoc.silentAutoScanOnSubtitle
          : context.silentLoc.silentAutoScanOffSubtitle,
      trailing: Switch(
        value: context.select((SpCubit c) => c.state.isAutoScanEnabled),
        onChanged: disabled
            ? null
            : (value) => unawaited(
                context.read<SpCubit>().setAutoScanEnabled(isEnabled: value),
              ),
      ),
    ),
    BullSettingsEntryItem(
      icon: Icons.filter_alt_outlined,
      title: context.silentLoc.silentMinScanAmount,
      subtitle: context.silentLoc.silentMinScanAmountValue(
        NumberFormat.decimalPattern(context.silentLoc.localeName)
            .format(minScanAmount),
      ),
      onTap: disabled || !initialized
          ? null
          : () => _editMinScanAmount(context, minScanAmount),
    ),
    BullSettingsEntryItem(
      icon: Icons.restart_alt,
      title: context.silentLoc.silentClearScanStateEntry,
      onTap: disabled
          ? null
          : () async {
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
                  : context.read<SpCubit>().state.error?.toTranslated(
                          context,
                        ) ??
                        context.silentLoc.oopsSomethingWentWrong;
              BullSnackBar.show(context, message: message);
            },
    ),
    BullSettingsEntryItem(
      icon: Icons.delete_outline,
      title: context.silentLoc.silentDeleteWalletEntry,
      iconColor: context.bull.error,
      textColor: context.bull.error,
      onTap: disabled
          ? null
          : () async {
              final confirmed = await _confirm(
                context,
                title: context.silentLoc.silentDeleteWalletTitle,
                content: context.silentLoc.silentDeleteWalletContent,
                confirmLabel: context.silentLoc.delete,
                destructive: true,
              );
              if (!confirmed || !context.mounted) return;
              final deleted = await context.read<SpCubit>().revokeWallet();
              if (!context.mounted) return;
              if (!deleted) {
                final message =
                    context.read<SpCubit>().state.error?.toTranslated(
                      context,
                    ) ??
                    context.silentLoc.oopsSomethingWentWrong;
                BullSnackBar.show(context, message: message);
                return;
              }
              context.go(exitRedirectPath);
            },
    ),
  ];
}

Future<void> _editMinScanAmount(BuildContext context, int currentAmount) async {
  var text = '$currentAmount';
  final amount = await showDialog<int>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final loc = context.silentLoc;
        final parsed = int.tryParse(text);
        return AlertDialog(
          scrollable: true,
          title: Text(loc.silentMinScanAmount),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(loc.silentMinScanAmountTradeoff),
              const Gap(8),
              Text(loc.silentMinScanAmountRescan),
              const Gap(16),
              Semantics(
                label: loc.silentMinScanAmount,
                child: BullInputText(
                  value: text,
                  digitsOnly: true,
                  maxLines: 1,
                  onChanged: (value) => setState(() => text = value),
                ),
              ),
            ],
          ),
          actions: [
            BullButton.secondary(
              label: loc.cancel,
              onPressed: () => Navigator.of(context).pop(),
            ),
            BullButton.primary(
              label: loc.save,
              onPressed:
                  parsed == null ||
                      parsed < 0 ||
                      parsed > SpConfig.maxMinScanAmountSat ||
                      parsed == currentAmount
                  ? null
                  : () => Navigator.of(context).pop(parsed),
            ),
          ],
        );
      },
    ),
  );
  if (amount != null && context.mounted) {
    await context.read<SpSettingsCubit>().saveMinScanAmount(amount);
  }
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String content,
  required String confirmLabel,
  bool destructive = false,
}) => BullConfirmDialog.show(
  context,
  title: title,
  message: content,
  confirmLabel: confirmLabel,
  cancelLabel: context.silentLoc.cancel,
  destructive: destructive,
);
