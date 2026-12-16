import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../send_localizations.dart';
import 'presentation/signed_review.dart';
import 'presentation/transaction_review_cubit.dart';
import 'presentation/transaction_review_failure_l10n.dart';
import 'presentation/transaction_review_state.dart';

/// Facts below the signed-transaction page's own navigation and actions.
class TransactionReviewView extends StatelessWidget {
  final String? fromLabel;
  final String? toLabel;
  final String? fiatAmount;
  final Widget? feePriorityWidget;
  final Widget? topWidget;

  const TransactionReviewView({
    super.key,
    this.fromLabel,
    this.toLabel,
    this.fiatAmount,
    this.feePriorityWidget,
    this.topWidget,
  });

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<TransactionReviewCubit, TransactionReviewState>(
        builder: (context, state) => switch (state) {
          TransactionReviewInitial() => const BroadcastTransactionReview(
            initial: true,
          ),
          TransactionReviewLoading() => BroadcastTransactionReview(
            loading: true,
            loadingLabel: context.loc.coreScreensResolvingInputs,
          ),
          TransactionReviewLoaded(:final transaction) => _loaded(
            context,
            SignedReview(context, transaction),
          ),
          TransactionReviewErrorState(:final failure) =>
            BroadcastTransactionReview(
              errorMessage: failure.toTranslated(context),
            ),
        },
      );

  Widget _loaded(BuildContext context, SignedReview review) =>
      BroadcastTransactionReview(
        topWidget: topWidget,
        hero: review.hero(fiat: fiatAmount),
        rows: [
          for (final row in review.rows(fromLabel: fromLabel, toLabel: toLabel))
            if (row case BullDetailsTableItem(
              :final label,
              :final displayValue?,
              displayWidget: null,
              copyValue: null,
              expandableChild: null,
              onValueTap: null,
            ))
              BroadcastReviewTextRow(label: label, displayValue: displayValue)
            else
              BroadcastReviewWidgetRow(row),
        ],
        feePriorityWidget: feePriorityWidget,
        outputsExceedInputsWarning: review.transaction.outputsExceedInputs
            ? context.loc.coreScreensOutputsExceedInputs
            : null,
        changeOutputUnknownWarning: !review.transaction.hasChange
            ? context.loc.coreScreensChangeOutputUnknown
            : null,
      );
}
