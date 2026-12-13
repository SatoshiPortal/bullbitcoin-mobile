import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter/widgets.dart';

/// The text of a failed read of a step. Never English-only: every case has
/// its key.
extension ReadProblemL10n on ReadProblem {
  String toTranslated(BuildContext context) => switch (this) {
    ReadProblemUnreachable(isNetwork: true) => context.loc.exchangeErrorNetwork,
    ReadProblemUnreachable() ||
    ReadProblemMissing() ||
    ReadProblemMalformed() => context.loc.exchangeStepReadFailed,
  };
}

/// The text of a write that the exchange refused, that never left the app,
/// or that a re-read showed was not applied.
extension WriteProblemL10n on WriteProblem {
  String toTranslated(BuildContext context) => switch (this) {
    WriteProblemRefused(:final reason) => reason.toTranslated(context),
    WriteProblemNotSent() => context.loc.exchangeStepNotSent,
    WriteProblemNotApplied() => context.loc.exchangeStepNotApplied,
  };
}

extension ExchangeRefusalL10n on ExchangeRefusal {
  String toTranslated(BuildContext context) => switch (this) {
    OrderLimitRefusal(
      limit: ExchangeOrderLimit(
        bound: ExchangeOrderAmountBound.minimum,
        :final amount,
        :final currency,
      ),
    ) =>
      context.loc.exchangeOrderBelowMinimum(amount.toString(), currency.code),
    OrderLimitRefusal(
      limit: ExchangeOrderLimit(
        bound: ExchangeOrderAmountBound.maximum,
        :final amount,
        :final currency,
      ),
    ) =>
      context.loc.exchangeOrderAboveMaximum(amount.toString(), currency.code),
    PayeeInactiveRefusal() => context.loc.exchangePayeeInactive,
    FieldValidationRefusal(:final fields) => _translateFieldValidation(
      context,
      fields,
    ),
    GenericRefusal() => context.loc.exchangeStepWriteRefused,
  };
}

bool _isAddressField(String field) =>
    field == 'address' ||
    field.endsWith('.address') ||
    field == 'toAddress' ||
    field == 'bitcoinAddress' ||
    field == 'payoutAddress';

String _translateFieldValidation(
  BuildContext context,
  Map<String, String> fields,
) {
  if (fields.isEmpty) return context.loc.exchangeStepWriteRefused;
  if (fields.keys.any(_isAddressField)) {
    return context.loc.exchangeStepInvalidAddress;
  }
  return context.loc.exchangeStepInvalidFields(fields.keys.join(', '));
}

/// Why the account's write gate refused a money-moving write.
extension WriteGateRefusalL10n on WriteGateRefusal {
  String toTranslated(BuildContext context) => switch (this) {
    WriteGateBusy() => context.loc.exchangeWriteGateBusy,
  };
}
