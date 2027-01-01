import 'package:ark_pages/ark_pages.dart';
import 'package:bull_pricer/bull_pricer.dart' show BitcoinPrice;
import 'package:bull_ui/bull_ui.dart';
import 'package:intl/intl.dart';
import 'package:primitives/primitives.dart';

import 'domain/ark_fee_breakdown.dart';

/// Locale-aware satoshi text, preserving the integer without floating conversion.
String formatArkSats(BuildContext context, Sats amount) =>
    context.loc.walletBalance(formatArkSatsMagnitude(context, amount));

String formatArkSatsMagnitude(BuildContext context, Sats amount) =>
    arkSatsMagnitude(context, amount.value);

bool arkAmountsVisible(BuildContext context) {
  final preferences = BullAmountScope.maybeOf(context)?.snapshot;
  return preferences != null && preferences.isReady && !preferences.hideAmounts;
}

/// Passive observations follow the app's amount privacy preference.
String formatArkObservedSats(
  BuildContext context,
  Sats? amount, {
  bool withUnit = true,
}) {
  if (!arkAmountsVisible(context)) return context.loc.hiddenAmount;
  if (amount == null) return context.loc.unknown;
  return withUnit ? formatArkSats(context, amount) : amount.value.toString();
}

/// An amount that may be below zero, with its sign.
String formatArkSignedSats(BuildContext context, BigInt sats) =>
    arkAmountsVisible(context)
    ? bullSignedAmount(
        formatArkSats(context, Sats(sats.abs())),
        sats.isNegative ? BullAmountSign.debit : BullAmountSign.none,
      )
    : context.loc.hiddenAmount;

String arkDetailsDebit(BuildContext context, Sats amount) =>
    arkAmountsVisible(context)
    ? bullSignedAmount(formatArkSats(context, amount), BullAmountSign.debit)
    : context.loc.hiddenAmount;

/// One fee link for all known components of an Ark payment.
class ArkDetailsFee extends StatelessWidget {
  final ArkFeeBreakdown breakdown;
  final List<BullFeeLine> afterTotal;

  const ArkDetailsFee({
    super.key,
    required this.breakdown,
    this.afterTotal = const [],
  });

  @override
  Widget build(BuildContext context) {
    if (breakdown.components.isEmpty) return const SizedBox.shrink();
    final label = context.loc.txDetailsFees;
    final value = arkDetailsDebit(context, breakdown.total);
    return BullDetailsTableItem(
      label: label,
      mutedLabel: true,
      singleLineLabel: true,
      displayWidget: BullTextLink(
        text: value,
        textAlign: TextAlign.end,
        semanticsLabel: '$label: $value',
        onTap: () =>
            showArkDetailsFees(context, breakdown, afterTotal: afterTotal),
      ),
    );
  }
}

Future<void> showArkDetailsFees(
  BuildContext context,
  ArkFeeBreakdown breakdown, {
  String Function(Sats)? formatFee,
  List<BullFeeLine> afterTotal = const [],
}) {
  final loc = context.loc;
  final display = formatFee ?? (value) => arkDetailsDebit(context, value);
  return BullBottomSheet.show<void>(
    context: context,
    child: BullFeeSheet(
      title: loc.txDetailsFeeDetails,
      rows: [
        for (final component in breakdown.components)
          BullFeeLine(
            label: switch (component.kind) {
              ArkFeeKind.network => loc.txDetailsNetworkFee,
              ArkFeeKind.boarding => loc.boardArkFee,
              ArkFeeKind.transaction => loc.movementFee,
            },
            value: display(component.amount),
          ),
      ],
      total: BullFeeLine(
        label: loc.txDetailsTotalFees,
        value: display(breakdown.total),
      ),
      afterTotal: afterTotal,
      explanation: loc.txDetailsFeeExplanation,
    ),
  );
}

/// The fiat equivalent from the host's network-scoped price observation, as
/// the raw value and currency the pages format.
/// Null while the price is unknown, amounts are hidden, or the value cannot be
/// computed.
ArkFiat? arkFiat(BuildContext context, Sats amount, BitcoinPrice? price) {
  if (price == null || !arkAmountsVisible(context)) return null;
  final value = price.fiatValueOf(amount.value);
  if (!value.isFinite) return null;
  return ArkFiat(value: value, currencyCode: price.currency.code);
}

/// [arkFiat] formatted for a view that still builds its own text.
String? arkFiatText(
  BuildContext context,
  Sats amount,
  BitcoinPrice? price, {
  bool approximate = false,
}) => arkFiat(context, amount, price)?.text(context, approximate: approximate);

/// The signed hero of a Detail view; no number is rendered for an unknown leg.
class ArkDetailsAmount extends StatelessWidget {
  final Sats amount;
  final BullAmountSign sign;
  final BitcoinPrice? price;
  final String? qualifier;

  const ArkDetailsAmount({
    super.key,
    required this.amount,
    required this.sign,
    this.price,
    this.qualifier,
  });

  @override
  Widget build(BuildContext context) {
    final visible = arkAmountsVisible(context);
    return ArkDetailsAmountHero(
      amount: visible
          ? NumberFormat.decimalPattern(bullDateLocale(context))
                .format(amount.value.toInt())
          : context.loc.hiddenAmount,
      unit: BitcoinUnit.sats.code.toUpperCase(),
      sign: visible ? sign : BullAmountSign.none,
      fiat: arkFiat(context, amount, price),
      status: qualifier,
    );
  }
}

class ArkFiatAmount extends StatelessWidget {
  final Sats amount;
  final BitcoinPrice? price;
  final Color? color;

  /// Renders the equivalent inside an outlined chip, as on a balance hero.
  final bool chip;

  /// Prefixes the equivalent with "~", as for an amount still being edited.
  final bool approximate;

  const ArkFiatAmount({
    super.key,
    required this.amount,
    required this.price,
    this.color,
    this.chip = false,
    this.approximate = false,
  });

  @override
  Widget build(BuildContext context) {
    final fiat = arkFiat(context, amount, price);
    if (fiat == null) return const SizedBox.shrink();
    return ArkFiatEquivalent(
      value: fiat,
      approximate: approximate,
      color: color,
      chip: chip,
    );
  }
}
