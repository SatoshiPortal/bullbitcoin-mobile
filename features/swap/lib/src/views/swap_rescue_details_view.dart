import 'package:bull_ui/bull_ui.dart';
import 'package:swap_pages/swap_pages.dart'
    show SwapRescuePage, SwapRescueWarningKind, SwapRestoreKind;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show LiquidNetwork;
import 'package:secrets/secrets.dart';
import 'package:swaps/swaps.dart';

import '../presentation/swap_rescue_cubit.dart';
import '../presentation/swaps_failure_l10n.dart';
import '../swap_l10n.dart';

class SwapRescueDetailsView extends StatelessWidget {
  final RestorableSwap restorable;

  const SwapRescueDetailsView({super.key, required this.restorable});

  @override
  Widget build(BuildContext context) {
    final swap = restorable.swap;
    return BlocConsumer<SwapRescueCubit, SwapRescueState>(
      listenWhen: (a, b) => a.status != b.status,
      listener: (context, state) {
        if (state.status == SwapRescueStatus.success) {
          BullSnackBar.show(context, message: context.loc.swapRescueSuccess);
          context.pop();
        } else if (state.status == SwapRescueStatus.error) {
          if (state.error case final error?) {
            BullSnackBar.show(context, message: error.toTranslated(context));
          }
        }
      },
      builder: (context, state) {
        final cubit = context.read<SwapRescueCubit>();
        final warning = switch (state.lockupCheck) {
          RescueAmountCheck.ok => null,
          RescueAmountCheck.short => SwapRescueWarningKind.shortLockup,
          RescueAmountCheck.unverified =>
            SwapRescueWarningKind.unverifiedLockup,
        };
        return SwapRescuePage(
          onBack: () => context.pop(),
          details: (
            createdAt: swap.createdAt,
            id: swap.id,
            kind: switch (swap.kind) {
              RestoredSwapKind.lightningSend => SwapRestoreKind.lightningSend,
              RestoredSwapKind.lightningReceive =>
                SwapRestoreKind.lightningReceive,
              RestoredSwapKind.crossChain => SwapRestoreKind.crossChain,
            },
            isRescuable: restorable.isRescuable,
            providerLockupSats: switch (state.lockup.providerLockupSat) {
              final sats? when swap.claimsProviderLockup => sats,
              _ => null,
            },
            ownLockupSats: switch (state.lockup.ownLockupSat) {
              final sats?
                  when swap.claimsProviderLockup &&
                      swap.kind == RestoredSwapKind.crossChain =>
                sats,
              _ => null,
            },
            route: '${swap.fromAsset} → ${swap.toAsset}',
          ),
          warning: warning,
          wallet: state.wallets
              .where((wallet) => wallet.id == state.selectedWalletId)
              .firstOrNull
              ?.id,
          wallets: [
            for (final wallet in state.wallets)
              (value: wallet.id, name: _displayLabel(context, wallet)),
          ],
          onWalletChanged: cubit.selectWallet,
          onRetry: state.lockupStatus == SwapRescueLockupStatus.unavailable
              ? cubit.loadLockup
              : null,
          onRescue: restorable.isRescuable && state.canRescue
              ? cubit.rescue
              : null,
        );
      },
    );
  }

  String _displayLabel(BuildContext context, WalletRegistration wallet) {
    if (!wallet.isDefault) {
      return wallet.label ?? wallet.id.replaceFirst(RegExp(r':regtest$'), '');
    }
    return wallet.network is LiquidNetwork
        ? context.loc.globalDefaultLiquidWalletLabel
        : context.loc.globalDefaultBitcoinWalletLabel;
  }
}
