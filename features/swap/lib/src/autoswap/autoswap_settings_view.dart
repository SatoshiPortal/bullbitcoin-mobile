import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:swap_feature/src/autoswap/presentation/autoswap_failure_l10n.dart';
import 'package:swap_feature/src/autoswap/presentation/autoswap_settings_cubit.dart';
import 'package:swap_feature/src/swap_l10n.dart';

class AutoSwapSettingsView extends StatefulWidget {
  const AutoSwapSettingsView({super.key});

  @override
  State<AutoSwapSettingsView> createState() => _AutoSwapSettingsViewState();
}

class _AutoSwapSettingsViewState extends State<AutoSwapSettingsView> {
  final FocusNode _amountNode = FocusNode();
  final FocusNode _triggerNode = FocusNode();
  final FocusNode _feeNode = FocusNode();

  @override
  void dispose() {
    _amountNode.dispose();
    _triggerNode.dispose();
    _feeNode.dispose();
    super.dispose();
  }

  void _toggleUnit(BuildContext context) {
    context.read<AutoSwapSettingsCubit>().toggleBitcoinUnit();
    Future.delayed(const Duration(milliseconds: 300), () {
      if (context.mounted) {
        context.read<AutoSwapSettingsCubit>().updateSettings();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AutoSwapSettingsCubit>().state;
    final cubit = context.read<AutoSwapSettingsCubit>();
    final copy = context.swapCopyForLocale;
    final unit = state.bitcoinUnit == BitcoinUnit.btc ? 'BTC' : 'sats';
    final selectedWalletId = state.availableBitcoinWallets
        .where((wallet) => wallet.id == state.selectedBitcoinWalletId)
        .firstOrNull
        ?.id;

    return AutoSwapSettingsPage(
      title: copy.autoswapSettingsTitle,
      doneLabel: copy.doneButton,
      onBack: Navigator.of(context).canPop()
          ? () => Navigator.of(context).pop()
          : null,
      loading: state.loading,
      enabled: state.enabledToggle,
      enabledLabel: copy.autoswapEnableToggleLabel,
      onEnabledChanged: (value) {
        cubit.onEnabledToggleChanged(value);
        if (value) cubit.updateSettings();
      },
      error: state.failure?.toTranslated(context),
      targetBalance: (
        label: copy.autoswapTargetBalanceLabel,
        value: state.amountThresholdInput ?? '',
        unit: unit,
        onToggleUnit: () => _toggleUnit(context),
        error: state.amountThresholdFailure?.toTranslated(
          context,
          unit: state.bitcoinUnit,
        ),
        description: copy.autoswapBaseBalanceInfoText,
        focusNode: _amountNode,
        onChanged: (value) {
          cubit.onAmountThresholdChanged(value);
          Future.delayed(const Duration(milliseconds: 500), () {
            if (context.mounted && cubit.state.amountThresholdFailure == null) {
              cubit.updateSettings();
            }
          });
        },
      ),
      triggerBalance: (
        label: copy.autoswapMaximumBalanceLabel,
        value: state.triggerBalanceSatsInput ?? '',
        unit: unit,
        onToggleUnit: () => _toggleUnit(context),
        error: state.triggerBalanceFailure?.toTranslated(
          context,
          unit: state.bitcoinUnit,
        ),
        description: copy.autoswapTriggerAtBalanceInfoText,
        focusNode: _triggerNode,
        onChanged: (value) {
          cubit.onTriggerBalanceChanged(value);
          Future.delayed(const Duration(milliseconds: 500), () {
            if (context.mounted) cubit.updateSettings();
          });
        },
      ),
      maximumFee: (
        label: copy.autoswapMaxFeeLabel,
        value: state.feeThresholdInput ?? '',
        unit: '%',
        onToggleUnit: null,
        error: state.feeThresholdFailure?.toTranslated(context),
        description: copy.autoswapMaxFeeInfoText,
        focusNode: _feeNode,
        onChanged: (value) {
          cubit.onFeeThresholdChanged(value);
          Future.delayed(const Duration(milliseconds: 500), () {
            if (context.mounted) cubit.updateSettings();
          });
        },
      ),
      wallet: (
        label: copy.autoswapRecipientWalletLabel,
        requiredLabel: state.enabledToggle
            ? copy.autoswapRecipientWalletRequired
            : null,
        value: selectedWalletId,
        items: [
          for (final wallet in state.availableBitcoinWallets)
            (
              value: wallet.id,
              label: wallet.swapWalletLabel(context),
              leading: Image.asset(
                wallet.isLiquid
                    ? 'assets/logos/liquid.png'
                    : 'assets/logos/bitcoin.png',
                width: 20,
                height: 20,
              ),
            ),
        ],
        validator: state.enabledToggle
            ? (value) => value == null
                  ? copy.autoswapRecipientWalletPlaceholderRequired
                  : null
            : null,
        hint: state.enabledToggle
            ? copy.autoswapRecipientWalletPlaceholderRequired
            : copy.autoswapRecipientWalletPlaceholder,
        description: copy.autoswapRecipientWalletInfoText,
        descriptionIsError:
            state.enabledToggle && state.selectedBitcoinWalletId == null,
        onChanged: (walletId) {
          cubit.onWalletSelected(walletId);
          cubit.updateSettings();
        },
      ),
    );
  }
}
