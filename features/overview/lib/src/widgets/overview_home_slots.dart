import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:overview_pages/overview_pages.dart'
    show WalletCard, WalletCardKind, WalletHomeTopSection;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show LiquidNetwork;

import '../presentation/overview_home_state.dart';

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

/// Renders Ark's Home card with Overview's wallet-card presentation.
WalletCard overviewArkCard(
  BuildContext context, {
  required String title,
  required String description,
  required int balanceSat,
  required bool isSyncing,
  required VoidCallback onTap,
}) => WalletCard(
  kind: WalletCardKind.ark,
  title: title,
  description: description,
  balanceSat: balanceSat,
  isSyncing: isSyncing,
  onTap: onTap,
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
