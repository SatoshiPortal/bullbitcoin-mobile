import 'package:bull_ui/bull_ui.dart';
import 'package:send_pages/send_pages.dart' show BroadcastTransactionReview;
import 'package:flutter_bloc/flutter_bloc.dart';

import 'presentation/signed_review.dart';
import 'presentation/transaction_review_cubit.dart';
import 'presentation/transaction_review_failure_l10n.dart';
import 'presentation/transaction_review_state.dart';

/// Facts below the signed-transaction page's own navigation and actions.
class TransactionReviewView extends StatelessWidget {
  final Widget? feePriorityWidget;
  final Widget? topWidget;

  const TransactionReviewView({
    super.key,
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
          TransactionReviewLoading() => const BroadcastTransactionReview(
            loading: true,
          ),
          TransactionReviewLoaded(:final transaction) => _loaded(
            SignedReview(context, transaction),
          ),
          TransactionReviewErrorState(:final failure) =>
            BroadcastTransactionReview(issue: failure.issue),
        },
      );

  Widget _loaded(SignedReview review) => BroadcastTransactionReview(
    topWidget: topWidget,
    details: review.details(),
    feePriorityWidget: feePriorityWidget,
    outputsExceedInputs: review.transaction.outputsExceedInputs,
    changeOutputUnknown: !review.transaction.hasChange,
  );
}
