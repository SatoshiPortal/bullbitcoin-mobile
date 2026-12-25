import 'dart:async';

import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

import '../domain/ark_autoswap_settings.dart';
import '../presentation/ark_autoswap_cubit.dart';
import '../presentation/ark_failure_l10n.dart';
import '../presentation/ark_next_round_cubit.dart';
import '../presentation/ark_settings_cubit.dart';

Object _configuration(ArkAccountConfig config) => (
  config.id,
  config.arkUrl,
  config.primaryEsploraUrl,
  config.fallbackEsploraUrl,
  config.renewalThresholdBlocks,
);

class ArkSettingsView extends StatefulWidget {
  final ArkSettingsCubit cubit;
  final ValueChanged<ArkAccountConfig> onOpenAccount;
  final VoidCallback? onInfo;
  final VoidCallback? onVtxos;
  final VoidCallback? onBoard;
  final VoidCallback? onExits;

  /// Follows the server's round schedule while Ark is on. Without it the card
  /// shows the time as unavailable.
  final ArkNextRoundCubit? nextRound;

  /// Null when the host cannot offer automatic transfers.
  final ArkAutoswapCubit? autoswap;
  final VoidCallback? onAutoswap;

  const ArkSettingsView({
    super.key,
    required this.cubit,
    required this.onOpenAccount,
    this.onInfo,
    this.onVtxos,
    this.onBoard,
    this.onExits,
    this.nextRound,
    this.autoswap,
    this.onAutoswap,
  });

  @override
  State<ArkSettingsView> createState() => _ArkSettingsViewState();
}

class _ArkSettingsViewState extends State<ArkSettingsView> {
  late StreamSubscription<ArkSettingsState> _subscription;
  StreamSubscription<ArkAutoswapState>? _autoswapSubscription;

  @override
  void initState() {
    super.initState();
    _subscribe();
    widget.cubit.load();
    _followRounds();
    _followAutoswap();
  }

  void _followAutoswap() {
    _autoswapSubscription?.cancel();
    _autoswapSubscription = widget.autoswap?.stream.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(ArkSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cubit != widget.cubit) {
      _subscription.cancel();
      _subscribe();
      widget.cubit.load();
    }
    if (!identical(oldWidget.nextRound, widget.nextRound)) {
      oldWidget.nextRound?.stop();
    }
    if (!identical(oldWidget.autoswap, widget.autoswap)) _followAutoswap();
    _followRounds();
  }

  /// Asks the server for its round schedule only while Ark is on.
  void _followRounds() {
    final rounds = widget.nextRound;
    if (rounds == null || rounds.isClosed) return;
    final settings = widget.cubit.state.settings;
    if (settings != null && settings.enabled) {
      rounds.watch(settings.config.id);
    } else {
      rounds.stop();
    }
  }

  void _subscribe() {
    final source = widget.cubit;
    _subscription = source.stream.listen((_) {
      if (!mounted || widget.cubit != source) return;
      _followRounds();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _subscription.cancel();
    _autoswapSubscription?.cancel();
    super.dispose();
  }

  /// Turning Ark on needs explicit consent to the direct, non-Tor connection.
  /// The consent is bound to the exact providers shown in the dialog: if the
  /// configuration changes while the dialog is open, nothing is enabled.
  Future<void> _turnOn(ArkSettingsCubit owner, ArkAccountConfig shown) async {
    // Shown, and accepted with the sheet, only while no choice was made yet.
    final offered = switch (widget.autoswap) {
      final cubit? when cubit.state.loaded && cubit.state.settings == null =>
        cubit,
      _ => null,
    };
    final accepted = await BullBottomSheet.show<bool>(
      context: context,
      child: _ConsentSheet(config: shown, autoswap: offered != null),
    );
    if (accepted != true || !mounted || owner.isClosed) return;
    if (!identical(owner, widget.cubit)) return;
    final current = owner.state;
    final config = current.settings?.config;
    if (current is! ArkSettingsReady || config == null) return;
    if (current.settings?.enabled == true) return;
    if (_configuration(config) != _configuration(shown)) return;
    await owner.enable(privacyDisclosureAccepted: true);
    if (owner.state.settings?.enabled == true) await offered?.acceptDefaults();
  }

  ArkSettingsAutoswapData? _autoswap(
    BuildContext context,
    VoidCallback? onEdit,
  ) {
    final cubit = widget.autoswap;
    if (cubit == null || !cubit.state.loaded) return null;
    final settings =
        cubit.state.settings ?? const ArkAutoswapSettings(enabled: false);
    final amounts = _amounts(settings, arkLocalizationsOf(context).localeName);
    return ArkSettingsAutoswapData(
      enabled: settings.enabled,
      summary: arkLocalizationsOf(context)
          .arkAutoswapSummary(amounts.trigger, amounts.target, amounts.fee),
      onToggle: cubit.state.saving ? null : cubit.setEnabled,
      onEdit: onEdit,
    );
  }

  @override
  Widget build(BuildContext context) {
    final owner = widget.cubit;
    final state = owner.state;
    final settings = state.settings;
    bool current() =>
        mounted &&
        !owner.isClosed &&
        identical(owner, widget.cubit) &&
        identical(state, owner.state) &&
        state is ArkSettingsReady;
    VoidCallback? guarded(VoidCallback? action) =>
        state is ArkSettingsReady && action != null
        ? () {
            if (current() && owner.state.settings?.enabled == true) action();
          }
        : null;
    return ArkSettingsPage(
      data: ArkSettingsData(
        enabled: settings?.enabled,
        busy: state.busy,
        failure: state.failure?.toTranslated(context),
      ),
      nextRound: settings?.enabled == true
          ? _NextRoundCard(rounds: widget.nextRound)
          : null,
      autoswap: _autoswap(context, guarded(widget.onAutoswap)),
      onBack: () => Navigator.pop(context),
      onRetry: owner.load,
      onToggle: state is ArkSettingsReady && settings != null
          ? (value) {
              if (!current() || value == owner.state.settings?.enabled) return;
              if (value) {
                unawaited(_turnOn(owner, settings.config));
              } else {
                unawaited(owner.disable());
              }
            }
          : null,
      onAccount: settings != null && !state.busy
          ? guarded(() => widget.onOpenAccount(settings.config))
          : null,
      onInfo: guarded(widget.onInfo),
      onVtxos: guarded(widget.onVtxos),
      onBoard: guarded(widget.onBoard),
      onExits: guarded(widget.onExits),
    );
  }
}

class _NextRoundCard extends StatefulWidget {
  final ArkNextRoundCubit? rounds;

  const _NextRoundCard({required this.rounds});

  @override
  State<_NextRoundCard> createState() => _NextRoundCardState();
}

class _NextRoundCardState extends State<_NextRoundCard> {
  StreamSubscription<ArkNextRoundState>? _subscription;
  // Display-only tick: the countdown is redrawn from the fetched start time
  // each second; it never asks the server.
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(_NextRoundCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.rounds, widget.rounds)) {
      _subscription?.cancel();
      _subscribe();
    }
  }

