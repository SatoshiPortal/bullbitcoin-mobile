import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:bull_ui/bull_ui.dart' show BullSizes;
import 'package:overview_pages/overview_pages.dart'
    show WalletCard, WalletCardKind, WalletHomeTopSection;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show LiquidNetwork;

import '../presentation/overview_home_state.dart';
import 'wallet_card_fiat.dart';

/// Resolves the Home balance and live fiat display from display state.
WalletHomeTopSection overviewHomeHeader({
  required Widget actions,
  required int? totalSat,
  required bool isLoading,
  required bool? hideAmounts,
  required void Function(BuildContext, String) onCurrencyChanged,
}) => WalletHomeTopSection(
  actions: actions,
  totalSat: totalSat,
  isLoading: isLoading,
  hideAmounts: hideAmounts,
  fiat: totalSat == null
      ? null
      : HomeFiatBalance(
          balanceSat: totalSat,
          showBalanceLoading: isLoading,
          forceHideAmounts: hideAmounts ?? true,
          onCurrencyChanged: onCurrencyChanged,
          fieldManual: true,
        ),
);

/// Renders Ark's Home card with Overview's wallet-card presentation, in line
/// with the wallet cards above it.
Widget overviewArkCard(
  BuildContext context, {
  required String title,
  required String description,
  required int balanceSat,
  required bool isSyncing,
  required VoidCallback onTap,
}) => Padding(
  padding: const EdgeInsets.only(
    left: 13,
    right: 13,
    top: BullSizes.homeCardGap,
  ),
  child: WalletCard(
    kind: WalletCardKind.ark,
    title: title,
    description: description,
    balanceSat: balanceSat,
    fiat: walletCardFiat(balanceSat),
    isSyncing: isSyncing,
    onTap: onTap,
  ),
);

/// Adapts Overview's rows to the host's Liquid consolidation slot.
List<({String walletId, String walletName})> overviewConsolidationWallets(
  List<OverviewHomeRow> rows, {
  required String defaultLiquidLabel,
}) => [
  for (final row in rows)
    if (row.selection.key.network is LiquidNetwork)
      (
        walletId: row.selection.key.id,
        walletName: row.selection.isDefault
            ? defaultLiquidLabel
            : row.selection.label ?? row.origin,
      ),
];
