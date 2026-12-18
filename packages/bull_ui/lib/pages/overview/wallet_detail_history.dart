import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Theme;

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
  );
}

/// The progress line painted across the balance card during history sync.
class WalletHistorySyncIndicator extends StatelessWidget {
  const WalletHistorySyncIndicator({super.key, required this.isSyncing});

  final bool isSyncing;

  @override
  Widget build(BuildContext context) => BullFadingLinearProgress(
    trigger: isSyncing,
    height: 3,
    backgroundColor: Theme.of(context).colorScheme.secondary,
    foregroundColor: Theme.of(context).colorScheme.primary,
  );
}
