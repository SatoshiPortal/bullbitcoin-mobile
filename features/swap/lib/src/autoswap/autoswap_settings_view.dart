import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter/widgets.dart' show AssetImage;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import '../swap_l10n.dart';
import 'presentation/autoswap_failure_l10n.dart';
import 'presentation/autoswap_settings_cubit.dart';

class AutoSwapSettingsView extends StatelessWidget {
  const AutoSwapSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<AutoSwapSettingsCubit>();
    final state = cubit.state;
    final copy = context.swapCopyForLocale;
    final unit = state.unit == BitcoinUnit.btc ? 'BTC' : 'sats';
    void toggleUnit() {
      cubit.toggleBitcoinUnit();
      cubit.scheduleSave(delay: const Duration(milliseconds: 300));
    }

    return PopScope<void>(
      canPop: !state.saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) {
          cubit.leave();
        } else if (state.saving &&
            await cubit.leaveAfterCurrentWrite() &&
            context.mounted) {
          context.pop();
        }
      },
      child: AutoSwapSettingsPage(
        title: copy.swapSettingsAutoSwap,
        doneLabel: copy.doneButton,
        onBack: () => Navigator.of(context).maybePop(),
        loading: state.loading,
        ready: state.settings != null,
        error: state.failure?.toTranslated(context),
        targetBalance: (
          label: copy.autoswapTargetBalanceLabel,
          description: copy.autoswapBaseBalanceInfoText,
          value: state.amountThresholdInput,
          unit: unit,
          onToggleUnit: toggleUnit,
          error: state.amountThresholdFailure?.toTranslated(
            context,
            unit: state.unit,
          ),
          onChanged: (value) {
            cubit.onAmountThresholdChanged(value);
            cubit.scheduleSave();
          },
        ),
        triggerBalance: (
          label: copy.autoswapMaximumBalanceLabel,
          description: copy.autoswapTriggerAtBalanceInfoText,
          value: state.triggerBalanceSatsInput,
          unit: unit,
          onToggleUnit: toggleUnit,
          error: state.triggerBalanceFailure?.toTranslated(
            context,
            unit: state.unit,
          ),
          onChanged: (value) {
            cubit.onTriggerBalanceChanged(value);
            cubit.scheduleSave();
          },
        ),
        maximumFee: (
          label: copy.autoswapMaxFeeLabel,
          description: copy.autoswapMaxFeeInfoText,
          value: state.feeThresholdInput,
          unit: '%',
          onToggleUnit: null,
          error: state.feeThresholdFailure?.toTranslated(context),
          onChanged: (value) {
            cubit.onFeeThresholdChanged(value);
            cubit.scheduleSave();
          },
        ),
        wallet: (
          label: copy.autoswapRecipientWalletLabel,
          hint: copy.autoswapRecipientWalletPlaceholderRequired,
          description: copy.autoswapRecipientWalletInfoText,
          wallets: [
            for (final wallet in state.availableBitcoinWallets)
              (id: wallet.id, label: wallet.swapWalletLabel(context)),
          ],
          selectedId: state.selectedBitcoinWalletId,
          icon: const AssetImage('assets/logos/bitcoin.png'),
          onChanged: (id) {
            cubit.onWalletSelected(id);
            // Recipient selection is committed immediately, as before.
            cubit.updateSettings();
          },
        ),
      ),
    );
  }
}
