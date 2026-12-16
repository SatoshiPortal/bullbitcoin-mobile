import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullCountdown, BullText, BullThemeX, BullTypographyX, Gap;
import 'package:clock/clock.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/presentation/transaction_failure_l10n.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';

/// Whether a Payjoin sender has something to recover: its retained proposal is
/// paused (the inputs remain reserved and only a retry of the same proposal can
/// continue), or the fallback is imminent and a countdown is due.
bool payjoinSenderRecoveryVisible(PayjoinSenderSession payjoin) {
  if (payjoin.spendFailure != null) return true;
  return payjoin.isOngoing &&
      payjoin.canManuallyBroadcastOriginal &&
      payjoin.expiresAt.difference(clock.now()) <= const Duration(hours: 1);
}

/// Recovery of a Payjoin this wallet sends: the paused reason, the retry of the
/// same retained proposal and the imminent fallback countdown.
///
/// The Send page owned all of it while it stayed on screen; the handoff replaces
/// that page with these details, so without this a paused proposal could never
/// be retried again and the fallback deadline would go unsaid.
class PayjoinSenderRecovery extends StatelessWidget {
  final PayjoinSenderSession payjoin;

  /// Whether to explain the pause in place. The Status view sets this off: its
  /// animation already states the payment status, and the reason belongs to the
  /// details beside the retry.
  final bool showReason;
  final bool showRetry;

  const PayjoinSenderRecovery({
    super.key,
    required this.payjoin,
    this.showReason = true,
    this.showRetry = true,
  });

  @override
  Widget build(BuildContext context) {
    final retrying = context.select(
      (TransactionDetailsCubit cubit) => cubit.state.isRetryingPayjoinProposal,
    );
    final failure = context.select(
      (TransactionDetailsCubit cubit) =>
          cubit.state.payjoinProposalRetryFailure,
    );
    final paused = payjoin.spendFailure != null;
    final fallbackDue =
        payjoin.isOngoing &&
        payjoin.canManuallyBroadcastOriginal &&
        payjoin.expiresAt.difference(clock.now()) <= const Duration(hours: 1);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (paused && showReason) ...[
          BullText(
            failure?.toTranslated(context) ??
                context.loc.transactionPayjoinPaused,
            style: context.bullType.body,
            maxLines: 10,
          ),
          const Gap(16),
        ],
        if (showRetry && paused && payjoin.canRetryProposal)
          BullButton.secondary(
            uppercase: true,
            onPressed: retrying
                ? null
                : () => context
                      .read<TransactionDetailsCubit>()
                      .retryPayjoinProposal(),
            label: context.loc.retry,
          ),
        if (fallbackDue) ...[
          if (paused) const Gap(8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: BullText(
                  context.loc.transactionPayjoinFallbackCountdown,
                  style: context.bullType.body,
                  color: context.bull.secondary,
                  maxLines: 3,
                ),
              ),
              const Gap(4),
              BullCountdown(until: payjoin.expiresAt),
            ],
          ),
        ],
      ],
    );
  }
}
