import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullSupportButton;
import 'package:fees/fees.dart';
import 'package:fees_feature/fee_ui.dart' show feesCopy;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:send/src/replace_by_fee/domain/fee_entity.dart';
import 'package:send/src/replace_by_fee/domain/replace_by_fee_failure.dart';
import 'package:send/src/replace_by_fee/domain/replacement_target.dart';
import 'package:send/src/replace_by_fee/presentation/cubit.dart';
import 'package:send/src/replace_by_fee/presentation/replace_by_fee_failure_l10n.dart';
import 'package:send/src/replace_by_fee/presentation/state.dart';
import 'package:send/src/send_localizations.dart';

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
        final loc = context.loc;
        final feeCopy = feesCopy(
          Localizations.localeOf(context).toLanguageTag(),
        );
        final failure = state.failure;
        final selected = state.newFeeRate;
        final fastest = state.fastestFeeRate;

        RelativeFee? parseRate(String input) {
          final rate = double.tryParse(input.trim());
          return rate == null || !(rate * 250).isFinite
              ? null
              : NetworkFee.relativeFromSatPerVbyte(rate);
        }

        bool clearsFloor(RelativeFee rate) =>
            rate.aboveMinRelay(floorSatPerKwu: state.minRelay?.satPerKwu);

        return ReplaceByFeePage(
          title: loc.replaceByFeeScreenTitle,
          doneLabel: loc.doneButton,
          originalTitle: loc.replaceByFeeOriginalTransactionTitle,
          originalRate: loc.replaceByFeeFeeRateDisplay(
            (widget.tx.feeSat / widget.tx.vsize).toStringAsFixed(1),
          ),
          broadcastLabel: loc.replaceByFeeBroadcastButton,
          backLabel: MaterialLocalizations.of(context).backButtonTooltip,
          onBack: () => context.pop(),
          loading: selected == null && failure == null,
          options: selected == null || fastest == null
              ? null
              : (
                  fastestTitle: loc.replaceByFeeFastestTitle,
                  fastestDescription: loc.replaceByFeeFastestDescription,
                  fastestRate: loc.replaceByFeeFeeRateDisplay(
                    fastest.feeRate.satPerVbyte.toStringAsFixed(1),
                  ),
                  fastestSelected: selected.type == FeeType.fastest,
                  onSelectFastest: () => cubit.onChangeFee(fastest),
                  customFee: (
                    title: feeCopy.sendCustomFee,
                    hint: feeCopy.sendEnterRelativeFee,
                    suffix: feeCopy.sendSatsPerVB,
                    initialValue: selected.feeRate.satPerVbyte
                        .toStringAsFixed(2)
                        .replaceFirst(RegExp(r'\.?0+$'), ''),
                    selected: selected.type == FeeType.custom,
                    focusNode: _feeNode,
                    previewRateFor: (input) {
                      final rate = parseRate(input);
                      return rate == null
                          ? null
                          : '${rate.satPerVbyte} ${feeCopy.sendSatsPerVB}';
                    },
                    warningFor: (input) {
                      final rate = parseRate(input);
                      if (rate == null) return null;
                      if (!clearsFloor(rate)) {
                        return (
                          message: feeCopy.sendBelowMinFeeRateError,
                          belowFloor: true,
                        );
                      }
                      return rate.satPerKwu < 250
                          ? (
                              message: feeCopy.sendSubSatVbyteWarning,
                              belowFloor: false,
                            )
                          : null;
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
          onBroadcast: cubit.broadcast,
          error:
              failure?.toTranslated(context) ??
              (selected != null && fastest == null
                  ? loc.oopsSomethingWentWrong
                  : null),
          support: failure is ReplaceByFeeManipulatedTransactionFailure
              ? BullSupportButton.big(
                  label: loc.replaceByFeeReportToSupport,
                  message: _manipulatedTxSupportMessage(),
                )
              : null,
        );
      },
    );
  }
}
