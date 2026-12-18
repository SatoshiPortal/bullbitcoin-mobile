import 'package:bull_ui/bull_ui.dart'
    show BullSpacing, BullThemeX, BullWalletBadgeKind;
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

  const WalletCardList({
    super.key,
    this.padding,
    required this.rows,
    this.silent,
    this.onSelectWallet,
    this.onOpenSilent,
    required this.unavailableLabel,
  });

  @override
  Widget build(BuildContext context) {
    final cards = [...rows, ?silent];
    if (cards.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding ?? const EdgeInsets.only(top: BullSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(
            height: 1,
            thickness: 1,
            indent: BullSpacing.page,
            endIndent: BullSpacing.page,
            color: context.bull.border,
          ),
          for (final (index, row) in cards.indexed)
            WalletCard(
              kind: row.kind,
              title: row.title,
              description: row.description,
              balanceSat: row.balanceSat,
              unavailableLabel: unavailableLabel,
              isSyncing: row.isSyncing,
              onTap: _onTap(index),
            ),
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
