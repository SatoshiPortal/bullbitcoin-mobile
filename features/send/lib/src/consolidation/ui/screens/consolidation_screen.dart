import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;
import 'package:send/src/consolidation/presentation/consolidation_cubit.dart';
import 'package:send/src/consolidation/presentation/consolidation_state.dart';
import 'package:send/src/send_localizations.dart';

class ConsolidationScreen extends StatelessWidget {
  const ConsolidationScreen({super.key, required this.selectBalanceSat});

  final int? Function(BuildContext, String) selectBalanceSat;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ConsolidationCubit, ConsolidationState>(
      builder: (context, state) {
        final status = switch (state.status) {
          ConsolidationStatus.idle => ConsolidationPageStatus.review,
          ConsolidationStatus.failed => ConsolidationPageStatus.failed,
          ConsolidationStatus.broadcasting =>
            ConsolidationPageStatus.broadcasting,
          ConsolidationStatus.success => ConsolidationPageStatus.success,
        };
        final reviewing =
            status == ConsolidationPageStatus.review ||
            status == ConsolidationPageStatus.failed;
        final balanceSat = reviewing
            ? selectBalanceSat(context, state.walletId)
            : null;
        final feeSat = state.feeSat;
        final cubit = context.read<ConsolidationCubit>();
        final loc = context.loc;

        return ConsolidationPage(
          copy: (
            title: loc.consolidationScreenTitle,
            description: loc.consolidationScreenDescription,
            unavailable: loc.walletLoadFailed,
            failedTitle: loc.consolidationFailedTitle,
            failedBody: loc.consolidationFailedBody,
            outputs: loc.consolidationRowOutputs,
            amount: loc.consolidationRowAmount,
            networkFees: loc.consolidationRowNetworkFees,
            transactions: loc.consolidationRowTransactions,
            inProgress: loc.consolidationInProgress,
            successTitle: loc.consolidationSuccessTitle,
            successBody: loc.consolidationSuccessBody,
            done: loc.consolidationDone,
          ),
          status: status,
          review: balanceSat == null
              ? null
              : (
                  amount: FormatAmount.sats(balanceSat),
                  fee: feeSat == null ? null : FormatAmount.sats(feeSat),
                  outputs: state.utxoCount,
                  transactions: state.transactionCount,
                ),
          onSubmit: cubit.canSubmit ? cubit.consolidate : null,
          onBack: () => Navigator.of(context).maybePop(),
        );
      },
    );
  }
}
