import 'package:bull_ui/bull_ui.dart';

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
    flat: true,
  );
}

/// The progress line painted below the balance hero during history sync.
class WalletHistorySyncIndicator extends StatelessWidget {
  const WalletHistorySyncIndicator({
    super.key,
    required this.isSyncing,
    required this.label,
  });

  final bool isSyncing;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: isSyncing ? label : null,
    child: BullFadingLinearProgress(trigger: isSyncing),
  );
}
