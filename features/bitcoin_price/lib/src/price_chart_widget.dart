import 'package:bitcoin_price/src/l10n/bitcoin_price_localizations_x.dart';
import 'package:bitcoin_price/src/presentation/bitcoin_price_failure_l10n.dart';
import 'package:bitcoin_price/src/presentation/bloc/bitcoin_price_bloc.dart';
import 'package:bitcoin_price/src/presentation/cubit/price_chart_cubit.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_pricer/bull_pricer.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class PriceChartWidget extends StatelessWidget {
  const PriceChartWidget({super.key});

  @override
  Widget build(BuildContext context) {
    final foreground = context.bull.onPrimary;
    final selection = context.bull.onTertiary;
    // Mounted only while the chart replaces a home's balance: system back
    // then closes the chart, as the header's back arrow does.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.read<PriceChartCubit>().hideChart();
      },
      child: _chart(context, foreground, selection),
    );
  }

  Widget _chart(BuildContext context, Color foreground, Color selection) {
    return BlocListener<BitcoinPriceBloc, BitcoinPriceState>(
      listenWhen: (p, c) => p.failure != c.failure && c.failure != null,
      listener: (context, state) {
        final failure = state.failure;
        if (failure != null) {
          BullSnackBar.show(context, message: failure.toTranslated(context));
        }
      },
      child: BlocBuilder<PriceChartCubit, PriceChartState>(
        builder: (context, state) {
          final rates = state.prices;
          final failure = state.failure;
          final copy = context.loc;
          final cubit = context.read<PriceChartCubit>();
          final messageStyle = context.bullType.body.copyWith(
            fontWeight: FontWeight.w500,
            color: foreground,
          );
          if (failure != null && rates.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  BullText(failure.toTranslated(context), style: messageStyle),
                  const Gap(16),
                  IconButton(
                    tooltip: copy.retry,
                    onPressed: () =>
                        cubit.loadPriceHistory(currency: state.currency),
                    icon: Icon(Icons.refresh, color: foreground, size: 32),
                  ),
                ],
              ),
            );
          }
          if (state.isLoading) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 120,
                    child: BullFadingLinearProgress(
                      trigger: true,
                      height: 3,
                      backgroundColor: foreground.withValues(alpha: 0.2),
                      foregroundColor: foreground,
                    ),
                  ),
                  const Gap(16),
                  BullText(copy.priceChartFetchingHistory, style: messageStyle),
                ],
              ),
            );
          }
          if (rates.isEmpty) return const SizedBox.shrink();
          final currency =
              state.currency ??
              context.select(
                (BitcoinPriceBloc bloc) =>
                    bloc.state.amountDisplay?.currencyCode,
              ) ??
              'CAD';
          final blocCurrencies = context.select(
            (BitcoinPriceBloc bloc) => bloc.state.availableCurrencies,
          );
          final currencies = blocCurrencies != null && blocCurrencies.isNotEmpty
              ? blocCurrencies
              : SupportedCurrency.codes;
          final dateFormat = DateFormat.yMMMd(bullDateLocale(context)).add_jm();
          final displayIndex =
              (state.selectedDataPointIndex ?? rates.length - 1).clamp(
                0,
                rates.length - 1,
              );
          // The header reads the selected point; slider semantics also reads its neighbors.
          return PriceChartContent(
            points: [
              for (var i = 0; i < rates.length; i++)
                (
                  price: rates[i].fiatAmount,
                  label: i == displayIndex
                      ? formatChartPrice(rates[i].fiatAmount)
                      : '',
                  date: (i - displayIndex).abs() <= 1
                      ? dateFormat.format(rates[i].time.toLocal())
                      : '',
                ),
            ],
            selectedIndex: displayIndex,
            semanticLabel: copy.priceHistoryTitle,
            currency: currency,
            currencyFlag: SupportedCurrency.tryFromCode(currency)?.flag ?? '',
            currencyLabel: copy.fiatCurrencySettingsLabel,
            currencies: [
              for (final code in currencies)
                (
                  value: code,
                  label:
                      '${SupportedCurrency.tryFromCode(code)?.flag ?? ''} $code',
                ),
            ],
            foreground: foreground,
            selection: selection,
            onSelect: cubit.selectDataPoint,
            onCurrencyChanged: cubit.changeCurrency,
          );
        },
      ),
    );
  }
}
