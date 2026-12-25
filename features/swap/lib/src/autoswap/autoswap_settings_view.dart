import 'package:bull_ui/bull_ui.dart';
import 'package:swap_pages/swap_pages.dart' show AutoSwapSettingsPage;
import 'package:flutter/widgets.dart' show AssetImage;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:swaps/swaps.dart';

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
          onBack: () => _goBack(cubit),
          loading: state.loading,
          ready: state.settings != null,
          error: state.failure?.toTranslated(context),
          unit: state.unit,
          onToggleUnit: toggleUnit,
          targetBalance: (
            value: state.amountThresholdInput ?? '',
            minimumSatsError: switch (state.amountThresholdFailure) {
              AutoswapBalanceThresholdTooLowFailure(:final minimumSats) =>
                minimumSats,
              _ => null,
            },
            onChanged: (value) {
              cubit.onAmountThresholdChanged(value);
              cubit.scheduleSave();
            },
          ),
          triggerBalance: (
            value: state.triggerBalanceSatsInput ?? '',
            tooLowError:
                state.triggerBalanceFailure
                    is AutoswapTriggerBalanceTooLowFailure,
            onChanged: (value) {
              cubit.onTriggerBalanceChanged(value);
              cubit.scheduleSave();
            },
          ),
          maximumFee: (
            value: state.feeThresholdInput ?? '',
            maximumPercentError: switch (state.feeThresholdFailure) {
              AutoswapFeeThresholdTooHighFailure(:final maximumPercent) =>
                maximumPercent,
              _ => null,
            },
            onChanged: (value) {
              cubit.onFeeThresholdChanged(value);
              cubit.scheduleSave();
            },
          ),
          wallet: (
            items: [
              for (final wallet in state.availableBitcoinWallets)
                (
                  value: wallet.id,
                  name: wallet.swapWalletLabel(context),
                  logo: const AssetImage('assets/logos/bitcoin.png'),
                ),
            ],
            value: state.selectedBitcoinWalletId,
            onChanged: cubit.walletPickerCallback(),
          ),
        ),
      ),
    );
  }
}
