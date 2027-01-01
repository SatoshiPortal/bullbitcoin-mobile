import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/payin/app_wallet.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeOrderBalanceChoice, ExchangeOrderBalanceRole;
import 'package:material_ui/material_ui.dart';

/// From (prototype `ex-sell-from`): one of the user's wallets, or another
/// wallet that pays the order's address.
class PayinSourceRow extends StatelessWidget {
  const PayinSourceRow({
    super.key,
    required this.wallets,
    required this.source,
    required this.hint,
    required this.onPicked,
  });

  final List<AppWallet> wallets;
  final PayinSource? source;

  /// Asked while no source is picked.
  final String hint;
  final void Function(PayinSource source) onPicked;

  @override
  Widget build(BuildContext context) {
    final sources = <String, PayinSource>{
      for (final wallet in wallets) _keyOf(wallet.source): wallet.source,
      for (final rail in BitcoinRails.all)
        if (rail.canBeExternalPayin)
          _keyOf(PayinFromExternal(rail.network)): PayinFromExternal(
            rail.network,
          ),
    };
    final selected = switch (source) {
      final source? => _keyOf(source),
      null => null,
    };
    final externals = [
      for (final MapEntry(:key, value: source) in sources.entries)
        if (source case PayinFromExternal(:final rail)) (key: key, rail: rail),
    ];
    return ExchangeOrderBalanceChoice<String>(
      role: ExchangeOrderBalanceRole.from,
      value: sources.containsKey(selected) ? selected : null,
      hint: hint,
      choices: [
        for (final wallet in wallets)
          (
            value: _keyOf(wallet.source),
            label: _walletName(context, wallet),
            subtitle: _railName(context, wallet.rail),
            leading: null,
            dividerBefore: false,
          ),
        for (final (index, (:key, :rail)) in externals.indexed)
          (
            value: key,
            label: context.loc.sellFromExternalWallet(_railName(context, rail)),
            subtitle: null,
            leading: null,
            // Another wallet pays the order's address.
            dividerBefore: index == 0 && wallets.isNotEmpty,
          ),
      ],
      onChanged: (key) {
        if (sources[key] case final source?) onPicked(source);
      },
    );
  }
}

String _keyOf(PayinSource source) => switch (source) {
  PayinFromAppWallet(:final walletId, :final rail) =>
    'app:$walletId:${rail.name}',
  PayinFromExternal(:final rail) => 'external:${rail.name}',
};

String _walletName(BuildContext context, AppWallet wallet) {
  if (wallet.isDefault) {
    return wallet.rail == BtcNetwork.liquid
        ? context.loc.globalDefaultLiquidWalletLabel
        : context.loc.globalDefaultBitcoinWalletLabel;
  }
  return wallet.label ?? _railName(context, wallet.rail);
}

String _railName(BuildContext context, BtcNetwork network) => switch (network) {
  BtcNetwork.bitcoin => context.loc.sellBitcoinOnChain,
  BtcNetwork.liquid => context.loc.sellLiquidNetwork,
  BtcNetwork.lightning => context.loc.sellLightningNetwork,
};
