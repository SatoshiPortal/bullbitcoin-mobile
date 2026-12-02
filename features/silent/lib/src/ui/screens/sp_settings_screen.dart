import 'dart:async';

import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullButtonSize,
        BullConfirmDialog,
        BullDialog,
        BullInputText,
        BullSettingsEntryItem,
        BullShapesX,
        BullSnackBar,
        BullThemeX,
        BullTypographyX,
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

// Fixed height of the scrollable notification debug console.
const double _consoleHeight = 240;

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
          return Scaffold(
            appBar: AppBar(
              leading: BackButton(
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go(widget.exitRedirectPath);
                  }
                },
              ),
              title: Text(context.silentLoc.silentSettingsTitle),
            ),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _BackendConfigSection(),
                    const Gap(24),
                    _WalletManagementSection(
                      exitRedirectPath: widget.exitRedirectPath,
                    ),
                    const Gap(24),
                    const _NotificationConsoleSection(),
                    if (state.isSaving || state.isFetchingDefaults) ...[
                      const Gap(16),
                      LinearProgressIndicator(
                        backgroundColor: context.bull.surface,
                        color: context.bull.primary,
                      ),
                    ],
                  ],
                ),
              ),
            ),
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.silentLoc.silentSettingsBackendConfig,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
        ),
        const Gap(8),
        SpBackendConfigForm<SpSettingsState>(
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
        ),
      ],
    );
  }
}

class _WalletManagementSection extends StatelessWidget {
  const _WalletManagementSection({required this.exitRedirectPath});

  final String exitRedirectPath;

  @override
  Widget build(BuildContext context) {
    final isLoading = context.select((SpCubit cubit) => cubit.state.isLoading);
    final isScanning = context.select(
      (SpCubit cubit) => cubit.state.isScanning,
    );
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.silentLoc.silentWalletManagement,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
        ),
        const Gap(4),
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
                    context.read<SpCubit>().setAutoScanEnabled(
                      isEnabled: value,
                    ),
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
      ],
    );
  }
}

Future<void> _editMinScanAmount(BuildContext context, int currentAmount) async {
  var text = '$currentAmount';
  // BullDialog, not AlertDialog: AlertDialog measures its children's intrinsic
  // width, which BullButton and BullInputText cannot report.
  final amount = await BullDialog.show<int>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final loc = context.silentLoc;
        final parsed = int.tryParse(text);
        return Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                namesRoute: true,
                container: true,
                child: Text(
                  loc.silentMinScanAmount,
                  style: context.bullType.subtitle.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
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
              const Gap(16),
              Row(
                children: [
                  Expanded(
                    child: BullButton.secondary(
                      size: BullButtonSize.small,
                      label: loc.cancel,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  const Gap(8),
                  Expanded(
                    child: BullButton.primary(
                      size: BullButtonSize.small,
                      label: loc.save,
                      onPressed:
                          parsed == null ||
                              parsed < 0 ||
                              parsed > SpConfig.maxMinScanAmountSat ||
                              parsed == currentAmount
                          ? null
                          : () async {
                              final confirmed = await BullConfirmDialog.show(
                                context,
                                title: loc.silentMinScanAmount,
                                message: loc.silentMinScanAmountConfirm,
                                confirmLabel: loc.save,
                                cancelLabel: loc.cancel,
                              );
                              if (confirmed && context.mounted) {
                                Navigator.of(context).pop(parsed);
                              }
                            },
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
  if (amount != null && context.mounted) {
    await context.read<SpSettingsCubit>().saveMinScanAmount(amount);
  }
}

/// Debug console: live list of every notification received from the Rust side.
class _NotificationConsoleSection extends StatelessWidget {
  const _NotificationConsoleSection();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SpSettingsCubit>();
    final console = context.select((SpSettingsCubit c) => c.state.console);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              context.silentLoc.silentNotificationsDebug,
              style: context.bullType.body.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            BullButton.secondary(
              size: BullButtonSize.small,
              compact: true,
              label: context.silentLoc.silentClearButton,
              onPressed: (console.isEmpty) ? null : cubit.clearConsole,
              textStyle: context.bullType.caption,
            ),
          ],
        ),
        const Gap(8),
        Container(
          height: _consoleHeight,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: context.bull.surface,
            borderRadius: BorderRadius.circular(context.bullShapes.card),
            border: Border.all(color: context.bull.border),
          ),
          child: console.isEmpty
              ? Center(
                  child: Text(
                    context.silentLoc.silentNoNotifications,
                    style: context.bullType.label
                        .copyWith(fontWeight: FontWeight.w400)
                        .copyWith(color: context.bull.textMuted),
                  ),
                )
              : ListView.builder(
                  reverse: true,
                  itemCount: console.length,
                  itemBuilder: (context, i) {
                    // Newest first.
                    final line = console[console.length - 1 - i];
                    return Text(
                      '${DateFormat.Hms().format(line.time)}  ${line.notification.consoleText}',
                      // No monospace token in the theme yet; the family is the
                      // one thing this console still hardcodes.
                      style: context.bullType.caption.copyWith(
                        fontFamily: 'monospace',
                        color: context.bull.onSurface,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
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