  void _subscribe() {
    final source = widget.rounds;
    _subscription = source?.stream.listen((_) {
      if (mounted && identical(source, widget.rounds)) _sync();
    });
    _sync(rebuild: false);
  }

  void _sync({bool rebuild = true}) {
    final known = widget.rounds?.state is ArkNextRoundKnown;
    if (known && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!known) {
      _tick?.cancel();
      _tick = null;
    }
    if (rebuild) setState(() {});
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  ArkNextRoundStatus _status() {
    final rounds = widget.rounds;
    switch (rounds?.state) {
      case ArkNextRoundKnown(:final start) when rounds != null:
        final left = start.difference(rounds.now()).inSeconds;
        if (left <= 0) return const ArkNextRoundNow();
        if (left < 60) return ArkNextRoundInSeconds(left);
        return ArkNextRoundInMinutes((left / 60).ceil());
      case ArkNextRoundLoading():
        return const ArkNextRoundPending();
      case ArkNextRoundKnown() ||
          ArkNextRoundIdle() ||
          ArkNextRoundUnavailable() ||
          null:
        return const ArkNextRoundUnknown();
    }
  }

  @override
  Widget build(BuildContext context) => ArkNextRoundCard(status: _status());
}

/// The amounts of [settings] as the texts show them.
({String trigger, String target, String fee}) _amounts(
  ArkAutoswapSettings settings,
  String locale,
) => (
  trigger: FormatAmount.decimal(settings.triggerSats, locale: locale),
  target: FormatAmount.decimal(settings.targetSats, locale: locale),
  fee: settings.maxFeePercent.toString().replaceFirst(RegExp(r'\.0$'), ''),
);

/// The direct-connection consent: one sentence, then the exact servers the
/// user agrees to reach without Tor. Pops `true` only on explicit consent.
class _ConsentSheet extends StatelessWidget {
  final ArkAccountConfig config;

  /// Whether accepting also turns on automatic transfers to Bitcoin.
  final bool autoswap;

  const _ConsentSheet({required this.config, required this.autoswap});

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    final fallback = config.fallbackEsploraUrl;
    final defaults = _amounts(
      const ArkAutoswapSettings(enabled: true),
      l10n.localeName,
    );
    return Semantics(
      namesRoute: true,
      label: l10n.settingsConsentTitle,
      child: BullSheetContent(
        key: const ValueKey('ark-consent'),
        title: l10n.settingsConsentTitle,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullText(
              l10n.settingsConsentBody,
              role: BullTextRole.body,
              color: context.bull.textMuted,
            ),
            const Gap(BullSpacing.md),
            BullDetailsTable(
              framed: false,
              items: [
                BullDetailsTableItem(
                  label: l10n.arkServer,
                  displayValue: config.arkUrl.toString(),
                ),
                BullDetailsTableItem(
                  label: l10n.primaryChainSource,
                  displayValue: config.primaryEsploraUrl.toString(),
                ),
                if (fallback != null)
                  BullDetailsTableItem(
                    label: l10n.fallbackChainSource,
                    displayValue: fallback.toString(),
                  ),
              ],
            ),
            if (autoswap) ...[
              const Gap(BullSpacing.md),
              BullText(
                l10n.arkAutoswapConsent(
                  defaults.trigger,
                  defaults.target,
                  defaults.fee,
                ),
                role: BullTextRole.body,
                color: context.bull.textMuted,
              ),
            ],
          ],
        ),
        footer: Row(
          children: [
            Expanded(
              child: BullButton.secondary(
                label: l10n.cancel,
                onPressed: () => Navigator.pop(context, false),
              ),
            ),
            const Gap(BullSpacing.sm),
            Expanded(
              child: BullButton.primary(
                label: l10n.acceptPrivacy,
                uppercase: true,
                onPressed: () => Navigator.pop(context, true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
