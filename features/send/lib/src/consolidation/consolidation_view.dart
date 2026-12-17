import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show Intl;
import 'package:send/src/consolidation/presentation/consolidation_cubit.dart';
import 'package:send/src/consolidation/presentation/consolidation_state.dart';

class ConsolidationView extends StatelessWidget {
  const ConsolidationView({super.key, required this.selectBalanceSat});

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
        return ConsolidationPage(
          // Preserve the locale used by the existing amount display.
          amountLocale: Intl.getCurrentLocale(),
          status: status,
          review: balanceSat == null
              ? null
              : (
                  amountSat: balanceSat,
                  feeSat: feeSat,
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
