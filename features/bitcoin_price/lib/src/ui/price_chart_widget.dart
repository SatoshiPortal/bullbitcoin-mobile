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
  const PriceChartWidget({
    super.key,
    this.foregroundColor,
    this.selectionColor,
  });

  final Color? foregroundColor;
  final Color? selectionColor;

  @override
  Widget build(BuildContext context) {
    final foreground = foregroundColor ?? context.bull.onPrimary;
    final selection = selectionColor ?? context.bull.onTertiary;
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
          final priceFormat = NumberFormat.currency(
            symbol: '',
            decimalDigits: 2,
          );
          final displayIndex =
              (state.selectedDataPointIndex ?? rates.length - 1).clamp(
                0,
                rates.length - 1,
              );
          // The header reads the selected point; slider semantics also reads its neighbors.
          return PriceHistoryView.chartContent(
            points: [
              for (var i = 0; i < rates.length; i++)
                (
                  price: rates[i].fiatAmount,
                  label: i == displayIndex
                      ? priceFormat.format(rates[i].fiatAmount)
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
                BullPickerItem(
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
