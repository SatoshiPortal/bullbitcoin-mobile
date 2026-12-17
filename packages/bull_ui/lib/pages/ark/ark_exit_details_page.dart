import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons, SliverToBoxAdapter;

/// The facts surface for an observed exit, separate from its animated status.
class ArkExitDetailsPage extends StatelessWidget {
  final String title;
  final Widget? amount;
  final List<Widget> rows;
  final String? explanation;
  final bool failed;
  final Widget? steps;
  final String doneLabel;
  final String? statusLabel;
  final VoidCallback? onStatus;
  final VoidCallback onBack;
  final String refreshLabel;
  final Future<void> Function()? onRefresh;
  final GlobalKey<BullRefreshIndicatorState>? refreshKey;

  const ArkExitDetailsPage({
    super.key,
    required this.title,
    required this.amount,
    required this.rows,
    required this.explanation,
    required this.failed,
    required this.steps,
    required this.doneLabel,
    this.statusLabel,
    this.onStatus,
    required this.onBack,
    required this.refreshLabel,
    required this.onRefresh,
    this.refreshKey,
  });

  @override
  Widget build(BuildContext context) {
    final refresh = onRefresh;
    final paddedAmount = switch (amount) {
      final hero? => Padding(
        padding: const EdgeInsets.only(bottom: BullSpacing.lg),
        child: hero,
      ),
      null => null,
    };
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullDetailsTable(framed: false, items: rows),
        if (explanation case final text?) ...[
          const Gap(BullSpacing.md),
          BullNotice(
            body: text,
            tone: failed ? BullNoticeTone.error : BullNoticeTone.warning,
            tinted: true,
          ),
        ],
        if (steps case final content?) ...[const Gap(BullSpacing.md), content],
      ],
    );
    final key = refreshKey;
    return BullPageShell(
      title: title,
      onBack: onBack,
      onAction: refresh == null
          ? null
          : () => key?.currentState?.requestRefresh(),
      actionIcon: refresh == null ? null : Icons.refresh,
      actionTooltip: refresh == null ? null : refreshLabel,
      scrollable: refresh == null,
      applyHorizontalPadding: refresh == null,
      body: refresh == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [?paddedAmount, details],
            )
          : BullPullableBody(
              indicatorKey: key,
              onRefresh: refresh,
              slowPlane: switch (paddedAmount) {
                final hero? => Padding(
                  padding: const EdgeInsets.fromLTRB(
                    BullSpacing.page,
                    BullSpacing.xs,
                    BullSpacing.page,
                    0,
                  ),
                  child: hero,
                ),
                null => null,
              },
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      BullSpacing.page,
                      amount == null ? BullSpacing.xs : 0,
                      BullSpacing.page,
                      BullSpacing.xs,
                    ),
                    child: details,
                  ),
                ),
              ],
            ),
      footer: BullActionStack(
        primary: BullStackAction(label: doneLabel, onPressed: onBack),
        secondary: [
          if (statusLabel case final label?)
            BullStackAction(label: label, onPressed: onStatus),
        ],
      ),
    );
  }
}
