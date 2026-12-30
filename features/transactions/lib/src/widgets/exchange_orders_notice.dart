import 'dart:async';

import 'package:bull_ui/bull_ui.dart'
    show BullInlineTextButton, BullText, BullThemeX, BullTypographyX;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:transactions/src/domain/entities/transaction_history.dart';
import 'package:transactions/src/presentation/blocs/transactions_cubit.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';

import 'exchange_order_warning.dart';

/// Distinguishes cached activity from an unavailable exchange order list.
class ExchangeOrdersNotice extends StatelessWidget {
  const ExchangeOrdersNotice({super.key});

  static bool shows(ExchangeOrdersInHistory? read) => switch (read) {
    ExchangeOrdersUnavailable() || ExchangeOrdersStale() => true,
    null ||
    ExchangeOrdersPending() ||
    ExchangeOrdersPartial() ||
    ExchangeOrdersCached() ||
    ExchangeOrdersMerged() ||
    ExchangeOrdersNoAccount() ||
    ExchangeOrdersNotOffered() => false,
  };

  @override
  Widget build(BuildContext context) {
    final read = context.select(
      (TransactionsCubit cubit) => cubit.state.exchangeOrders,
    );
    if (!shows(read)) return const SizedBox.shrink();
    void retry() => unawaited(context.read<TransactionsCubit>().loadTxs());
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: read is ExchangeOrdersStale
          ? ExchangeOrderWarning(
              message: context.loc.transactionListExchangeOrdersStale,
              retryLabel: context.loc.retry,
              onRetry: retry,
            )
          : Row(
              children: [
                Expanded(
                  child: BullText(
                    context.loc.transactionListExchangeOrdersUnavailable,
                    style: context.bullType.body,
                    color: context.bull.error,
                  ),
                ),
                BullInlineTextButton(
                  onPressed: retry,
                  child: BullText(
                    context.loc.retry,
                    style: context.bullType.label,
                  ),
                ),
              ],
            ),
    );
  }
}
