import 'package:swap_feature/src/presentation/transfer_bloc.dart';
import 'package:bull_pricer/bull_pricer.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:swap_pages/swap_pages.dart'
    show
        SwapAmountAboveMaximum,
        SwapAmountBelowMinimum,
        SwapAmountError,
        SwapAmountField,
        SwapAmountInsufficientFunds;
import 'package:flutter_bloc/flutter_bloc.dart';

class SwapAmountInput extends StatelessWidget {
  const SwapAmountInput({super.key, required this.focusNode});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<TransferBloc>().state;
    final limits = state.swapLimits;
    final max = state.maxAmountSat;
    final SwapAmountError? error = switch (state.amountValidationError) {
      AmountValidationError.minimum when limits != null =>
        SwapAmountBelowMinimum(limits.min),
      AmountValidationError.maximum when limits != null =>
        SwapAmountAboveMaximum(limits.max),
      _ =>
        state.isInsufficientBalance
            ? const SwapAmountInsufficientFunds()
            : null,
    };
    return SwapAmountField(
      canonicalUnit: state.bitcoinUnit,
      inputText: state.amount,
      focusNode: focusNode,
      readOnly: state.continueClicked || state.isCreatingSwap,
      defaultCurrencyCode: state.fiatCurrencyCode,
      isLiquid: state.fromWallet?.isLiquid == true,
      isMax: state.isMaxSelected,
      maxLoading: state.isMaxSelected && state.maxAmountSat == null,
      maxAmountSat: max == null ? null : BigInt.from(max),
      currencies: [
        for (final currency in SupportedCurrency.values)
          (
            code: currency.code,
            decimals: currency.decimals,
            price: state.amountQuotes[currency]?.fiatAmount,
            priceAt: state.amountQuotes[currency]?.fetchedAt,
          ),
      ],
      quotesLoading:
          state.isStarting ||
          (state.isLoadingAmountQuotes && state.amountQuotes.isEmpty),
      onEntryChanged: (entry) => context.read<TransferBloc>().add(
        TransferAmountEntryChanged(
          sats: entry.sats,
          currencyCode: entry.currencyCode,
          text: entry.text,
          rate: entry.price,
          quotedAt: entry.priceAt,
          isValid: entry.isValid,
          isEdit: entry.isEdit,
        ),
      ),
      error: error,
    );
  }
}
