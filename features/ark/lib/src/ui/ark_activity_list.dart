import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:intl/intl.dart';

import '../presentation/ark_l10n.dart';
import '../presentation/ark_movement_l10n.dart';
import 'ark_amount.dart';
import 'ark_movement_details_screen.dart';

/// Observed Ark movements, laid out like the app's wallet transactions and
/// grouped by day: Today, Yesterday, then dates. An unsettled movement stays
/// on its day and says "Pending" on its row.
///
/// Observations carry no history-completeness evidence: an empty list renders
/// "nothing observed yet", never a claim that the account has no history.
class ArkActivityList extends StatelessWidget {
  final List<ArkMovement> movements;

  ArkActivityList({super.key, required List<ArkMovement> movements})
    // A Board left before funding moved nothing, so it is not activity.
    : movements = movements.where((m) => !m.isUnfundedBoard).toList();

  static String _day(BuildContext context, DateTime? time) {
    final l10n = context.loc;
    if (time == null) return l10n.walletActivityDateUnknown;
    final local = time.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (day == today) return l10n.activityToday;
    if (day == today.subtract(const Duration(days: 1))) {
      return l10n.activityYesterday;
    }
    final locale = Localizations.localeOf(context).toString();
    return day.year == now.year
        ? DateFormat.MMMMd(locale).format(day)
        : DateFormat.yMMMMd(locale).format(day);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.loc;
    final groups = <String, List<ArkActivityRowData>>{};
    for (final (index, movement) in movements.indexed) {
      final amount = formatArkObservedSats(context, movement.amount);
      final kind = movement.kind.toTranslated(context);
      final status = movement.status.toTranslated(context);
      final time = movement.createdAt;
      final tone = switch (movement.status) {
        ArkMovementStatus.successful when time != null =>
          ArkActivityTone.settled,
        ArkMovementStatus.failed => ArkActivityTone.failed,
        _ => ArkActivityTone.neutral,
      };
      final display = switch (movement.status) {
        ArkMovementStatus.failed || ArkMovementStatus.pending => status,
        _ => time == null ? status : bullTimeAgo(context, time),
      };
      groups
          .putIfAbsent(_day(context, movement.createdAt), () => [])
          .add(
            ArkActivityRowData(
              index: index,
              amount: amount,
              kind: movement.kind == ArkMovementKind.payment ? null : kind,
              status: display,
              semantics: '$amount, $kind, $status',
              icon: arkMovementIcon(movement.kind),
              tone: tone,
            ),
          );
    }
    return ArkActivityView(
      data: ArkActivityData(
        groups: [
          for (final group in groups.entries)
            ArkActivityGroupData(label: group.key, rows: group.value),
        ],
      ),
      copy: ArkActivityCopy(
        empty: l10n.walletActivityEmptyTitle,
        hint: l10n.walletActivityShowDetails,
        badge: l10n.title,
      ),
      onOpen: (index) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ArkMovementDetailsScreen(movement: movements[index]),
        ),
      ),
    );
  }
}

/// Payments merge sends and received Ark payments: their direction is unknown.
IconData arkMovementIcon(ArkMovementKind kind) => switch (kind) {
  ArkMovementKind.board ||
  ArkMovementKind.lightningReceive => BullIcons.arrowDownward,
  ArkMovementKind.exit => BullIcons.arrowUpward,
  ArkMovementKind.payment => BullIcons.swapHoriz,
  ArkMovementKind.renewal => BullIcons.sync,
  ArkMovementKind.unknown => BullIcons.history,
};
