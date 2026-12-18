import 'package:bull_pricer/bull_pricer.dart';
import 'package:bitcoin_price/src/l10n/bitcoin_price_localizations_x.dart';
import 'package:bitcoin_price/src/presentation/bloc/bitcoin_price_bloc.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shimmer/shimmer.dart';

class HomeFiatBalance extends StatelessWidget {
  const HomeFiatBalance({
    super.key,
    required this.balanceSat,
    required this.onCurrencyChanged,
    this.showBalanceLoading = false,
    this.forceHideAmounts = false,
    this.frameBuilder,
    this.fieldManual = false,
  });

  final int balanceSat;
  final void Function(BuildContext context, String currency) onCurrencyChanged;

  /// Custom presentation around the amount, retaining the currency picker.
  final Widget Function(BuildContext context, Widget child)? frameBuilder;

  /// When true (e.g. wallet list still loading), avoids showing fiat from 0 sats.
  final bool showBalanceLoading;
  final bool forceHideAmounts;
  final bool fieldManual;

  @override
  Widget build(BuildContext context) {
    final priceState = context.select((BitcoinPriceBloc b) => b.state);
    final loadingPrice = priceState.loadingPrice;
    final hasValid = priceState.hasValidFiatRate;

    // Only gate on balance/loading and whether we have a usable rate, not
    // [startupFailed], or a successful currency change still shows skeleton.
    final showSkeleton = showBalanceLoading || loadingPrice || !hasValid;

    final blocCurrencies = priceState.availableCurrencies;
    final currencies = blocCurrencies != null && blocCurrencies.isNotEmpty
        ? blocCurrencies
        : SupportedCurrency.codes;
    final currentCurrency = priceState.amountDisplay?.currencyCode ?? 'CAD';
    final formatted = showSkeleton
        ? null
        : priceState.calculateFiatPrice(
            balanceSat,
            currencySymbolLocale: fieldManual ? bullDateLocale(context) : null,
          );

    return WalletFiatBalance(
      formattedAmount: fieldManual && formatted != null
          ? '$formatted ${priceState.currency ?? currentCurrency}'
          : formatted,
      hideAmounts:
          forceHideAmounts || (priceState.amountDisplay?.hideAmounts ?? true),
      tooltip: context.loc.currencySettingsDefaultFiatCurrencyLabel,
      currency: currentCurrency,
      currencies: [
        for (final code in currencies)
          (
            code: code,
            label: '${SupportedCurrency.tryFromCode(code)?.flag ?? ''} $code',
          ),
      ],
      onCurrencyChanged: (picked) => onCurrencyChanged(context, picked),
      loading: showSkeleton ? const _HomeFiatBalanceSkeleton() : null,
      frameBuilder: frameBuilder,
      fieldManual: fieldManual,
    );
  }
}

class _HomeFiatBalanceSkeleton extends StatelessWidget {
  const _HomeFiatBalanceSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: context.bull.shimmerBase,
      highlightColor: context.bull.shimmerHighlight,
      child: SizedBox(
        width: 140,
        height: 22,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.bull.surface,
            borderRadius: BorderRadius.circular(context.bullShapes.card),
          ),
        ),
      ),
    );
  }
}
