import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/payin/exchange_payin_ui.dart';
import 'package:bull_exchange/src/widgets/flow_option.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart'
    show ExchangeRailMarker;
import 'package:bull_ui/bull_ui.dart'
    show
        BullListGroup,
        BullIcon,
        BullIcons,
        BullSizes,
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
/// host's wallet cards) or, folded away until asked for, another wallet on a
/// rail that can be paid from outside.
class PayinSourceView extends StatefulWidget {
  const PayinSourceView({
    super.key,
    this.title,
    required this.headline,
    required this.ui,
    this.summary,
    required this.amountSats,
    this.rail,
    required this.onPicked,
    required this.onBack,
  });

  /// The bar's title, naming the flow; none leaves the bar with only Back.
  final String? title;

  /// The question the screen asks, as a big headline.
  final String headline;

  /// What will be paid, under the headline.
  final String? summary;

  /// What the order costs in sats, fee aside: a wallet holding no more than
  /// this cannot pay it.
  final int amountSats;

  /// The only network that can pay, when the order is already made for one.
  final BtcNetwork? rail;
  final ExchangePayinUi ui;
  final void Function(PayinSource source) onPicked;
  final VoidCallback onBack;

  @override
  State<PayinSourceView> createState() => _PayinSourceViewState();
}

class _PayinSourceViewState extends State<PayinSourceView> {
  bool _externalsOpen = false;

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    final externals = [
      for (final rail in BitcoinRails.all)
        if (rail.canBeExternalPayin &&
            (widget.rail == null || rail.network == widget.rail))
          rail.network,
    ];
    // Prototype `ex-sell-from`, `ex-pay-from`: the user's wallets, then
    // another wallet that pays the order's address, folded by default.
    //
    // The shell adds no horizontal padding: every section, the host's wallet
    // cards included, is inset by the page margin here, so their edges line up.
    const inset = EdgeInsets.symmetric(horizontal: BullSpacing.page);
    return BullPageShell(
      title: widget.title,
      onBack: widget.onBack,
      bodyPadding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: inset,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.headline,
                  style: context.bullType.pageTitle.copyWith(
                    color: context.bull.text,
                  ),
                ),
                if (summary != null) ...[
                  const Gap(BullSpacing.xs),
                  Text(
                    summary,
                    style: context.bullType.body.copyWith(
                      color: context.bull.textMuted,
                    ),
                  ),
                ],
                // A wallet row's height, the title centred in it: the
                // headers keep the cards' rhythm.
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: BullSizes.homeCard,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: BullSectionHeader(
                      title: context.loc.exchangeYourWallets,
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: inset,
            child: widget.ui.walletCards(
              context,
              (wallet) => widget.onPicked(
                PayinFromAppWallet(
                  wallet.key.id,
                  wallet.key.network is LiquidNetwork
                      ? BtcNetwork.liquid
                      : BtcNetwork.bitcoin,
                  label: wallet.label,
                  isDefault: wallet.isDefault,
                ),
              ),
              widget.amountSats,
              rail: widget.rail,
            ),
          ),
          Padding(
            padding: inset,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _FoldHeader(
                  title: context.loc.exchangeAnotherWallet,
                  open: _externalsOpen,
                  onPressed: () =>
                      setState(() => _externalsOpen = !_externalsOpen),
                ),
                if (_externalsOpen) ...[
                  BullListGroup(
                    // The colour the section's hairlines use on this screen.
                    dividerColor: context.bull.border,
                    children: [
                      for (final network in externals)
                        flowOption(
                          context,
                          title: _railName(context, network),
                          leading: ExchangeRailMarker(network),
                          onTap: () =>
                              widget.onPicked(PayinFromExternal(network)),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A section header that folds its section ("Another wallet"): the same
/// muted eyebrow as "Your wallets", with a chevron that turns when open.
class _FoldHeader extends StatelessWidget {
  const _FoldHeader({
    required this.title,
    required this.open,
    required this.onPressed,
  });

  final String title;
  final bool open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Semantics(
      button: true,
      header: true,
      expanded: open,
      label: title,
      excludeSemantics: true,
      onTap: onPressed,
      child: InkWell(
        onTap: onPressed,
        // A wallet row's height, as "Your wallets", the title centred.
        child: Container(
          constraints: const BoxConstraints(minHeight: BullSizes.homeCard),
          alignment: AlignmentDirectional.centerStart,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  style: context.bullType.eyebrow.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ),
              AnimatedRotation(
                turns: open ? 0.5 : 0,
                duration: const Duration(milliseconds: 150),
                child: BullIcon(
                  BullIcons.expandMore,
                  size: 18,
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _railName(BuildContext context, BtcNetwork network) => switch (network) {
  BtcNetwork.bitcoin => context.loc.sellBitcoinOnChain,
  BtcNetwork.liquid => context.loc.sellLiquidNetwork,
  BtcNetwork.lightning => context.loc.sellLightningNetwork,
};
