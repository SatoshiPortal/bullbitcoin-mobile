import 'package:bull_ui/bull_ui.dart';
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(BullSpacing.page),
    child: BlocBuilder<TransactionReviewCubit, TransactionReviewState>(
      builder: (context, state) => switch (state) {
        TransactionReviewInitial() => const SizedBox.shrink(),
        TransactionReviewLoading() => Semantics(
          label: context.loc.coreScreensResolvingInputs,
          liveRegion: true,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: BullSpacing.md,
            children: [
              BullShimmerLine(width: 190, height: 44),
              BullShimmerLine(),
              BullShimmerLine(),
              BullShimmerLine(),
            ],
          ),
        ),
        TransactionReviewLoaded(:final transaction) => _loaded(
          context,
          SignedReview(context, transaction),
        ),
        TransactionReviewErrorState(:final failure) => BullNotice(
          body: failure.toTranslated(context),
          tone: BullNoticeTone.error,
          tinted: true,
        ),
      },
    ),
  );

  Widget _loaded(BuildContext context, SignedReview review) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (topWidget case final widget?) ...[widget, const Gap(BullSpacing.md)],
      review.hero(fiat: fiatAmount),
      const Gap(BullSpacing.lg),
      BullDetailsTable(
        framed: false,
        items: review.rows(fromLabel: fromLabel, toLabel: toLabel),
      ),
      ?feePriorityWidget,
      if (review.transaction.outputsExceedInputs) ...[
        const Gap(BullSpacing.md),
        BullNotice(
          body: context.loc.coreScreensOutputsExceedInputs,
          tone: BullNoticeTone.error,
          tinted: true,
        ),
      ],
      if (!review.transaction.hasChange) ...[
        const Gap(BullSpacing.md),
        BullNotice(body: context.loc.coreScreensChangeOutputUnknown),
      ],
    ],
  );
}
