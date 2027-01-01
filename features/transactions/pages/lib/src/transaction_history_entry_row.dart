import '../generated/l10n/transactions_localizations.dart';

import 'package:bull_ui/bull_ui.dart';

import 'transaction_history_page.dart';

/// The network or rail a history row travelled over.
enum TransactionHistoryNetwork {
  bitcoin,
  liquid,
  lightning,
  liquidToBitcoin,
  bitcoinToLiquid,
  ark,
  bitcoinToArk,
  arkToBitcoin,
  exchange;

  String label(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return switch (this) {
      bitcoin => loc.transactionNetworkBitcoin,
      liquid => loc.transactionNetworkLiquid,
      lightning => loc.transactionNetworkLightning,
      liquidToBitcoin => loc.transactionSwapLiquidToBitcoin,
      bitcoinToLiquid => loc.transactionSwapBitcoinToLiquid,
      ark => loc.transactionNetworkArk,
      bitcoinToArk => loc.transactionBitcoinToArk,
      arkToBitcoin => loc.transactionArkToBitcoin,
      exchange => loc.activityExchangeRail,
    };
  }
}

/// The fixed headings a history row can carry.
enum TransactionHistoryTitleKind {
  received,
  sent,
  transfer,
  lightningPayment,
  boughtBitcoin,
  soldBitcoin;

  String label(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return switch (this) {
      received => loc.txDetailsReceived,
      sent => loc.txDetailsSent,
      transfer => loc.transactionFilterTransfer,
      lightningPayment => loc.txDetailsLightningPayment,
      boughtBitcoin => loc.txDetailsBoughtBitcoin,
      soldBitcoin => loc.txDetailsSoldBitcoin,
    };
  }
}

/// A row heading: one of the fixed headings, or the name an exchange order
/// type carries when it has no fixed heading.
sealed class TransactionHistoryTitle {
  const TransactionHistoryTitle();

  const factory TransactionHistoryTitle.kind(TransactionHistoryTitleKind kind) =
      _KnownTitle;

  const factory TransactionHistoryTitle.text(String text) = _TextTitle;

  String resolve(BuildContext context);
}

final class _KnownTitle extends TransactionHistoryTitle {
  final TransactionHistoryTitleKind kind;

  const _KnownTitle(this.kind);

  @override
  String resolve(BuildContext context) => kind.label(context);
}

final class _TextTitle extends TransactionHistoryTitle {
  final String text;

  const _TextTitle(this.text);

  @override
  String resolve(BuildContext context) => text;
}

/// How far a transaction, swap or order has progressed.
enum TransactionHistoryState {
  confirmed,
  completed,
  refunded,
  canceled,
  failed,
  inProgress,
  pending;

  String label(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return switch (this) {
      confirmed => loc.coreWalletTransactionStatusConfirmed,
      completed => loc.coreSwapsStatusCompleted,
      refunded => loc.coreSwapsStatusRefunded,
      canceled => loc.coreSwapsStatusCanceled,
      failed => loc.coreSwapsStatusFailed,
      inProgress => loc.transactionStatusInProgress,
      pending => loc.transactionStatusPending,
    };
  }
}

/// The status line of a history row.
sealed class TransactionHistoryEntryStatus {
  const TransactionHistoryEntryStatus();

  /// A settled item: the visible text is how long ago it settled and the
  /// state is announced by assistive technology.
  const factory TransactionHistoryEntryStatus.settled(
    TransactionHistoryState state,
    DateTime? settledAt,
  ) = _SettledStatus;

  /// A state shown as its own text.
  const factory TransactionHistoryEntryStatus.state(
    TransactionHistoryState state,
  ) = _StateStatus;

  /// The status an exchange order carries, named by the exchange.
  const factory TransactionHistoryEntryStatus.order(
    String label, {
    required bool failed,
  }) = _OrderStatus;

  TransactionHistoryStatusData resolve(BuildContext context);
}

final class _SettledStatus extends TransactionHistoryEntryStatus {
  final TransactionHistoryState state;
  final DateTime? settledAt;

