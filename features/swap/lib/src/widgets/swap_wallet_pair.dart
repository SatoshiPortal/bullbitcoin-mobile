import 'package:bull_ui/bull_ui.dart';
import 'package:swap_pages/swap_pages.dart'
    show SwapWalletOption, SwapWalletPairField;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../domain/entities/swap_wallet.dart';
import '../presentation/transfer_bloc.dart';
import '../swap_l10n.dart';

class SwapWalletPair extends StatelessWidget {
  final Widget? externalDestination;

  const SwapWalletPair({super.key, this.externalDestination});

  BullWalletBadgeKind _badgeFor(SwapWallet wallet) {
    if (wallet.isLiquid) return BullWalletBadgeKind.liquid;
    if (wallet.isHardwareWallet || wallet.isWatchOnly) {
      return BullWalletBadgeKind.device;
    }
    return BullWalletBadgeKind.bitcoin;
  }

  SwapWalletOption<SwapWallet> _optionFor(
    BuildContext context,
    SwapWallet wallet,
  ) => (
    value: wallet,
    name: wallet.swapWalletLabel(context),
    badge: _badgeFor(wallet),
    balanceSats: wallet.balanceSat?.toInt(),
  );

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<TransferBloc>();
    final wallets = context.select((TransferBloc b) => b.state.wallets);
    final from = context.select((TransferBloc b) => b.state.fromWallet);
    final to = context.select((TransferBloc b) => b.state.toWallet);
    final unit = context.select((TransferBloc b) => b.state.bitcoinUnit);
    final sendToExternal = context.select(
      (TransferBloc b) => b.state.sendToExternal,
    );
    final isStarting = context.select((TransferBloc b) => b.state.isStarting);

    final allOptions = [
      for (final wallet in wallets)
        if (!sendToExternal || wallet.signsLocally) _optionFor(context, wallet),
    ];
    final fromWallets = [
      for (final option in allOptions)
        if (option.value.signsLocally) option,
    ];
    final toWallets = sendToExternal
        ? const <SwapWalletOption<SwapWallet>>[]
        : allOptions;
    final canSwitch =
        !sendToExternal && from != null && to != null && to.signsLocally;

    return SwapWalletPairField<SwapWallet>(
      unit: unit,
      loading: isStarting,
      attachedDestination: sendToExternal ? externalDestination : null,
      selectedFrom: from,
      fromWallets: fromWallets,
      onFromChanged: (value) {
        final target = bloc.state.toWallet;
        if (target != null) {
          bloc.add(TransferWalletsChanged(fromWallet: value, toWallet: target));
        }
      },
      showTo: !sendToExternal,
      selectedTo: sendToExternal ? null : to,
      toWallets: toWallets,
      onToChanged: sendToExternal
          ? null
          : (value) {
              final source = bloc.state.fromWallet;
              if (source != null) {
                bloc.add(
                  TransferWalletsChanged(fromWallet: source, toWallet: value),
                );
              }
            },
      onSwitch: canSwitch
          ? () => bloc.add(
              TransferEvent.walletsChanged(fromWallet: to, toWallet: from),
            )
          : null,
    );
  }
}
