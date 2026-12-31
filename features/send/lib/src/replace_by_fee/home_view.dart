import 'package:send_pages/send_pages.dart'
    show ReplaceByFeeIssue, ReplaceByFeePage, ReplaceByFeeRateWarning;
import 'package:bull_ui/bull_ui.dart' show BullSupportButton;
import 'package:fees/fees.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:send/src/replace_by_fee/domain/fee_entity.dart';
import 'package:send/src/replace_by_fee/domain/replace_by_fee_failure.dart';
import 'package:send/src/replace_by_fee/domain/replacement_target.dart';
import 'package:send/src/replace_by_fee/presentation/cubit.dart';
import 'package:send/src/replace_by_fee/presentation/state.dart';

class ReplaceByFeeHomeView extends StatefulWidget {
  final ReplacementTarget tx;

  const ReplaceByFeeHomeView({super.key, required this.tx});

  @override
  State<ReplaceByFeeHomeView> createState() => _ReplaceByFeeHomeViewState();
}

class _ReplaceByFeeHomeViewState extends State<ReplaceByFeeHomeView> {
  final FocusNode _feeNode = FocusNode();

  @override
  void dispose() {
    _feeNode.dispose();
    super.dispose();
  }

  // Deliberate product choice: drafts sent to the support team stay in
  // English so support triages in one canonical language. The localized
  // swap draft (order_swap_under_review_card.dart) predates this decision.
  String _manipulatedTxSupportMessage() =>
      'Manipulated transaction warning (fee bump blocked).\n'
      'The app refused to accelerate a transaction because its signatures '
      'failed verification. This usually means the Electrum server replaced '
      'the original transaction (GHSA-6jp4-8v48-cc5v).\n'
      'Txid: ${widget.tx.txId}';

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ReplaceByFeeCubit, ReplaceByFeeState>(
      builder: (context, state) {
        final cubit = context.read<ReplaceByFeeCubit>();
        final failure = state.failure;
        final selected = state.newFeeRate;
        final fastest = state.fastestFeeRate;
        final floor = widget.tx.feeFloorSatPerKwu(state.minRelay);
        final prefill = widget.tx.prefilledFeeRate(state.minRelay);
        final customSelected =
            state.customFeeBelowFloor || selected?.type == FeeType.custom;

        RelativeFee? parseRate(String input) {
          final text = input.trim();
          if (!RegExp(r'^\d*(\.\d{0,2})?$').hasMatch(text)) return null;
          final rate = double.tryParse(text);
          return rate == null || !(rate * 250).isFinite
              ? null
              : NetworkFee.relativeFromSatPerVbyte(rate);
        }

        bool clearsFloor(RelativeFee rate) => rate.satPerKwu >= floor;
        final validRate =
            selected != null &&
            !state.customFeeBelowFloor &&
            clearsFloor(selected.feeRate);

        return ReplaceByFeePage(
          key: ValueKey(widget.tx.txId),
          originalSatPerVbyte: widget.tx.feeSat / widget.tx.vsize,
          onBack: () => context.pop(),
          loading: selected == null && failure == null,
          options: selected == null || fastest == null
              ? null
              : (
                  fastestSatPerVbyte: fastest.feeRate.satPerVbyte,
                  fastestSelected: !customSelected,
                  onSelectFastest: () => cubit.onChangeFee(fastest),
                  customFee: (
                    initialValue: (customSelected ? selected.feeRate : prefill)
                        .satPerVbyte
                        .toStringAsFixed(2)
                        .replaceFirst(RegExp(r'\.?0+$'), ''),
                    minimumRate:
                        NetworkFeeRelayPolicy.minimumEditableSatPerVbyte(floor)
                            .toStringAsFixed(2),
                    selected: customSelected,
                    focusNode: _feeNode,
                    previewFor: (input) {
                      final rate = parseRate(input);
                      if (rate == null) return null;
                      return (
                        satPerVbyte: rate.satPerVbyte,
                        warning: !clearsFloor(rate)
                            ? ReplaceByFeeRateWarning.belowFloor
                            : rate.satPerKwu < 250
                            ? ReplaceByFeeRateWarning.subSatoshi
                            : null,
                      );
                    },
                    onChanged: (raw) {
                      final rate = parseRate(raw);
                      if (rate == null || !clearsFloor(rate)) {
                        cubit.markCustomFeeBelowFloor();
                        return;
                      }
                      cubit.onChangeFee(
                        FeeEntity(type: FeeType.custom, feeRate: rate),
                      );
                    },
                  ),
                ),
          onBroadcast: validRate ? cubit.broadcast : null,
          error: switch (failure) {
            ReplaceByFeeSpendBlockedFailure(busy: true) =>
              ReplaceByFeeIssue.busy,
            ReplaceByFeeSpendBlockedFailure() =>
              ReplaceByFeeIssue.awaitingObservation,
            ReplaceByFeeNoFeeRateSelectedFailure() =>
              ReplaceByFeeIssue.noRateSelected,
            ReplaceByFeeFeeRateTooLowFailure() => ReplaceByFeeIssue.rateTooLow,
            ReplaceByFeeManipulatedTransactionFailure() =>
              ReplaceByFeeIssue.manipulated,
            ReplaceByFeeUnverifiableTransactionFailure() =>
              ReplaceByFeeIssue.unverifiable,
            ReplaceByFeeNetworkFeesFailure() ||
            ReplaceByFeeUnexpectedFailure() => ReplaceByFeeIssue.unexpected,
            null when selected != null && fastest == null =>
              ReplaceByFeeIssue.unexpected,
            null when selected != null && !customSelected && !validRate =>
              ReplaceByFeeIssue.rateTooLow,
            null => null,
          },
          support: failure is ReplaceByFeeManipulatedTransactionFailure
              ? (label) => BullSupportButton.big(
                  label: label,
                  message: _manipulatedTxSupportMessage(),
                )
              : null,
        );
      },
    );
  }
}
