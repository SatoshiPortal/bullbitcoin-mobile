import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/bull_ui.dart' show BullCountdown, BullTypographyX;
import 'package:clock/clock.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:transactions/src/presentation/blocs/transaction_details/transaction_details_cubit.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';
import 'package:transactions/src/widgets/status_action_failure.dart';

/// What a Payjoin adds under its payment status: in a send's last hour, the
/// countdown to the app settling it as a regular payment by itself, and why
/// the action the user just took on it failed.
class PayjoinStatusNotes extends StatelessWidget {
  final PayjoinSession payjoin;

  const PayjoinStatusNotes({super.key, required this.payjoin});

  @override
  Widget build(BuildContext context) {
    final failure = context.select(
      (TransactionDetailsCubit cubit) =>
          cubit.state.payjoinProposalRetryFailure ??
          cubit.state.payjoinBroadcastFailure,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        if (_countsDown)
          Text.rich(
            TextSpan(
              text: '${context.loc.transactionPayjoinFallbackCountdown} ',
              children: [
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: BullCountdown(
                    until: payjoin.expiresAt,
                    textStyle: context.bullType.body,
                  ),
                ),
              ],
            ),
            style: context.bullType.body,
          ),
        if (failure != null) StatusActionFailure(failure),
      ],
    );
  }

  bool get _countsDown =>
      payjoin is PayjoinSenderSession &&
      payjoin.isOngoing &&
      payjoin.canManuallyBroadcastOriginal &&
      payjoin.expiresAt.difference(clock.now()) <= const Duration(hours: 1);
}
