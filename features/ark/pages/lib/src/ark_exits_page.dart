import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show SliverPadding, SliverToBoxAdapter;

import '../generated/l10n/ark_localizations.dart';
import 'ark_amount_text.dart';
import 'ark_exit_steps.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;

final class ArkExitsData {
  /// Null while it is not known yet.
  final bool? online;
  final bool empty;
  final bool available;
  final bool hidden;
  final bool stale;
  final bool recovery;
  final BigInt? waitingSats;
  final bool feesTooHigh;
  final bool stuck;
  final List<ArkExitRowData> rows;

  const ArkExitsData({
    required this.online,
    required this.empty,
    required this.available,
    required this.hidden,
    required this.stale,
    required this.recovery,
    required this.waitingSats,
    this.feesTooHigh = false,
    this.stuck = false,
    required this.rows,
  });
}

class ArkExitsPage extends StatelessWidget {
  final ArkExitsData data;
  final ArkExitDetailData? detail;
  final VoidCallback onBack;
  final VoidCallback onNewExit;
  final VoidCallback? onSendOnChain;

  /// Opens the review of the fees the exits wait for.
  final VoidCallback? onReviewFees;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onDetails;

  const ArkExitsPage({
    super.key,
    required this.data,
    required this.detail,
    required this.onBack,
    required this.onNewExit,
    required this.onSendOnChain,
    this.onReviewFees,
    required this.onRefresh,
    required this.onDetails,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final exit = detail;
    return BullScaffold(
      backgroundColor: context.bull.background,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            BullSpacing.page,
            BullSpacing.xs,
            BullSpacing.page,
            BullSpacing.lg,
          ),
          child: detail == null
              ? BullButton.primary(
                  label: loc.arkStartEmergencyExit,
                  uppercase: true,
                  onPressed: data.available ? onNewExit : null,
                )
              : BullButton.primary(
                  label: loc.arkExitDone,
                  uppercase: true,
                  onPressed: onBack,
                ),
        ),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: loc.arkExits, onBack: onBack),
            Expanded(
              child: BullPullableBody(
                onRefresh: onRefresh,
                slowPlane: exit == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: BullSpacing.md,
                        ),
                        child: _detailsHeader(context, exit),
                      ),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      BullSpacing.page,
                      BullSpacing.zero,
                      BullSpacing.page,
                      BullSpacing.md,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: exit == null
                            ? _home(context, loc)
                            : _details(context, loc, exit),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailsHeader(BuildContext context, ArkExitDetailData detail) {
    final steps = detail.steps;
    final colors = context.bull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (detail.waiting case final waiting?) ...[
          const Gap(BullSpacing.sm),
          BullNotice(body: waiting, tone: BullNoticeTone.warning, tinted: true),
          const Gap(BullSpacing.md),
        ],
        Container(
          padding: const EdgeInsets.all(BullSpacing.md),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(context.bullShapes.card),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ExitStatusBadge(label: detail.status, tone: detail.tone),
              const Gap(BullSpacing.sm),
              BullText(
                detail.amount,
                role: BullTextRole.headline,
                fontWeight: FontWeight.w700,
              ),
              if (steps != null) ...[
                const Gap(BullSpacing.sm),
                _StepProgress(steps: steps),
              ],
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _details(
    BuildContext context,
    ArkLocalizations loc,
    ArkExitDetailData detail,
  ) {
    final steps = detail.steps;
    return [
      const Gap(BullSpacing.md),
      if (steps == null)
        BullNotice(
          body: detail.unavailable,
          tone: BullNoticeTone.error,
          tinted: true,
        )
      else
        ArkExitSteps(steps: steps),
      if (detail.stale case final stale?) _ExitNote(stale),
      // The claim transaction is the one fact the steps can't show.
      if (detail.claimTxid case final txid?) ...[
        const Gap(BullSpacing.md),
        BullDetailsTable(
          framed: false,
          items: [
            BullDetailsTableItem(
              label: loc.arkClaimTxid,
              displayWidget: BullTextLink(
                text: txid.short,
                semanticsLabel: '${loc.arkClaimTxid}: ${txid.short}',
                textAlign: TextAlign.end,
                copyValue: txid.full,
                copiedMessage: loc.arkCopied,
                onLongPressHint: loc.arkCopy,
                onTap: () => BullIdentifierSheet.show(
                  context,
                  title: loc.arkClaimTxid,
                  value: txid.full,
                  copyLabel: loc.arkCopy,
                  copiedMessage: loc.arkCopied,
                  splitTransactionId: true,
                ),
              ),
            ),
          ],
        ),
      ],
    ];
  }

  List<Widget> _home(BuildContext context, ArkLocalizations loc) {
    final colors = context.bull;
    return [
      const Gap(BullSpacing.sm),
      Row(
        children: [
          BullStatusDot(
            tone: switch (data.online) {
              true => BullStatusTone.success,
              false => BullStatusTone.error,
              null => BullStatusTone.neutral,
            },
          ),
          const Gap(BullSpacing.xs),
          Expanded(
            child: BullText(
              switch (data.online) {
                true => loc.arkExitServerOnline,
                false => loc.arkExitServerOffline,
                null => loc.arkLoading,
              },
              role: BullTextRole.label,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      const Gap(BullSpacing.sm),
      Semantics(
        header: true,
        child: BullText(
          loc.arkEmergencyOnlyTitle.toUpperCase(),
          role: BullTextRole.display,
        ),
      ),
      const Gap(BullSpacing.xs),
      BullText(
        loc.arkEmergencyOnlyBody,
        role: BullTextRole.body,
        color: colors.textMuted,
      ),
      const Gap(BullSpacing.xxs),
      BullText(
        loc.arkEmergencySendInstead,
        role: BullTextRole.body,
        color: colors.textMuted,
      ),
      if (onSendOnChain case final sendOnChain?) ...[
        const Gap(BullSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: BullButton.secondary(
            label: loc.arkExitSendOnChain,
            size: BullButtonSize.small,
            compact: true,
            onPressed: sendOnChain,
          ),
        ),
      ],
      if (data.stale) _ExitNote(loc.arkStale),
      if (data.recovery) _ExitNote(loc.arkRecovery),
      if (data.waitingSats case final sats?) ...[
        const Gap(BullSpacing.sm),
        BullNotice(
          body: loc.arkExitWaitingForFunds(
            arkObservedSatsText(context, sats, hidden: data.hidden),
          ),
          tone: BullNoticeTone.warning,
        ),
      ],
      if (data.feesTooHigh) ...[
        const Gap(BullSpacing.sm),
        BullNotice(
          body: loc.arkExitFeesTooHigh,
          tone: BullNoticeTone.warning,
          action: BullButton.secondary(
            label: loc.arkExitReviewFees,
            uppercase: true,
            onPressed: onReviewFees,
          ),
        ),
      ],
      if (data.stuck) ...[
        const Gap(BullSpacing.sm),
        BullNotice(body: loc.arkExitStuck, tone: BullNoticeTone.warning),
      ],
      const Gap(BullSpacing.lg),
      BullSectionHeader(title: loc.arkExitListTitle),
      const Gap(BullSpacing.xs),
      if (data.empty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: BullSpacing.lg),
          child: Column(
            children: [
              BullText(
                loc.arkNoEmergencyExits,
                role: BullTextRole.body,
                fontWeight: FontWeight.w600,
                textAlign: TextAlign.center,
              ),
              const Gap(BullSpacing.xxs),
              BullText(
                loc.arkNoEmergencyExitsBody,
                role: BullTextRole.body,
                color: colors.textMuted,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      if (data.rows.isNotEmpty) ...[
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, exit) in data.rows.indexed) ...[
              if (index > 0)
                Container(height: 1, color: context.bull.outlineVariant),
              _ExitRow(
                row: exit,
                hidden: data.hidden,
                onTap: () => onDetails(exit.id),
              ),
            ],
          ],
        ),
      ],
    ];
  }
}

/// A quiet grey line, such as the note that the data shown was last observed.
class _ExitNote extends StatelessWidget {
  final String text;

  const _ExitNote(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      BullSpacing.md,
      BullSpacing.sm,
      BullSpacing.md,
      0,
    ),
    child: BullText(
      text,
      role: BullTextRole.label,
      color: context.bull.textMuted,
    ),
  );
}

class _ExitRow extends StatelessWidget {
  final ArkExitRowData row;
  final bool hidden;
  final VoidCallback onTap;

  const _ExitRow({
    required this.row,
    required this.hidden,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final status = arkExitDisplayStatusLabel(loc, row.status);
    final countLabel = loc.exitVtxoCount(row.vtxoCount);
    final amount = arkObservedSatsText(context, row.sats, hidden: hidden);
    final semantics = loc.arkExitRowSemantics(amount, status);
    final statusColor = switch (row.tone) {
      ArkExitTone.failed => context.bull.error,
      ArkExitTone.warning => context.bull.warning,
      ArkExitTone.neutral => context.bull.textMuted,
    };
    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        key: ValueKey('exit-row-${row.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BullText(amount, role: BullTextRole.subtitle),
                      BullText(
                        countLabel,
                        role: BullTextRole.caption,
                        color: context.bull.textMuted,
                      ),
                    ],
                  ),
                ),
                BullText(
                  status,
                  role: BullTextRole.caption,
                  color: statusColor,
                ),
                const Gap(BullSpacing.xs),
                BullIcon(BullIcons.chevronRight, color: context.bull.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ExitStatusBadge extends StatelessWidget {
  final String label;
  final ArkExitTone tone;

  const _ExitStatusBadge({required this.label, required this.tone});

  @override
  Widget build(BuildContext context) {
    final color = switch (tone) {
      ArkExitTone.failed => context.bull.error,
      ArkExitTone.warning => context.bull.warning,
      ArkExitTone.neutral => context.bull.textMuted,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: BullSpacing.xs,
          height: BullSpacing.xs,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        BullBadge(
          label: label,
          background: context.bull.transparent,
          foreground: color,
        ),
      ],
    );
  }
}

final class ArkExitRowData {
  final String id;
  final BigInt? sats;
  final ArkExitDisplayStatus status;
  final int vtxoCount;
  final ArkExitTone tone;

  const ArkExitRowData({
    required this.id,
    required this.sats,
    required this.status,
    required this.vtxoCount,
    required this.tone,
  });
}

enum ArkExitTone { neutral, warning, failed }

final class ArkExitDetailData {
  final String amount;
  final String status;
  final ArkExitTone tone;
  final String unavailable;
  final String? waiting;
  final String? stale;
  final ({String short, String full})? claimTxid;
  final List<ArkExitStep>? steps;

  const ArkExitDetailData({
    required this.amount,
    required this.status,
    required this.tone,
    required this.unavailable,
    required this.waiting,
    required this.stale,
    required this.claimTxid,
    required this.steps,
  });
}

/// How far along the observed steps are: done steps fill the bar, the
/// current one counts half. Green once every step is done.
class _StepProgress extends StatelessWidget {
  final List<ArkExitStep> steps;

  const _StepProgress({required this.steps});

  @override
  Widget build(BuildContext context) {
    final done = steps.where((s) => s.state == ArkExitStepState.done).length;
    final current = steps.any((s) => s.state == ArkExitStepState.current);
    final value = (done + (current ? 0.5 : 0)) / steps.length;
    final complete = done == steps.length;
    final radius = BorderRadius.circular(context.bullShapes.dot);
    return ExcludeSemantics(
      child: Container(
        height: 6,
        decoration: BoxDecoration(
          color: context.bull.surfaceContainer,
          borderRadius: radius,
        ),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: value.clamp(0, 1).toDouble(),
          heightFactor: 1,
          child: Container(
            decoration: BoxDecoration(
              color: complete ? context.bull.success : context.bull.primary,
              borderRadius: radius,
            ),
          ),
        ),
      ),
    );
  }
}
