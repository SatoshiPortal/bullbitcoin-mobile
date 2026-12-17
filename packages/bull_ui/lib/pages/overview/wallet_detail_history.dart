import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'wallet_detail_scaffold.dart';

/// History embedded in the selected wallet's scrollable body.
class WalletDetailHistory<T> extends StatelessWidget {
  const WalletDetailHistory({
    super.key,
    required this.itemsByDay,
    required this.itemBuilder,
    required this.loadingMessage,
    required this.pendingLabel,
    required this.todayLabel,
    required this.yesterdayLabel,
    required this.emptyMessage,
    required this.header,
    required this.errorMessage,
    this.flat = false,
  });

  final Map<int, List<T>>? itemsByDay;
  final Widget Function(BuildContext, T) itemBuilder;
  final String loadingMessage;
  final String pendingLabel;
  final String todayLabel;
  final String yesterdayLabel;
  final String emptyMessage;
  final Widget? header;
  final String? errorMessage;
  final bool flat;

  @override
  Widget build(BuildContext context) => BullTransactionsByDayList<T>(
    itemsByDay: itemsByDay,
    itemBuilder: itemBuilder,
    loadingMessage: loadingMessage,
    pendingLabel: pendingLabel,
    todayLabel: todayLabel,
    yesterdayLabel: yesterdayLabel,
    emptyMessage: emptyMessage,
    header: header,
    errorMessage: errorMessage,
    sliver: true,
    flat: flat,
  );
}

/// The progress line painted across the balance card during history sync.
class WalletHistorySyncIndicator extends StatelessWidget {
  const WalletHistorySyncIndicator({
    super.key,
    required this.isSyncing,
    this.fieldManual = false,
    this.label,
  });

  final bool isSyncing;
  final bool fieldManual;
  final String? label;

  @override
  Widget build(BuildContext context) {
    if (fieldManual) {
      if (!isSyncing) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          walletDetailInset,
          12,
          walletDetailInset,
          0,
        ),
        child: Semantics(
          label: label,
          child: const WalletDetailProgressTrack(),
        ),
      );
    }
    return BullFadingLinearProgress(
      trigger: isSyncing,
      height: 3,
      backgroundColor: Theme.of(context).colorScheme.secondary,
      foregroundColor: Theme.of(context).colorScheme.primary,
    );
  }
}

/// The Field Manual progress track. Callers supply the label or action.
class WalletDetailProgressTrack extends StatelessWidget {
  final double? value;

  const WalletDetailProgressTrack({super.key, this.value});

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return ProgressIndicatorTheme(
      data: const ProgressIndicatorThemeData(
        trackGap: 0,
        stopIndicatorRadius: 0,
        borderRadius: BorderRadius.zero,
      ),
      child: BullFadingLinearProgress(
        trigger: true,
        value: value,
        height: 6,
        backgroundColor: colors.surfaceContainerHighest,
        foregroundColor: Theme.of(context).brightness == Brightness.dark
            ? colors.primaryText
            : colors.primary,
      ),
    );
  }
}
