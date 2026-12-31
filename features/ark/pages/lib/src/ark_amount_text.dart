import 'package:bull_ui/bull_ui.dart';
import 'package:intl/intl.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import 'ark_l10n.dart' show arkLocalizationsOf;

/// Whole sats with ASCII digits grouped by the app language's separator.
String arkSatsMagnitude(BuildContext context, BigInt sats) {
  final separator = NumberFormat.decimalPattern(
    Localizations.localeOf(context).toString(),
  ).symbols.GROUP_SEP;
  return sats.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => separator,
  );
}

/// Whole sats with the unit, as the Ark screens show a balance.
String arkSatsText(BuildContext context, BigInt sats) =>
    arkLocalizationsOf(context)
        .arkWalletBalance(arkSatsMagnitude(context, sats));

/// A movement amount: hidden by the privacy setting, unknown, or its sats.
String arkObservedSatsText(
  BuildContext context,
  BigInt? sats, {
  required bool hidden,
}) {
  final loc = arkLocalizationsOf(context);
  if (hidden) return loc.arkHiddenAmount;
  if (sats == null) return loc.arkUnknown;
  return arkSatsText(context, sats);
}

/// A standalone observed sats value rendered with [BullAmountText] when known
/// and visible, or plain [Text] when hidden or unknown.
Widget arkObservedSatsWidget(
  BuildContext context,
  BigInt? sats, {
  required bool hidden,
  required TextStyle style,
  TextAlign? textAlign,
}) {
  if (hidden || sats == null) {
    return Text(
      arkObservedSatsText(context, sats, hidden: hidden),
      style: style,
      textAlign: textAlign,
    );
  }
  return BullAmountText(
    amount: arkSatsMagnitude(context, sats),
    unit: BitcoinUnit.sats.code,
    style: style,
    textAlign: textAlign,
    semanticsLabel: arkSatsText(context, sats),
  );
}

/// A reviewed amount with its sign: hidden by the privacy setting, and never
/// signed when it is zero.
String arkSignedSatsText(
  BuildContext context,
  BigInt sats,
  BullAmountSign sign, {
  required bool hidden,
}) {
  if (hidden) return arkLocalizationsOf(context).arkHiddenAmount;
  return bullSignedAmount(
    arkSatsText(context, sats),
    sats == BigInt.zero ? BullAmountSign.none : sign,
  );
}

Widget arkDebitValue(
  BuildContext context,
  BigInt sats, {
  required bool hidden,
  TextStyle? style,
}) {
  final label = arkSignedSatsText(
    context,
    sats,
    BullAmountSign.debit,
    hidden: hidden,
  );
  if (hidden) return Text(label, style: style, textAlign: TextAlign.end);
  return BullAmountText(
    amount: bullSignedAmount(
      arkSatsMagnitude(context, sats),
      sats == BigInt.zero ? BullAmountSign.none : BullAmountSign.debit,
    ),
    unit: BitcoinUnit.sats.code,
    semanticsLabel: label,
    style: style,
    textAlign: TextAlign.end,
  );
}
