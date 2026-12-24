import 'package:bull_ui/bull_ui.dart';

import 'ark_exit_steps.dart'
    show ArkExitStep, ArkExitStepState, ArkExitSteps, ArkExitStepsCopy;

import 'package:material_ui/material_ui.dart'
    show SliverPadding, SliverToBoxAdapter;

final class ArkExitsData {
  final bool online;
  final bool empty;
  final bool available;
  final List<String> notes;
  final String? waiting;
  final List<ArkExitRowData> rows;

  const ArkExitsData({
    required this.online,
    required this.empty,
    required this.available,
    required this.notes,
    required this.waiting,
    required this.rows,
  });
}

final class ArkExitsCopy {
  final String startEmergencyExit;
  final String exits;
  final String exitListTitle;
  final String noEmergencyExits;
  final String noEmergencyExitsBody;
  final String emergencyOnlyTitle;
  final String emergencyOnlyBody;
  final String emergencySendInstead;
  final String exitServerOnline;
  final String exitServerOffline;
  final String exitSendOnChain;
  final String exitDone;
  final String claimTxid;
  final String copyLabel;
  final String copied;
  final ArkExitStepsCopy steps;

  const ArkExitsCopy({
    required this.startEmergencyExit,
    required this.exits,
    required this.exitListTitle,
    required this.noEmergencyExits,
    required this.noEmergencyExitsBody,
    required this.emergencyOnlyTitle,
    required this.emergencyOnlyBody,
    required this.emergencySendInstead,
    required this.exitServerOnline,
    required this.exitServerOffline,
    required this.exitSendOnChain,
    required this.exitDone,
    required this.claimTxid,
    required this.copyLabel,
    required this.copied,
    required this.steps,
  });
}

class ArkExitsPage extends StatelessWidget {
  final ArkExitsData data;
  final ArkExitsCopy copy;
  final ArkExitDetailData? detail;
  final VoidCallback onBack;
  final VoidCallback onNewExit;
  final VoidCallback? onSendOnChain;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onDetails;

  const ArkExitsPage({
    super.key,
    required this.data,
    required this.copy,
    required this.detail,
    required this.onBack,
    required this.onNewExit,
    required this.onSendOnChain,
    required this.onRefresh,
    required this.onDetails,
  });

  @override
  Widget build(BuildContext context) {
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
                  label: copy.startEmergencyExit,
                  uppercase: true,
                  onPressed: data.available ? onNewExit : null,
                )
              : BullButton.primary(
                  label: copy.exitDone,
                  uppercase: true,
                  onPressed: onBack,
                ),
        ),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: copy.exits, onBack: onBack),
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
                            ? _home(context)
                            : _details(context, exit),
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

  List<Widget> _details(BuildContext context, ArkExitDetailData detail) {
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
        ArkExitSteps(steps: steps, copy: copy.steps),
      if (detail.stale case final stale?) _ExitNote(stale),
      // The claim transaction is the one fact the steps can't show.
      if (detail.claimTxid case final txid?) ...[
        const Gap(BullSpacing.md),
        BullDetailsTable(
          framed: false,
          items: [
            BullDetailsTableItem(
              label: copy.claimTxid,
              displayWidget: BullTextLink(
                text: txid.short,
                semanticsLabel: '${copy.claimTxid}: ${txid.short}',
                textAlign: TextAlign.end,
                copyValue: txid.full,
                copiedMessage: copy.copied,
                onLongPressHint: copy.copyLabel,
                onTap: () => BullIdentifierSheet.show(
                  context,
                  title: copy.claimTxid,
                  value: txid.full,
                  copyLabel: copy.copyLabel,
                  copiedMessage: copy.copied,
                  splitTransactionId: true,
                ),
              ),
            ),
          ],
        ),
      ],
    ];
  }

  List<Widget> _home(BuildContext context) {
    final colors = context.bull;
    return [
      const Gap(BullSpacing.sm),
      Row(
        children: [
          BullStatusDot(
            tone: data.online ? BullStatusTone.success : BullStatusTone.error,
          ),
          const Gap(BullSpacing.xs),
          Expanded(
            child: BullText(
              data.online ? copy.exitServerOnline : copy.exitServerOffline,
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
          copy.emergencyOnlyTitle.toUpperCase(),
          role: BullTextRole.display,
        ),
      ),
      const Gap(BullSpacing.xs),
      BullText(
        copy.emergencyOnlyBody,
        role: BullTextRole.body,
        color: colors.textMuted,
      ),
      const Gap(BullSpacing.xxs),
      BullText(
        copy.emergencySendInstead,
        role: BullTextRole.body,
        color: colors.textMuted,
      ),
      if (onSendOnChain case final sendOnChain?) ...[
        const Gap(BullSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: BullButton.secondary(
            label: copy.exitSendOnChain,
            size: BullButtonSize.small,
            compact: true,
            onPressed: sendOnChain,
          ),
        ),
      ],
      for (final note in data.notes) _ExitNote(note),
      if (data.waiting case final message?) ...[
        const Gap(BullSpacing.sm),
        BullNotice(body: message, tone: BullNoticeTone.warning),
      ],
      const Gap(BullSpacing.lg),
      BullSectionHeader(title: copy.exitListTitle),
      const Gap(BullSpacing.xs),
      if (data.empty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: BullSpacing.lg),
          child: Column(
            children: [
              BullText(
                copy.noEmergencyExits,
                role: BullTextRole.body,
                fontWeight: FontWeight.w600,
                textAlign: TextAlign.center,
              ),
              const Gap(BullSpacing.xxs),
              BullText(
                copy.noEmergencyExitsBody,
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
              _ExitRow(row: exit, onTap: () => onDetails(exit.id)),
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
  final VoidCallback onTap;

  const _ExitRow({required this.row, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (row.tone) {
      ArkExitTone.failed => context.bull.error,
      ArkExitTone.warning => context.bull.warning,
      ArkExitTone.neutral => context.bull.textMuted,
    };
    return Semantics(
      button: true,
      label: row.semantics,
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
                      BullText(row.amount, role: BullTextRole.subtitle),
                      BullText(
                        row.countLabel,
                        role: BullTextRole.caption,
                        color: context.bull.textMuted,
                      ),
                    ],
                  ),
                ),
                BullText(
                  row.status,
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
  final String amount;
  final String status;
  final String semantics;
  final String countLabel;
  final ArkExitTone tone;

  const ArkExitRowData({
    required this.id,
    required this.amount,
    required this.status,
    required this.semantics,
    required this.countLabel,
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
