import 'package:bull_ui/bull_ui.dart';
import 'package:swap_pages/swap_pages.dart' show AutoSwapSettingsPage;
import 'package:flutter/widgets.dart' show AssetImage;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import '../swap_l10n.dart';
import 'presentation/autoswap_failure_l10n.dart';
import 'presentation/autoswap_settings_cubit.dart';

class AutoSwapSettingsView extends StatefulWidget {
  const AutoSwapSettingsView({super.key});

  @override
  State<AutoSwapSettingsView> createState() => _AutoSwapSettingsViewState();
}

class _AutoSwapSettingsViewState extends State<AutoSwapSettingsView> {
  bool _finishing = false;

  Future<void> _goBack(AutoSwapSettingsCubit cubit) async {
    if (_finishing) return;
    setState(() => _finishing = true);
    if (await cubit.leaveAfterCurrentWrite() && mounted) context.pop();
  }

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
      canPop: !_finishing && !cubit.hasPendingSave,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) {
          cubit.leave();
        } else {
          await _goBack(cubit);
        }
      },
      child: AbsorbPointer(
        absorbing: _finishing,
        child: AutoSwapSettingsPage(
          title: copy.swapSettingsAutoSwap,
          doneLabel: copy.doneButton,
          onBack: () => _goBack(cubit),
          loading: state.loading,
          ready: state.settings != null,
          error: state.failure?.toTranslated(context),
          targetBalance: (
            label: copy.autoswapTargetBalanceLabel,
            description: copy.autoswapBaseBalanceInfoText,
            value: state.amountThresholdInput ?? '',
            focusNode: null,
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
            value: state.triggerBalanceSatsInput ?? '',
            focusNode: null,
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
            value: state.feeThresholdInput ?? '',
            focusNode: null,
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
            items: [
              for (final wallet in state.availableBitcoinWallets)
                (
                  value: wallet.id,
                  label: wallet.swapWalletLabel(context),
                  logo: const AssetImage('assets/logos/bitcoin.png'),
                ),
            ],
            value: state.selectedBitcoinWalletId,
            requiredLabel: null,
            validator: null,
            descriptionIsError: false,
            onChanged: cubit.walletPickerCallback(),
          ),
        ),
      ),
    );
  }
}
