import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions/transactions.dart'
    show OtherActivity, OtherActivityFlow, activityFiatQuote;
import 'package:transactions_pages/transactions_pages.dart';

import 'ark_foreground_host.dart';
import 'ark_home_observation.dart';
import 'domain/ark_exit_groups.dart';
import 'domain/ark_movement_direction.dart';
import 'public/ark_navigation.dart';
import 'views/ark_movement_details_view.dart';

/// Gives the app's Activity the Ark history of [host].
class ArkOtherActivity extends StatelessWidget {
  final ArkForegroundHost? host;
  final Widget Function(BuildContext context, List<OtherActivity> activity)
  builder;
  const ArkOtherActivity({
    super.key,
    required this.host,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    final host = this.host;
    if (host == null) return builder(context, const []);
    return ArkHomeObservation(
      host: host,
      builder: (context, snapshot) => builder(context, [
        if (snapshot != null)
          ...arkActivity(
            snapshot,
            onOpen: (context, movement) => _open(
              context,
              host,
              snapshot.account,
              movement,
              canceled: arkExitCanceled(snapshot, movement),
            ),
          ),
      ]),
    );
  }

  static void _open(
    BuildContext context,
    ArkForegroundHost host,
    ArkAccountId account,
    ArkMovement movement, {
    required bool canceled,
  }) {
    if (arkExitOf(movement) case final exit?) {
      ArkNavigation.exits(context, account, exit: exit);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ArkMovementDetailsView(
          movement: movement,
          canceled: canceled,
          onRefresh: () async {
            await host.refresh();
            final snapshot = await host.homeObservation();
            return snapshot?.shownMovements
                .where((m) => m.id == movement.id)
                .firstOrNull;
          },
        ),
      ),
    );
  }
}

/// The history of [snapshot] as rows of the app's Activity. Renewals stay in the Ark wallet's own list: the wallet makes them by itself and no funds change hands.
List<OtherActivity> arkActivity(
  ArkSnapshot snapshot, {
  required void Function(BuildContext context, ArkMovement movement) onOpen,
}) => [
  for (final movement in snapshot.shownMovements)
    if (movement.kind != ArkMovementKind.renewal && !movement.isUnfundedBoard)
      OtherActivity(
        id: 'ark:${movement.id}',
        at: movement.status == ArkMovementStatus.pending
            ? null
            : movement.createdAt,
        flow: _flow(movement),
        transactionId: movement.transactionId,
        row:
            (context, {required flow, required labels, required showDivider}) =>
                _ArkActivityRow(
                  movement: movement,
                  canceled: arkExitCanceled(snapshot, movement),
                  flow: flow,
                  labels: labels,
                  showDivider: showDivider,
                  onTap: () => onOpen(context, movement),
                ),
      ),
];

OtherActivityFlow _flow(ArkMovement movement) => switch (movement.kind) {
  ArkMovementKind.board ||
  ArkMovementKind.exit ||
  ArkMovementKind.expiryPayout => OtherActivityFlow.own,
  _ =>
    movement.displayDirection == ArkMovementDirection.incoming
        ? OtherActivityFlow.incoming
        : OtherActivityFlow.outgoing,
};

class _ArkActivityRow extends StatelessWidget {
  final ArkMovement movement;

  /// An exit whose VTXOs a payment used first.
  final bool canceled;
  final OtherActivityFlow flow;
  final List<Widget> labels;
  final bool showDivider;
  final VoidCallback onTap;
  const _ArkActivityRow({
    required this.movement,
    required this.canceled,
    required this.flow,
    required this.labels,
    required this.showDivider,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    final sats = movement.amount?.value.toInt();
    final at = movement.createdAt?.toLocal();
    return TransactionHistoryEntryRow(
      rowKey: ValueKey(movement.id),
      direction: switch (flow) {
        OtherActivityFlow.incoming => TransactionHistoryDirection.incoming,
        OtherActivityFlow.outgoing => TransactionHistoryDirection.outgoing,
        OtherActivityFlow.own => TransactionHistoryDirection.transfer,
      },
      title: switch (movement.kind) {
        ArkMovementKind.exit => TransactionHistoryTitle.text(l10n.exits),
        ArkMovementKind.expiryPayout => TransactionHistoryTitle.text(
          l10n.arkMovementExpiryPayout,
        ),
        ArkMovementKind.lightningReceive => const TransactionHistoryTitle.kind(
          TransactionHistoryTitleKind.lightningPayment,
        ),
        _ => TransactionHistoryTitle.kind(switch (flow) {
          OtherActivityFlow.incoming => TransactionHistoryTitleKind.received,
          OtherActivityFlow.outgoing => TransactionHistoryTitleKind.sent,
          OtherActivityFlow.own => TransactionHistoryTitleKind.transfer,
        }),
      },
      network: switch (movement.kind) {
        ArkMovementKind.board => TransactionHistoryNetwork.bitcoinToArk,
        _ when flow == OtherActivityFlow.own =>
          TransactionHistoryNetwork.arkToBitcoin,
        _ => TransactionHistoryNetwork.ark,
      },
      signedSats: sats,
      amountLabel: sats == null ? l10n.unavailable : null,
      fiat: sats == null ? null : activityFiatQuote(sats),
      labels: labels,
      status: switch (movement.status) {
        ArkMovementStatus.successful => TransactionHistoryEntryStatus.settled(
          TransactionHistoryState.completed,
          at,
        ),
        ArkMovementStatus.failed => TransactionHistoryEntryStatus.state(
          canceled
              ? TransactionHistoryState.canceled
              : TransactionHistoryState.failed,
        ),
        _ => const TransactionHistoryEntryStatus.state(
          TransactionHistoryState.pending,
        ),
      },
      time: at,
      walletScoped: false,
      amountDirection: null,
      highlightPendingIncoming: false,
      showFailedAmountSign: false,
      showDivider: showDivider,
      onTap: onTap,
    );
  }
}
