import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions_pages/transactions_pages.dart';

import 'ark_amount.dart';
import 'ark_exit_animation_policy.dart';
import 'domain/ark_exit_groups.dart';

/// Everything observed of an exit, as rows of the app's details table. What is not known has no row.
List<TransactionDetailsRowItem> arkExitFacts(
  BuildContext context, {
  required ArkSnapshot snapshot,
  required ArkExitGroup group,
  ArkExitFees? fees,
  int? delayBlocksLeft,
}) {
  final l10n = arkLocalizationsOf(context);
  final (:exit, :vtxos) = group;
  final ids = {for (final vtxo in vtxos) vtxo.id};
  final movements = snapshot.movements.where(
    (m) => m.kind == ArkMovementKind.exit && m.inputVtxoIds.any(ids.contains),
  );
  final started = movements.map((m) => m.createdAt).nonNulls;
  final completed = exit.status == ArkExitStatus.claimed
      ? movements.map((m) => m.completedAt).nonNulls
      : const <DateTime>[];
  final expiries = [
    for (final vtxo in snapshot.vtxos)
      if (ids.contains(vtxo.id)) vtxo.expiryHeight,
  ];
  final claim = snapshot.operations
      .where(
        (op) =>
            op.kind == ArkOperationKind.claim && op.actualIds.any(ids.contains),
      )
      .map((op) => op.claimRecovery)
      .nonNulls
      .firstOrNull;
  final underWay = exit.status == ArkExitStatus.pending;
  TransactionDetailsLabel label(String text) =>
      TransactionDetailsLabel.text(text);
  TransactionDetailsRowItem text(String name, String value) =>
      TransactionDetailsTextRow(label: label(name), value: value);
  TransactionDetailsRowItem amount(String name, Sats sats) =>
      TransactionDetailsAmountRow(
        label: label(name),
        amount: TransactionDetailsAmount.sats(sats.value.toInt()),
      );
  return [
    if (started.isNotEmpty)
      text(
        l10n.exitFactStarted,
        bullDateAndTime(
          context,
          started.reduce((a, b) => a.isBefore(b) ? a : b).toLocal(),
        ),
      ),
    if (completed.isNotEmpty)
      text(
        l10n.operationCompleted,
        bullDateAndTime(
          context,
          completed.reduce((a, b) => a.isAfter(b) ? a : b).toLocal(),
        ),
      ),
    TransactionDetailsLinkRow(
      label: label(l10n.vtxos),
      value: l10n.exitVtxoCount(vtxos.length),
      onTap: () => _list(context, l10n.vtxos, [
        for (final vtxo in vtxos)
          TransactionDetailsCopyRow(
            label: label(formatArkObservedSats(context, vtxo.amount)),
            value: vtxo.id,
            shorten: true,
          ),
      ]),
    ),
    if (exit.transactions.isNotEmpty)
      TransactionDetailsLinkRow(
        label: label(l10n.exitTransactions),
        value: l10n.exitNowTransactionsConfirmed(
          arkExitConfirmedTransactions(exit),
          exit.transactions.length,
        ),
        onTap: () => _list(context, l10n.exitTransactions, [
          for (final transaction in exit.transactions)
            TransactionDetailsIdentifierRow(
              label: label(switch (transaction.status) {
                ArkExitTransactionStatus.waiting =>
                  l10n.exitFactTransactionWaiting,
                ArkExitTransactionStatus.broadcast =>
                  l10n.exitFactTransactionBroadcast,
                ArkExitTransactionStatus.confirmed =>
                  l10n.exitFactTransactionConfirmed,
              }),
              value: transaction.txid,
              transactionId: true,
              onShare: () =>
                  shareTransactionIdentifier(context, transaction.txid),
            ),
        ]),
      ),
    if (exit.delayBlocks case final blocks?)
      text(l10n.exitStepDelay, l10n.exitFactBlocks(blocks)),
    if (exit.claimableHeight case final height?)
      text(l10n.exitFactClaimableBlock, '$height'),
    if (snapshot.tipHeight case final tip? when underWay && !snapshot.stale)
      text(l10n.exitFactCurrentBlock, '$tip'),
    if (expiries.isNotEmpty && underWay)
      text(
        l10n.exitFactExpiryBlock,
        '${expiries.reduce((a, b) => a < b ? a : b)}',
      ),
    if (fees != null && underWay) ...[
      if (fees.accepted.value > BigInt.zero)
        amount(l10n.exitFeesAccepted, fees.accepted),
      if (fees.paid.value > BigInt.zero) amount(l10n.exitFeesPaid, fees.paid),
    ],
    if (claim != null) ...[
      amount(l10n.exitClaimFee, claim.fee),
      if (exit.status == ArkExitStatus.claimed)
        amount(l10n.movementAmountReceived, claim.net),
      TransactionDetailsCopyRow(
        label: label(l10n.exitBitcoinAddress),
        value: claim.destination,
        shorten: true,
      ),
    ],
  ];
}

void _list(
  BuildContext context,
  String title,
  List<TransactionDetailsRowItem> rows,
) => BullBottomSheet.show<void>(
  context: context,
  child: Padding(
    padding: const EdgeInsets.all(BullSpacing.page),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullText(title, role: BullTextRole.title),
        const Gap(BullSpacing.sm),
        Flexible(
          child: SingleChildScrollView(
            child: TransactionDetailsRowsList(items: rows),
          ),
        ),
      ],
    ),
  ),
);