  const _SettledStatus(this.state, this.settledAt);

  @override
  TransactionHistoryStatusData resolve(BuildContext context) {
    final at = settledAt;
    return TransactionHistoryStatusData(
      at == null ? '' : bullTimeAgo(context, at),
      stateLabel: state.label(context),
    );
  }
}

final class _StateStatus extends TransactionHistoryEntryStatus {
  final TransactionHistoryState state;

  const _StateStatus(this.state);

  @override
  TransactionHistoryStatusData resolve(BuildContext context) =>
      TransactionHistoryStatusData(
        state.label(context),
        isFailed: state == TransactionHistoryState.failed,
      );
}

final class _OrderStatus extends TransactionHistoryEntryStatus {
  final String label;
  final bool failed;

  const _OrderStatus(this.label, {required this.failed});

  @override
  TransactionHistoryStatusData resolve(BuildContext context) =>
      TransactionHistoryStatusData(label, isFailed: failed);
}

/// A history row described by raw values: the page words its heading, rail,
/// status and time.
class TransactionHistoryEntryRow extends StatelessWidget {
  final Key rowKey;
  final TransactionHistoryDirection direction;
  final TransactionHistoryTitle title;
  final TransactionHistoryNetwork network;
  final int? signedSats;
  final String? amountLabel;
  final TransactionHistoryFiatBuilder? fiat;
  final List<Widget> labels;
  final TransactionHistoryEntryStatus status;

  /// When the item is placed on the timeline: the time of day shown while the
  /// status only names the state. Null while it has none.
  final DateTime? time;

  /// The row sits in one wallet's list, so it shows its own date and time
  /// rather than the rail.
  final bool walletScoped;
  final TransactionHistoryDirection? amountDirection;
  final bool highlightPendingIncoming;
  final bool showFailedAmountSign;
  final bool showDivider;
  final VoidCallback onTap;

  const TransactionHistoryEntryRow({
    super.key,
    required this.rowKey,
    required this.direction,
    required this.title,
    required this.network,
    required this.signedSats,
    required this.amountLabel,
    this.fiat,
    required this.labels,
    required this.status,
    required this.time,
    required this.walletScoped,
    required this.amountDirection,
    required this.highlightPendingIncoming,
    required this.showFailedAmountSign,
    required this.showDivider,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final resolved = status.resolve(context);
    final data = TransactionHistoryRowData(
      key: rowKey,
      direction: direction,
      networkLabel: '',
      signedSats: signedSats,
      amountLabel: amountLabel,
      fiat: fiat,
      labels: labels,
      status: resolved,
      onTap: onTap,
    );
    final heading = title.resolve(context);
    if (walletScoped) {
      return TransactionHistoryRow(
        data,
        key: rowKey,
        title: heading,
        subtitle: _walletSubtitle(context),
        amountDirection: amountDirection,
        highlightPendingIncoming: highlightPendingIncoming,
        showFailedAmountSign: showFailedAmountSign,
        showDivider: showDivider,
      );
    }
    final at = time;
    final detail =
        at != null && resolved.stateLabel != null && !resolved.isFailed
        ? bullTimeOfDay(context, at)
        : resolved.label.isEmpty
        ? resolved.stateLabel ??
              TransactionsLocalizations.of(context).transactionListPending
        : resolved.label;
    return TransactionHistoryRow(
      data,
      key: rowKey,
      title: heading,
      subtitle: '${network.label(context)} · $detail',
      amountDirection: amountDirection,
      highlightPendingIncoming: highlightPendingIncoming,
      showFailedAmountSign: showFailedAmountSign,
      showDivider: showDivider,
    );
  }

  String? _walletSubtitle(BuildContext context) {
    final at = time;
    if (at == null) return null;
    final now = DateTime.now();
    final date = DateTime(at.year, at.month, at.day);
    final recent =
        date == DateTime(now.year, now.month, now.day) ||
        date == DateTime(now.year, now.month, now.day - 1);
    return recent ? bullTimeOfDay(context, at) : bullDateAndTime(context, at);
  }
}
