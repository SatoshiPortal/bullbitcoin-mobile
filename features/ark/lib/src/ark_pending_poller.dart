import 'package:ark/ark.dart';
import 'package:flutter/widgets.dart';
import 'package:transactions/transactions.dart' show SettlementSyncPoller;

/// Whether [snapshot] has a payment or a Lightning request that only a sync can settle. Booked refreshes and boards are left out: they wait for hours or blocks, not for this screen.
bool arkAwaitsPayment(ArkSnapshot? snapshot) =>
    snapshot != null &&
    ((snapshot.pendingLightningCount ?? 0) > 0 ||
        snapshot.operations.any(
          (operation) =>
              operation.kind == ArkOperationKind.payment &&
              arkPaymentUnsettled(operation.status),
        ));

bool arkPaymentUnsettled(ArkOperationStatus status) => switch (status) {
  ArkOperationStatus.prepared ||
  ArkOperationStatus.admitted ||
  ArkOperationStatus.pending ||
  ArkOperationStatus.outcomeUnknown => true,
  ArkOperationStatus.succeeded ||
  ArkOperationStatus.failed ||
  ArkOperationStatus.conflicted => false,
};

/// The app's settlement poller for an Ark screen that shows something unsettled, at the pace of a Liquid settlement.
class ArkPendingPoller extends StatelessWidget {
  final ArkAccountId? account;
  final bool active;
  final Future<void> Function() poll;
  final Widget child;
  const ArkPendingPoller({
    super.key,
    required this.account,
    required this.active,
    required this.poll,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => SettlementSyncPoller(
    walletId: account?.canonical,
    active: active,
    isLiquid: true,
    poll: (_, {required isActive}) => poll(),
    child: child,
  );
}
