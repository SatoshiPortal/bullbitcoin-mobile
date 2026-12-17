import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:intl/intl.dart';

import 'presentation/ark_l10n.dart';
import 'presentation/ark_movement_l10n.dart';
import 'ark_amount.dart';
import 'views/ark_movement_details_view.dart';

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
      final magnitude = formatArkObservedSats(context, movement.amount);
      final sign =
          !arkAmountsVisible(context) ||
              movement.amount == null ||
              movement.amount?.value == BigInt.zero ||
              movement.status != ArkMovementStatus.successful
          ? BullAmountSign.none
          : switch (movement.direction) {
              ArkMovementDirection.incoming => BullAmountSign.credit,
              ArkMovementDirection.outgoing => BullAmountSign.debit,
              ArkMovementDirection.unknown => switch (movement.kind) {
                ArkMovementKind.board ||
                ArkMovementKind.lightningReceive => BullAmountSign.credit,
                ArkMovementKind.exit => BullAmountSign.debit,
                _ => BullAmountSign.none,
              },
            };
      final amount = bullSignedAmount(magnitude, sign);
      final kind = movement.kind.toTranslated(context);
      final status = movement.status.toTranslated(context);
      final time = movement.createdAt;
      final display = switch (movement.status) {
        ArkMovementStatus.failed || ArkMovementStatus.pending => status,
        _ =>
          time == null
              ? status
              : DateFormat.jm(bullDateLocale(context)).format(time.toLocal()),
      };
      groups
          .putIfAbsent(_day(context, movement.createdAt), () => [])
          .add(
            ArkActivityRowData(
              index: index,
              amount: amount,
              kind: kind,
              status: display,
              semantics: '$amount, $kind, $status',
              failed: movement.status == ArkMovementStatus.failed,
              credit: sign == BullAmountSign.credit,
            ),
          );
    }
    return ArkActivityPage(
      data: ArkActivityData(
        groups: [
          for (final group in groups.entries)
            ArkActivityGroupData(label: group.key, rows: group.value),
        ],
      ),
      copy: ArkActivityCopy(
        empty: l10n.walletActivityEmptyTitle,
        hint: l10n.walletActivityShowDetails,
      ),
      onOpen: (index) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ArkMovementDetailsView(movement: movements[index]),
        ),
      ),
    );
  }
}
