import 'package:send_pages/send_pages.dart'
    show ConsolidationPage, ConsolidationPageStatus;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:send/src/consolidation/presentation/consolidation_cubit.dart';
import 'package:send/src/consolidation/presentation/consolidation_state.dart';

class ConsolidationView extends StatefulWidget {
  const ConsolidationView({super.key, required this.selectBalanceSat});

  final int? Function(BuildContext, String) selectBalanceSat;

  @override
  State<ConsolidationView> createState() => _ConsolidationViewState();
}

class _ConsolidationViewState extends State<ConsolidationView> {
  ({String walletId, int? balance})? _lastReview;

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
        final balanceSat = switch ((status, _lastReview)) {
          (ConsolidationPageStatus.success, _) => null,
          (
            ConsolidationPageStatus.broadcasting,
            (:final walletId, :final balance?),
          )
              when walletId == state.walletId =>
            balance,
          _ => widget.selectBalanceSat(context, state.walletId),
        };
        // Keep the reviewed amount visible even if sync changes the wallet
        // balance while a batch is being broadcast.
        if (status == ConsolidationPageStatus.review ||
            status == ConsolidationPageStatus.failed) {
          _lastReview = (walletId: state.walletId, balance: balanceSat);
        }
        final feeSat = state.feeSat;
        final cubit = context.read<ConsolidationCubit>();
        return ConsolidationPage(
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
