import 'dart:async';

import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart' show ValueListenableBuilder;

import '../../generated/l10n/ark_localizations.dart';
import '../presentation/ark_l10n.dart';
import '../presentation/ark_next_round_cubit.dart';
import '../presentation/ark_settings_cubit.dart';
import '../presentation/ark_failure_l10n.dart';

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
  final ValueListenable<bool>? sendingOff;

  const ArkSettingsView({
    super.key,
    required this.cubit,
    required this.onOpenAccount,
    this.onInfo,
    this.onVtxos,
    this.onBoard,
    this.onExits,
    this.nextRound,
    this.sendingOff,
  });

  @override
  State<ArkSettingsView> createState() => _ArkSettingsViewState();
}

class _ArkSettingsViewState extends State<ArkSettingsView> {
  late StreamSubscription<ArkSettingsState> _subscription;

  @override
  void initState() {
    super.initState();
    _subscribe();
    widget.cubit.load();
    _followRounds();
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
    super.dispose();
  }

  /// Turning Ark on needs explicit consent to the direct, non-Tor connection.
  /// The consent is bound to the exact providers shown in the dialog: if the
  /// configuration changes while the dialog is open, nothing is enabled.
  Future<void> _turnOn(ArkSettingsCubit owner, ArkAccountConfig shown) async {
    final accepted = await BullBottomSheet.show<bool>(
      context: context,
      child: _ConsentSheet(config: shown),
    );
    if (accepted != true || !mounted || owner.isClosed) return;
    if (!identical(owner, widget.cubit)) return;
    final current = owner.state;
    final config = current.settings?.config;
    if (current is! ArkSettingsReady || config == null) return;
    if (current.settings?.enabled == true) return;
    if (_configuration(config) != _configuration(shown)) return;
    await owner.enable(privacyDisclosureAccepted: true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    final owner = widget.cubit;
    final state = owner.state;
    final settings = state.settings;
    bool current() =>
        mounted &&
        !owner.isClosed &&
        identical(owner, widget.cubit) &&
        identical(state, owner.state) &&
        state is ArkSettingsReady;
    VoidCallback? guarded(
      VoidCallback? action, {
      bool blockWhenSendingOff = false,
    }) =>
        state is ArkSettingsReady &&
            action != null &&
            (!blockWhenSendingOff || widget.sendingOff?.value != true)
        ? () {
            if (current() &&
                owner.state.settings?.enabled == true &&
                (!blockWhenSendingOff || widget.sendingOff?.value != true)) {
              action();
            }
          }
        : null;
    Widget page(bool off) => ArkSettingsPage(
      data: ArkSettingsData(
        enabled: settings?.enabled,
        busy: state.busy,
        failure: state.failure?.toTranslated(context),
      ),
      copy: ArkSettingsCopy(
        title: l10n.title,
        settingsOffTitle: l10n.settingsOffTitle,
        settingsOffBody: l10n.settingsOffBody,
        settingsWalletRow: l10n.settingsWalletRow,
        arkInfo: l10n.arkInfo,
        vtxos: l10n.vtxos,
        boardToArk: l10n.boardToArk,
        exits: l10n.exits,
        backgroundNotice: l10n.backgroundNotice,
        unavailable: l10n.unavailable,
        retry: l10n.retry,
      ),
      nextRound: settings?.enabled == true
          ? _NextRoundCard(label: l10n.nextRound, rounds: widget.nextRound)
          : null,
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
      onBoard: off ? null : guarded(widget.onBoard, blockWhenSendingOff: true),
      onExits: off ? null : guarded(widget.onExits, blockWhenSendingOff: true),
    );
    final sendingOff = widget.sendingOff;
    return sendingOff == null
        ? page(false)
        : ValueListenableBuilder<bool>(
            valueListenable: sendingOff,
            builder: (context, off, _) => page(off),
          );
  }
}

class _NextRoundCard extends StatefulWidget {
  final String label;
  final ArkNextRoundCubit? rounds;

  const _NextRoundCard({required this.label, required this.rounds});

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

  String _value(ArkLocalizations l10n) {
    final rounds = widget.rounds;
    switch (rounds?.state) {
      case ArkNextRoundKnown(:final start) when rounds != null:
        final left = start.difference(rounds.now()).inSeconds;
        if (left <= 0) return l10n.nextRoundNow;
        if (left < 60) return l10n.nextRoundSeconds(left);
        return l10n.nextRoundMinutes((left / 60).ceil());
      case ArkNextRoundLoading():
        return l10n.loading;
      case ArkNextRoundKnown() ||
          ArkNextRoundIdle() ||
          ArkNextRoundUnavailable() ||
          null:
        return l10n.unknown;
    }
  }

  @override
  Widget build(BuildContext context) => ArkNextRoundCard(
    label: widget.label,
    value: _value(arkLocalizationsOf(context)),
  );
}

/// The direct-connection consent: one sentence, then the exact servers the
/// user agrees to reach without Tor. Pops `true` only on explicit consent.
class _ConsentSheet extends StatelessWidget {
  final ArkAccountConfig config;

  const _ConsentSheet({required this.config});

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    final fallback = config.fallbackEsploraUrl;
    return SafeArea(
      top: false,
      child: Padding(
        key: const ValueKey('ark-consent'),
        padding: const EdgeInsets.fromLTRB(
          BullSpacing.lg,
          BullSpacing.lg,
          BullSpacing.lg,
          BullSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              namesRoute: true,
              child: BullText(
                l10n.settingsConsentTitle,
                role: BullTextRole.title,
              ),
            ),
            const Gap(BullSpacing.sm),
            BullText(
              l10n.settingsConsentBody,
              role: BullTextRole.body,
              color: context.bull.textMuted,
            ),
            const Gap(BullSpacing.md),
            BullDetailsTable(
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
            const Gap(BullSpacing.lg),
            BullButton.primary(
              label: l10n.acceptPrivacy,
              onPressed: () => Navigator.pop(context, true),
            ),
            const Gap(BullSpacing.xs),
            BullButton.secondary(
              label: l10n.cancel,
              onPressed: () => Navigator.pop(context, false),
            ),
          ],
        ),
      ),
    );
  }
}
