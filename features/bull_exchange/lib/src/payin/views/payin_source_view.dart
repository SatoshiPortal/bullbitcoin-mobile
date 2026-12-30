import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/payin/exchange_payin_ui.dart';
import 'package:bull_exchange/src/widgets/flow_option.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart'
    show ExchangeRailMarker;
import 'package:bull_ui/bull_ui.dart'
    show
        BullListGroup,
        BullPageShell,
        BullSectionHeader,
        BullSpacing,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show LiquidNetwork;

/// Where a sell or pay payin comes from: one of the app's wallets (the
/// host's wallet cards) or another wallet on a rail that can be paid from
/// outside.
class PayinSourceView extends StatelessWidget {
  const PayinSourceView({
    super.key,
    required this.title,
    required this.headline,
    required this.ui,
    this.summary,
    required this.onPicked,
    required this.onBack,
  });

  /// The bar's title, naming the flow.
  final String title;

  /// The question the screen asks, as a big headline.
  final String headline;

  /// What will be paid, under the headline.
  final String? summary;
  final ExchangePayinUi ui;
  final void Function(PayinSource source) onPicked;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final externals = [
      for (final rail in BitcoinRails.all)
        if (rail.canBeExternalPayin) rail.network,
    ];
    // Prototype `ex-sell-from`, `ex-pay-from`: the user's wallets, then
    // another wallet that pays the order's address.
    return BullPageShell(
      title: title,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            headline,
            style: context.bullType.pageTitle.copyWith(
              color: context.bull.text,
            ),
          ),
          if (summary case final summary?) ...[
            const Gap(BullSpacing.xs),
            Text(
              summary,
              style: context.bullType.body.copyWith(
                color: context.bull.textMuted,
              ),
            ),
          ],
          const Gap(BullSpacing.md),
          BullSectionHeader(title: context.loc.exchangeYourWallets),
          ui.walletCards(
            context,
            (wallet) => onPicked(
              PayinFromAppWallet(
                wallet.key.id,
                wallet.key.network is LiquidNetwork
                    ? BtcNetwork.liquid
                    : BtcNetwork.bitcoin,
                label: wallet.label,
                isDefault: wallet.isDefault,
              ),
            ),
          ),
          const Gap(BullSpacing.md),
          BullSectionHeader(title: context.loc.exchangeAnotherWallet),
          BullListGroup(
            children: [
              for (final network in externals)
                flowOption(
                  context,
                  title: _railName(context, network),
                  leading: ExchangeRailMarker(network),
                  onTap: () => onPicked(PayinFromExternal(network)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

String _railName(BuildContext context, BtcNetwork network) => switch (network) {
  BtcNetwork.bitcoin => context.loc.sellBitcoinOnChain,
  BtcNetwork.liquid => context.loc.sellLiquidNetwork,
  BtcNetwork.lightning => context.loc.sellLightningNetwork,
};
