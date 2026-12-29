import 'package:bull_ui/bull_ui.dart' show BullSizes, BullWalletBadgeKind, Gap;
import 'package:material_ui/material_ui.dart';

import 'wallet_card.dart';

typedef WalletCardData = ({
  BullWalletBadgeKind kind,
  String title,
  String? description,
  int? balanceSat,
  bool isSyncing,
});

class WalletCardList extends StatelessWidget {
  final EdgeInsetsGeometry? padding;
  final List<WalletCardData> rows;
  final WalletCardData? silent;
  final ValueChanged<int>? onSelectWallet;
  final VoidCallback? onOpenSilent;
  final String unavailableLabel;

  /// Supplies each card's fiat line from its balance; null shows none.
  final WalletCardFiatBuilder Function(int balanceSat)? fiat;

  const WalletCardList({
    super.key,
    this.padding,
    required this.rows,
    this.silent,
    this.onSelectWallet,
    this.onOpenSilent,
    required this.unavailableLabel,
    this.fiat,
  });

  @override
  Widget build(BuildContext context) {
    final cards = [...rows, ?silent];
    if (cards.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding:
          padding ??
          const EdgeInsets.only(
            left: 13,
            right: 13,
            top: BullSizes.homeCardGap,
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, row) in cards.indexed) ...[
            if (index > 0) const Gap(BullSizes.homeCardGap),
            WalletCard(
              kind: row.kind,
              title: row.title,
              description: row.description,
              balanceSat: row.balanceSat,
              unavailableLabel: unavailableLabel,
              isSyncing: row.isSyncing,
              fiat: switch ((fiat, row.balanceSat)) {
                (final builder?, final balance?) => builder(balance),
                _ => null,
              },
              onTap: _onTap(index),
            ),
          ],
        ],
      ),
    );
  }

  VoidCallback? _onTap(int index) {
    if (index == rows.length) return onOpenSilent;
    final select = onSelectWallet;
    return select == null ? null : () => select(index);
  }
}
