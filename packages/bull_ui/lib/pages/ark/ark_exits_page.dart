import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages/ark/ark_exit_steps.dart';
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
            BullSpacing.md,
            BullSpacing.xs,
            BullSpacing.md,
            BullSpacing.lg,
          ),
          child: detail == null
              ? BullButton.big(
                  label: copy.startEmergencyExit,
                  onPressed: onNewExit,
                  disabled: !data.available,
                  bgColor: context.bull.primary,
                  textColor: context.bull.onPrimary,
                )
              : BullButton.big(
                  label: copy.exitDone,
                  onPressed: onBack,
                  bgColor: context.bull.inverseSurface,
                  textColor: context.bull.surface,
                ),
        ),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: BullSpacing.md),
              child: BullTopBar(
                title: copy.exits,
                titleWidget: Semantics(
                  header: true,
                  child: BullText(copy.exits, role: BullTextRole.title),
                ),
                onBack: onBack,
              ),
            ),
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
                      BullSpacing.md,
                      BullSpacing.zero,
                      BullSpacing.md,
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
          BullInfoCard(
            description: waiting,
            tagColor: colors.tertiary,
            bgColor: colors.warningContainer,
          ),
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
        // The app's error card, as on its exchange screens.
        BullInfoCard(
          description: detail.unavailable,
          tagColor: context.bull.error,
          bgColor: context.bull.errorContainer,
        )
      else
        ArkExitSteps(steps: steps, copy: copy.steps),
      if (detail.stale case final stale?) _ExitNote(stale),
      // The claim transaction is the one fact the steps can't show.
      if (detail.claimTxid case final txid?) ...[
        const Gap(BullSpacing.md),
        BullDetailsTable(
          items: [
            BullDetailsTableItem(
              label: copy.claimTxid,
              displayValue: txid.full,
              copyValue: txid.full,
              copiedMessage: copy.copied,
              displayWidget: BullText(
                txid.short,
                role: BullTextRole.body,
                fontWeight: FontWeight.w500,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ],
    ];
  }

  List<Widget> _home(BuildContext context) {
    return [
      _EmergencyOnlyCard(copy: copy),
      const Gap(BullSpacing.sm),
      _ServerStatusBanner(
        online: data.online,
        status: data.online ? copy.exitServerOnline : copy.exitServerOffline,
        sendLabel: copy.exitSendOnChain,
        onSendOnChain: onSendOnChain,
      ),
      for (final note in data.notes) _ExitNote(note),
      if (data.waiting case final message?) ...[
        const Gap(BullSpacing.sm),
        BullInfoCard(
          description: message,
          tagColor: context.bull.tertiary,
          bgColor: context.bull.warningContainer,
        ),
      ],
      const Gap(BullSpacing.lg),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: BullSpacing.md),
        child: Semantics(
          header: true,
          child: BullText(
            copy.exitListTitle,
            role: BullTextRole.label,
            fontWeight: FontWeight.w600,
            color: context.bull.textMuted,
          ),
        ),
      ),
      const Gap(BullSpacing.xs),
      // Offline or out of date, the list is what was last observed: it is
      // shown as it was, with the note above, never replaced by an error.
      // "No exits" only when that is what was observed: a summary that saw an
      // exit without its rows shows neither an empty state nor an error.
      if (data.empty)
        _ExitStateCard(
          icon: BullIcons.arrowUpward,
          iconColor: context.bull.textMuted,
          title: copy.noEmergencyExits,
          body: copy.noEmergencyExitsBody,
        ),
      if (data.rows.isNotEmpty) ...[
        Container(
          decoration: BoxDecoration(
            color: context.bull.surface,
            borderRadius: BorderRadius.circular(context.bullShapes.card),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, exit) in data.rows.indexed) ...[
                if (index > 0)
                  Container(height: 1, color: context.bull.outlineVariant),
                _ExitRow(row: exit, onTap: () => onDetails(exit.id)),
              ],
            ],
          ),
        ),
      ],
    ];
  }
}

class _EmergencyOnlyCard extends StatelessWidget {
  final ArkExitsCopy copy;

  const _EmergencyOnlyCard({required this.copy});

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Container(
      padding: const EdgeInsets.all(BullSpacing.md),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.errorContainer,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: BullIcon(
                BullIcons.warningAmber,
                size: 18,
                color: colors.primary,
              ),
            ),
          ),
          const Gap(BullSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: BullText(
                    copy.emergencyOnlyTitle,
                    role: BullTextRole.body,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Gap(BullSpacing.xxs),
                BullText(
                  copy.emergencyOnlyBody,
                  role: BullTextRole.label,
                  color: colors.textMuted,
                ),
                const Gap(BullSpacing.xxs),
                BullText(
                  copy.emergencySendInstead,
                  role: BullTextRole.label,
                  color: colors.textMuted,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether the Ark server answers, and the normal way out while it does:
/// sending the Ark balance to an on-chain address.
class _ServerStatusBanner extends StatelessWidget {
  final bool online;
  final String status;
  final String sendLabel;
  final VoidCallback? onSendOnChain;

  const _ServerStatusBanner({
    required this.online,
    required this.status,
    required this.sendLabel,
    required this.onSendOnChain,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final send = onSendOnChain;
    final tone = online ? colors.success : colors.error;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: BullSpacing.md,
        vertical: BullSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
          ),
          const Gap(BullSpacing.xs),
          Expanded(
            child: BullText(
              status,
              role: BullTextRole.body,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (send != null) ...[
            const Gap(BullSpacing.sm),
            BullButton.small(
              label: sendLabel,
              onPressed: send,
              bgColor: colors.inverseSurface,
              textColor: colors.surface,
              textStyle: context.bullType.label.copyWith(
                fontWeight: FontWeight.w600,
              ),
              compact: true,
              height: BullSpacing.xxl,
            ),
          ],
        ],
      ),
    );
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

class _ExitStateCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String body;

  const _ExitStateCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(BullSpacing.lg),
      decoration: BoxDecoration(
        color: context.bull.surface,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
      ),
      child: Column(
        children: [
          BullIcon(icon, color: iconColor),
          const Gap(BullSpacing.sm),
          BullText(
            title,
            role: BullTextRole.body,
            fontWeight: FontWeight.w600,
            textAlign: TextAlign.center,
          ),
          const Gap(BullSpacing.xxs),
          BullText(
            body,
            role: BullTextRole.label,
            color: context.bull.textMuted,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _ExitRow extends StatelessWidget {
  final ArkExitRowData row;
  final VoidCallback onTap;

  const _ExitRow({required this.row, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: row.semantics,
      excludeSemantics: true,
      onTap: onTap,
      // A row of the one exits card, as the VTXO list draws its rows: no
      // box of its own.
      child: GestureDetector(
        key: ValueKey('exit-row-${row.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.md,
              BullSpacing.sm,
              BullSpacing.sm,
              BullSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BullText(row.amount, role: BullTextRole.subtitle),
                      // How many VTXOs this exit took, one or several.
                      BullText(
                        row.countLabel,
                        role: BullTextRole.caption,
                        color: context.bull.textMuted,
                      ),
                    ],
                  ),
                ),
                _ExitStatusBadge(label: row.status, tone: row.tone),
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
