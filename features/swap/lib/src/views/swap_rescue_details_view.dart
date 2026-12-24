import 'package:swap_pages/swap_pages.dart' show SwapRescuePage;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show FormatAmount, LiquidNetwork;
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
        final copy = context.loc;
        final cubit = context.read<SwapRescueCubit>();
        final needsWarning = state.lockupCheck != RescueAmountCheck.ok;
        final short = state.lockupCheck == RescueAmountCheck.short;
        return SwapRescuePage(
          title: copy.swapRescueTitle,
          onBack: () => context.pop(),
          details: (
            created: (
              label: copy.swapRescueCreatedLabel,
              value: _formatDate(swap.createdAt),
            ),
            identifier: (
              label: swap.kind == RestoredSwapKind.crossChain
                  ? copy.swapRescueTransferId
                  : copy.swapRescueIdLabel,
              value: swap.id,
              copiedMessage: copy.copiedToClipboard,
            ),
            type: (
              label: copy.swapRescueTypeLabel,
              value: switch (swap.kind) {
                RestoredSwapKind.lightningSend =>
                  copy.swapRestoreKindLightningSend,
                RestoredSwapKind.lightningReceive =>
                  copy.swapRestoreKindLightningReceive,
                RestoredSwapKind.crossChain => copy.swapRestoreKindCrossChain,
              },
            ),
            status: (
              label: swap.kind == RestoredSwapKind.crossChain
                  ? copy.swapRescueTransferStatus
                  : copy.swapRescueStatusLabel,
              value: restorable.isRescuable
                  ? copy.coreSwapsStatusPending
                  : copy.coreSwapsStatusCompleted,
            ),
            providerLockup: switch (state.lockup.providerLockupSat) {
              final sats? when swap.claimsProviderLockup => (
                label: copy.swapRescueProviderLockupLabel,
                value: _lockupValue(context, sats),
              ),
              _ => null,
            },
            ownLockup: switch (state.lockup.ownLockupSat) {
              final sats?
                  when swap.claimsProviderLockup &&
                      swap.kind == RestoredSwapKind.crossChain =>
                (
                  label: copy.swapRescueOwnLockupLabel,
                  value: _lockupValue(context, sats),
                ),
              _ => null,
            },
            route: (
              label: copy.swapRescueRouteLabel,
              value: '${swap.fromAsset} → ${swap.toAsset}',
            ),
          ),
          warning: needsWarning
              ? (
                  title: short
                      ? copy.swapRescueShortLockupWarning
                      : copy.swapRescueUnverifiedLockupWarning,
                  description: short
                      ? copy.swapRescueShortLockupWarningDescription
                      : copy.swapRescueUnverifiedLockupWarningDescription,
                )
              : null,
          walletLabel: copy.swapRescueWalletLabel,
          walletHint: copy.swapRescueWalletHint,
          wallet: state.wallets
              .where((wallet) => wallet.id == state.selectedWalletId)
              .firstOrNull
              ?.id,
          wallets: [
            for (final wallet in state.wallets)
              (value: wallet.id, label: _displayLabel(context, wallet)),
          ],
          onWalletChanged: cubit.selectWallet,
          retry: state.lockupStatus == SwapRescueLockupStatus.unavailable
              ? (label: copy.swapRescueRetryLockup, onPressed: cubit.loadLockup)
              : null,
          rescueLabel: needsWarning
              ? copy.swapRescueAnywayButton
              : copy.swapRescueButton,
          onRescue: restorable.isRescuable && state.canRescue
              ? cubit.rescue
              : null,
        );
      },
    );
  }

  String _lockupValue(BuildContext context, int sats) {
    final preferences = BullAmountScope.maybeOf(context)?.snapshot;
    return preferences == null ||
            !preferences.isReady ||
            preferences.hideAmounts
        ? BullUiLocalizations.of(context).amountHidden
        : FormatAmount.sats(sats);
  }

  String _displayLabel(BuildContext context, WalletRegistration wallet) {
    if (!wallet.isDefault) {
      return wallet.label ?? wallet.id.replaceFirst(RegExp(r':regtest$'), '');
    }
    return wallet.network is LiquidNetwork
        ? context.loc.globalDefaultLiquidWalletLabel
        : context.loc.globalDefaultBitcoinWalletLabel;
  }

  String _formatDate(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }
}
