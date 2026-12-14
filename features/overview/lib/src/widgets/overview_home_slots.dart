import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show LiquidNetwork;

import '../presentation/overview_home_state.dart';
import 'wallet_card_fiat.dart';

/// Resolves the Home balance and fiat/chart presentation from display state.
WalletHomeTopSection overviewHomeHeader(
  BuildContext context, {
  required Widget actions,
  required ImageProvider<Object> background,
  Widget? badge,
  required int? totalSat,
  required bool isLoading,
  required bool? hideAmounts,
  required void Function(BuildContext, String) onCurrencyChanged,
}) => WalletHomeTopSection(
  actions: actions,
  background: background,
  badge: badge,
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
        ),
  showChart: BitcoinPriceFeature.watchChartVisible(context),
  chart: const PriceChartWidget(),
  onCloseChart: () => BitcoinPriceFeature.hideChart(context),
  closeChartLabel: MaterialLocalizations.of(context).backButtonTooltip,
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
  tagColor: context.appColors.bitcoinOrange,
  title: title,
  description: description,
  balanceSat: balanceSat,
  fiat: walletCardFiat(balanceSat),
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
