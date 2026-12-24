import 'package:bull_ui/bull_ui.dart';
import 'package:swap_pages/swap_pages.dart'
    show SwapWalletOption, SwapWalletPairField;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:primitives/primitives.dart'
    show BitcoinUnit, ConvertAmount, FormatAmount;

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

  String? _balanceFor(
    BuildContext context,
    SwapWallet wallet,
    BitcoinUnit unit,
  ) {
    final balanceSat = wallet.balanceSat?.toInt();
    if (balanceSat == null) return null;
    final preferences = BullAmountScope.maybeOf(context)?.snapshot;
    if (preferences == null ||
        !preferences.isReady ||
        preferences.hideAmounts) {
      return BullUiLocalizations.of(context).amountHidden;
    }
    return unit == BitcoinUnit.sats
        ? FormatAmount.sats(balanceSat)
        : FormatAmount.btc(ConvertAmount.satsToBtc(balanceSat));
  }

  SwapWalletOption<SwapWallet> _optionFor(
    BuildContext context,
    SwapWallet wallet,
    BitcoinUnit unit,
  ) => (
    value: wallet,
    label: wallet.swapWalletLabel(context),
    badge: _badgeFor(wallet),
    balance: _balanceFor(context, wallet, unit),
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
    final copy = context.swapCopyForLocale;

    final allOptions = [
      for (final wallet in wallets)
        if (!sendToExternal || wallet.signsLocally)
          _optionFor(context, wallet, unit),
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
      loading: isStarting,
      attachedDestination: sendToExternal ? externalDestination : null,
      fromLabel: copy.swapFromLabel,
      selectedFrom: from,
      fromWallets: fromWallets,
      fromRequiredMessage: copy.swapValidationSelectFromWallet,
      onFromChanged: (value) {
        final target = bloc.state.toWallet;
        if (target != null) {
          bloc.add(TransferWalletsChanged(fromWallet: value, toWallet: target));
        }
      },
      showTo: !sendToExternal,
      toLabel: sendToExternal ? null : copy.swapToLabel,
      selectedTo: sendToExternal ? null : to,
      toWallets: toWallets,
      toRequiredMessage: sendToExternal
          ? null
          : copy.swapValidationSelectToWallet,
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
      switchTooltip: canSwitch ? copy.swapReverseDirectionTooltip : null,
      onSwitch: canSwitch
          ? () => bloc.add(
              TransferEvent.walletsChanged(fromWallet: to, toWallet: from),
            )
          : null,
    );
  }
}
