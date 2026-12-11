import 'package:bull_ui/bull_ui.dart' show BullShimmerLine, BullSizes, Gap;
import 'package:material_ui/material_ui.dart';

import 'wallet_card.dart';

typedef WalletCardData = ({
  Color tagColor,
  String title,
  String description,
  int? balanceSat,
  bool isSyncing,
  WalletCardFiatBuilder? fiat,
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
    return Padding(
      padding:
          padding ??
          const EdgeInsets.fromLTRB(
            13,
            BullSizes.homeCardGap,
            13,
            BullSizes.homeCardGap,
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, row) in cards.indexed) ...[
            if (index > 0) const Gap(BullSizes.homeCardGap),
            _card(row, _onTap(index)),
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

  Widget _card(WalletCardData row, VoidCallback? onTap) =>
      switch (row.balanceSat) {
        final balance? => WalletCard(
          tagColor: row.tagColor,
          title: row.title,
          description: row.description,
          balanceSat: balance,
          isSyncing: row.isSyncing,
          fiat: row.fiat,
          onTap: onTap,
        ),
        null => ListTile(
          title: Text(row.title),
          // A wallet being synced has no readable balance yet; that is not a failure.
          subtitle: row.isSyncing
              ? const Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: BullShimmerLine(width: 120),
                )
              : Text(unavailableLabel),
          onTap: onTap,
        ),
      };
}
