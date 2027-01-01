import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';

import 'ark_amount.dart';
import 'domain/ark_exit_groups.dart';
import 'domain/ark_movement_direction.dart';
import 'views/ark_movement_details_view.dart';

/// Observed Ark movements, laid out like the app's wallet transactions and
/// grouped by day: Today, Yesterday, then dates. An unsettled movement stays
/// on its day and says "Pending" on its row.
///
/// Observations carry no history-completeness evidence: an empty list renders
/// "nothing observed yet", never a claim that the account has no history.
class ArkActivityList extends StatelessWidget {
  final List<ArkMovement> movements;

  /// Refreshes Ark and returns the movement with this id as it is now.
  final Future<ArkMovement?> Function(String id)? onRefresh;

  /// Whether a failed exit ended because its VTXOs were spent first.
  final bool Function(ArkMovement movement)? isCanceled;

  /// Opens an emergency exit, by its id in [arkExitGroups].
  final void Function(String exit)? onOpenExit;

  ArkActivityList({
    super.key,
    required List<ArkMovement> movements,
    this.onRefresh,
    this.isCanceled,
    this.onOpenExit,
  })
    // A Board left before funding moved nothing, so it is not activity.
    : movements = movements.where((m) => !m.isUnfundedBoard).toList();

  @override
  Widget build(BuildContext context) {
    return ArkActivityPage(
      data: ArkActivityData(
        hidden: !arkAmountsVisible(context),
        rows: [
          for (final (index, movement) in movements.indexed)
            ArkActivityRowData(
              index: index,
              sats: movement.amount?.value,
              direction: switch (movement.displayDirection) {
                ArkMovementDirection.incoming => ArkMovementFlow.incoming,
                ArkMovementDirection.outgoing => ArkMovementFlow.outgoing,
                ArkMovementDirection.unknown => ArkMovementFlow.unknown,
              },
              kind: switch (movement.kind) {
                ArkMovementKind.board => ArkMovementDisplayKind.board,
                ArkMovementKind.payment => ArkMovementDisplayKind.payment,
                ArkMovementKind.renewal => ArkMovementDisplayKind.renewal,
                ArkMovementKind.exit => ArkMovementDisplayKind.exit,
                ArkMovementKind.lightningReceive =>
                  ArkMovementDisplayKind.lightningReceive,
                ArkMovementKind.expiryPayout =>
                  ArkMovementDisplayKind.expiryPayout,
                ArkMovementKind.unknown => ArkMovementDisplayKind.unknown,
              },
              status: switch (movement.status) {
                ArkMovementStatus.pending => ArkMovementDisplayStatus.pending,
                ArkMovementStatus.successful =>
                  ArkMovementDisplayStatus.successful,
                ArkMovementStatus.failed
                    when isCanceled?.call(movement) ?? false =>
                  ArkMovementDisplayStatus.canceled,
                ArkMovementStatus.failed => ArkMovementDisplayStatus.failed,
                ArkMovementStatus.unknown => ArkMovementDisplayStatus.unknown,
              },
              createdAt: movement.createdAt,
            ),
        ],
      ),
      onOpen: (index) {
        final exit = arkExitOf(movements[index]);
        final openExit = onOpenExit;
        if (exit != null && openExit != null) return openExit(exit);
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ArkMovementDetailsView(
              movement: movements[index],
              canceled: isCanceled?.call(movements[index]) ?? false,
              onRefresh: switch (onRefresh) {
                final refresh? => () => refresh(movements[index].id),
                null => null,
              },
            ),
          ),
        );
      },
    );
  }
}
