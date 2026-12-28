import 'package:bull_ui/bull_ui.dart' show BullAmountSign, bullSignedAmount;
import 'package:swap_pages/swap_pages.dart'
    show
        SwapAmountBelowMinimum,
        SwapAmountError,
        SwapAmountInsufficientFunds,
        SwapFeeItem,
        SwapFeeLineKind;
import 'package:primitives/primitives.dart' show FormatAmount;

// Synthetic destinations with intentionally invalid checksums. Only the
// Atlas allowlist recognizes them; they must never be payable.
const swapDemoBitcoinAddress = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3tq';
const swapDemoLiquidAddress =
    'lq1qq0r7uz2f8csrfnr2a4pseszaugm4fefuf6kr0sw0vpk4p5uvfe9yvtg8w8ayllvg7hd39dk6wsma6jvcwyd8sfyk485w2528q';
const swapDemoInvalidAddress = 'not-an-address';
const swapDemoCadPerBitcoin = 100000.0;
final swapDemoQuoteTime = DateTime.utc(2026, 12, 16, 14, 32);
const swapDemoFiatRates = <String, double>{
  'USD': 74000,
  'CAD': swapDemoCadPerBitcoin,
  'MXN': 1350000,
  'CRC': 37000000,
  'EUR': 63000,
  'ARS': 105000000,
  'COP': 300000000,
};

/// One offline quote carried from amount entry to review and transaction details.
///
/// Every amount is a fixed demo value: the atlas never computes a quote.
final class SwapQuoteFixture {
  const SwapQuoteFixture({
    required this.amount,
    required this.fromLiquid,
    required this.receiveExact,
    required this.claimFee,
    required this.serverFee,
    required this.providerFee,
    required this.lockupAmount,
    required this.debit,
    required this.credit,
    required this.totalFees,
    required this.adjustedCredit,
    required this.adjustedTotalFees,
    this.rbf = true,
    this.externalAddress,
    this.conversion,
  });

  static const double providerFeePercent = 0.25;

  final int amount;
  final bool fromLiquid;
  final bool receiveExact;
  final bool rbf;
  final String? externalAddress;
  final String? conversion;
  final int claimFee;
  final int serverFee;
  final int providerFee;
  final int lockupAmount;
  final int debit;
  final int credit;
  final int totalFees;
  final int adjustedCredit;
  final int adjustedTotalFees;

  static int balance(bool liquid) => liquid ? 275000 : 340000;
  static int lockupFee(bool liquid) => liquid ? 500 : 400;
  static int maxAmount(bool liquid) => liquid ? 274500 : 339600;
  static const minimum = 25000;
  static String address(bool fromLiquid) =>
      fromLiquid ? swapDemoBitcoinAddress : swapDemoLiquidAddress;

  String get fromWalletId => fromLiquid ? 'liquid' : 'btc';
  String get fromLabel => fromLiquid ? 'Instant payments' : 'Secure Bitcoin';
  String get destinationWallet =>
      fromLiquid ? 'Secure Bitcoin' : 'Instant payments';
  bool get external => externalAddress != null;

  SwapQuoteFixture withRbf(bool value) => SwapQuoteFixture(
    amount: amount,
    fromLiquid: fromLiquid,
    receiveExact: receiveExact,
    claimFee: claimFee,
    serverFee: serverFee,
    providerFee: providerFee,
    lockupAmount: lockupAmount,
    debit: debit,
    credit: credit,
    totalFees: totalFees,
    adjustedCredit: adjustedCredit,
    adjustedTotalFees: adjustedTotalFees,
    rbf: value,
    externalAddress: externalAddress,
    conversion: conversion,
  );

  SwapQuoteFixture withExternalAddress(String address) => SwapQuoteFixture(
    amount: amount,
    fromLiquid: fromLiquid,
    receiveExact: receiveExact,
    claimFee: claimFee,
    serverFee: serverFee,
    providerFee: providerFee,
    lockupAmount: lockupAmount,
    debit: debit,
    credit: credit,
    totalFees: totalFees,
    adjustedCredit: adjustedCredit,
    adjustedTotalFees: adjustedTotalFees,
    rbf: rbf,
    externalAddress: address,
    conversion: conversion,
  );

  List<SwapFeeItem> get feeItems => [
    (kind: SwapFeeLineKind.lockupNetworkFee, sats: lockupFee(fromLiquid)),
    (kind: SwapFeeLineKind.receiveNetworkFee, sats: claimFee),
    (kind: SwapFeeLineKind.serverNetworkFees, sats: serverFee),
    (kind: SwapFeeLineKind.transferFee, sats: providerFee),
  ];
}

/// The fixed state of the swap form for one viewer variant, with the variant
/// each control moves to. A missing target means the control is not offered.
typedef SwapDemoForm = ({
  bool fromLiquid,
  bool external,
  bool receiveExact,
  bool max,
  int amountSats,
  SwapAmountError? error,
  bool quoting,
  String? pendingQuote,
  bool unrecognizedInput,
  Map<String, String> typed,
  String unrecognized,
  String address,
  SwapQuoteFixture? quote,
  String? reverse,
  String? toggleFeeMode,
  String? selectMax,
  String? toggleTransfer,
  String? clearAddress,
  String Function(String)? editAddress,
});

const swapDemoInternalQuote = SwapQuoteFixture(
  amount: 125000,
  fromLiquid: false,
  receiveExact: false,
  claimFee: 23,
  serverFee: 178,
  providerFee: 318,
  lockupAmount: 125000,
  debit: 125400,
  credit: 124481,
  totalFees: 919,
  adjustedCredit: 124464,
  adjustedTotalFees: 936,
);
const _internalExact = SwapQuoteFixture(
  amount: 125000,
  fromLiquid: false,
  receiveExact: true,
  claimFee: 23,
  serverFee: 178,
  providerFee: 320,
  lockupAmount: 125521,
  debit: 125921,
  credit: 125000,
  totalFees: 921,
  adjustedCredit: 124983,
  adjustedTotalFees: 938,
);
const _internalMax = SwapQuoteFixture(
  amount: 339600,
  fromLiquid: false,
  receiveExact: false,
  claimFee: 23,
  serverFee: 178,
  providerFee: 864,
  lockupAmount: 339600,
  debit: 340000,
  credit: 338535,
  totalFees: 1465,
  adjustedCredit: 338518,
  adjustedTotalFees: 1482,
);
const _internal100k = SwapQuoteFixture(
  amount: 100000,
  fromLiquid: false,
  receiveExact: false,
  claimFee: 23,
  serverFee: 178,
  providerFee: 255,
  lockupAmount: 100000,
  debit: 100400,
  credit: 99544,
  totalFees: 856,
  adjustedCredit: 99527,
  adjustedTotalFees: 873,
);
const _liquid100k = SwapQuoteFixture(
  amount: 100000,
  fromLiquid: true,
  receiveExact: false,
  claimFee: 240,
  serverFee: 260,
  providerFee: 255,
  lockupAmount: 100000,
  debit: 100500,
  credit: 99245,
  totalFees: 1255,
  adjustedCredit: 99228,
  adjustedTotalFees: 1272,
);
const _internalExact100k = SwapQuoteFixture(
  amount: 100000,
  fromLiquid: false,
  receiveExact: true,
  claimFee: 23,
  serverFee: 178,
  providerFee: 257,
  lockupAmount: 100458,
  debit: 100858,
  credit: 100000,
  totalFees: 858,
  adjustedCredit: 99983,
  adjustedTotalFees: 875,
);
const _liquidExact100k = SwapQuoteFixture(
  amount: 100000,
  fromLiquid: true,
  receiveExact: true,
  claimFee: 240,
  serverFee: 260,
  providerFee: 257,
  lockupAmount: 100757,
  debit: 101257,
  credit: 100000,
  totalFees: 1257,
  adjustedCredit: 99983,
  adjustedTotalFees: 1274,
);
const _liquid = SwapQuoteFixture(
  amount: 125000,
  fromLiquid: true,
  receiveExact: false,
  claimFee: 240,
  serverFee: 260,
  providerFee: 318,
  lockupAmount: 125000,
  debit: 125500,
  credit: 124182,
  totalFees: 1318,
  adjustedCredit: 124165,
  adjustedTotalFees: 1335,
);
const _liquidExact = SwapQuoteFixture(
  amount: 125000,
  fromLiquid: true,
  receiveExact: true,
  claimFee: 240,
  serverFee: 260,
  providerFee: 321,
  lockupAmount: 125821,
  debit: 126321,
  credit: 125000,
  totalFees: 1321,
  adjustedCredit: 124983,
  adjustedTotalFees: 1338,
);
const _liquidMax = SwapQuoteFixture(
  amount: 274500,
  fromLiquid: true,
  receiveExact: false,
  claimFee: 240,
  serverFee: 260,
  providerFee: 699,
  lockupAmount: 274500,
  debit: 275000,
  credit: 273301,
  totalFees: 1699,
  adjustedCredit: 273284,
  adjustedTotalFees: 1716,
);
const _externalBitcoinToLiquid = SwapQuoteFixture(
  amount: 125000,
  fromLiquid: false,
  receiveExact: true,
  claimFee: 23,
  serverFee: 178,
  providerFee: 320,
  lockupAmount: 125521,
  debit: 125921,
  credit: 125000,
  totalFees: 921,
  adjustedCredit: 124983,
  adjustedTotalFees: 938,
  externalAddress: swapDemoLiquidAddress,
);
const _externalLiquidToBitcoin = SwapQuoteFixture(
  amount: 125000,
  fromLiquid: true,
  receiveExact: true,
  claimFee: 240,
  serverFee: 260,
  providerFee: 321,
  lockupAmount: 125821,
  debit: 126321,
  credit: 125000,
  totalFees: 1321,
  adjustedCredit: 124983,
  adjustedTotalFees: 1338,
  externalAddress: swapDemoBitcoinAddress,
);

const _externalBitcoinFee = SwapQuoteFixture(
  amount: 125000,
  fromLiquid: false,
  receiveExact: false,
  claimFee: 23,
  serverFee: 178,
  providerFee: 318,
  lockupAmount: 125000,
  debit: 125400,
  credit: 124481,
  totalFees: 919,
  adjustedCredit: 124464,
  adjustedTotalFees: 936,
  externalAddress: swapDemoLiquidAddress,
);
const _externalBitcoinMax = SwapQuoteFixture(
  amount: 339600,
  fromLiquid: false,
  receiveExact: false,
  claimFee: 23,
  serverFee: 178,
  providerFee: 864,
  lockupAmount: 339600,
  debit: 340000,
  credit: 338535,
  totalFees: 1465,
  adjustedCredit: 338518,
  adjustedTotalFees: 1482,
  externalAddress: swapDemoLiquidAddress,
);
const _externalLiquidFee = SwapQuoteFixture(
  amount: 125000,
  fromLiquid: true,
  receiveExact: false,
  claimFee: 240,
  serverFee: 260,
  providerFee: 318,
  lockupAmount: 125000,
  debit: 125500,
  credit: 124182,
  totalFees: 1318,
  adjustedCredit: 124165,
  adjustedTotalFees: 1335,
  externalAddress: swapDemoBitcoinAddress,
);
const _externalLiquidMax = SwapQuoteFixture(
  amount: 274500,
  fromLiquid: true,
  receiveExact: false,
  claimFee: 240,
  serverFee: 260,
  providerFee: 699,
  lockupAmount: 274500,
  debit: 275000,
  credit: 273301,
  totalFees: 1699,
  adjustedCredit: 273284,
  adjustedTotalFees: 1716,
  externalAddress: swapDemoBitcoinAddress,
);

/// How the amount is quoted: fees subtracted from it, an exact credit, or the
/// whole balance (MAX).
enum SwapDemoMode { fee, exact, max }

/// What the external address field holds.
enum SwapDemoAddress { empty, valid, invalid }

/// The amount typed in the form. Every transfer kind and mode but MAX offers
/// the alternatives to the default amount: none, more than the balance, below
/// the minimum, a quotable amount, that amount while it is quoted, and an input
/// no registered amount matches. MAX offers only the last one.
enum SwapDemoAmount {
  preset(null),
  zero('zero'),
  insufficient('insufficient'),
  belowMinimum('minimum'),
  hundredThousand('100k'),
  quoting('quoting'),
  unrecognized('unrecognized');

  final String? suffix;

  const SwapDemoAmount(this.suffix);
}

/// The variant name of a form. Internal transfers default to `fee` and
/// external ones to `exact`, as the app does when the transfer kind is picked,
/// so only the other modes carry a suffix.
String swapDemoVariant({
  required bool fromLiquid,
  required bool external,
  SwapDemoAddress address = SwapDemoAddress.empty,
  SwapDemoMode? mode,
  SwapDemoAmount amount = SwapDemoAmount.preset,
}) {
  final kind = external ? 'external' : 'internal';
  final chain = fromLiquid ? '-liquid' : '';
  final field = external ? '-${address.name}' : '';
  final defaultMode = external ? SwapDemoMode.exact : SwapDemoMode.fee;
  final chosen = mode ?? defaultMode;
  final suffix = chosen == defaultMode ? '' : '-${chosen.name}';
  final typed = amount.suffix == null ? '' : '-${amount.suffix}';
  return '$kind$chain$field$suffix$typed';
}

/// The quote of 100,000 sats: the external transfer of the same amount quotes
/// like the internal one, to the recognized address.
SwapQuoteFixture _quote100k(bool fromLiquid, bool external, SwapDemoMode mode) {
  final quote = switch ((fromLiquid, mode)) {
    (false, SwapDemoMode.exact) => _internalExact100k,
    (true, SwapDemoMode.exact) => _liquidExact100k,
    (true, _) => _liquid100k,
    _ => _internal100k,
  };
  return external
      ? quote.withExternalAddress(SwapQuoteFixture.address(fromLiquid))
      : quote;
}

SwapQuoteFixture? _quote(
  bool fromLiquid,
  bool external,
  SwapDemoMode mode,
  SwapDemoAmount amount,
) => switch (amount) {
  SwapDemoAmount.hundredThousand => _quote100k(fromLiquid, external, mode),
  SwapDemoAmount.zero ||
  SwapDemoAmount.insufficient ||
  SwapDemoAmount.belowMinimum ||
  SwapDemoAmount.quoting ||
  SwapDemoAmount.unrecognized => null,
  SwapDemoAmount.preset => switch ((fromLiquid, external, mode)) {
    (false, false, SwapDemoMode.fee) => swapDemoInternalQuote,
    (false, false, SwapDemoMode.exact) => _internalExact,
    (false, false, SwapDemoMode.max) => _internalMax,
    (true, false, SwapDemoMode.fee) => _liquid,
    (true, false, SwapDemoMode.exact) => _liquidExact,
    (true, false, SwapDemoMode.max) => _liquidMax,
    (false, true, SwapDemoMode.fee) => _externalBitcoinFee,
    (false, true, SwapDemoMode.exact) => _externalBitcoinToLiquid,
    (false, true, SwapDemoMode.max) => _externalBitcoinMax,
    (true, true, SwapDemoMode.fee) => _externalLiquidFee,
    (true, true, SwapDemoMode.exact) => _externalLiquidToBitcoin,
    (true, true, SwapDemoMode.max) => _externalLiquidMax,
  },
};

SwapDemoForm _form(
  bool fromLiquid,
  bool external,
  SwapDemoAddress address,
  SwapDemoMode mode,
  SwapDemoAmount amount,
) {
  // Only the transitions that keep the typed amount carry it along.
  String name({
    bool? liquid,
    bool? isExternal,
    SwapDemoAddress? field,
    SwapDemoMode? chosen,
    bool keepAmount = false,
  }) => swapDemoVariant(
    fromLiquid: liquid ?? fromLiquid,
    external: isExternal ?? external,
    address: field ?? address,
    mode: chosen ?? mode,
    amount: keepAmount ? amount : SwapDemoAmount.preset,
  );
  // A typed amount keeps the transfer kind, the recipient address and the mode.
  String typedVariant(SwapDemoAmount entered) => swapDemoVariant(
    fromLiquid: fromLiquid,
    external: external,
    address: address,
    mode: mode == SwapDemoMode.max ? SwapDemoMode.fee : mode,
    amount: entered,
  );
  // An address valid for one chain is not for the other.
  final reversed = address == SwapDemoAddress.valid
      ? SwapDemoAddress.invalid
      : address;
  final other = mode == SwapDemoMode.fee
      ? SwapDemoMode.exact
      : SwapDemoMode.fee;
  // Switching the transfer kind keeps MAX, and otherwise starts from the
  // kind's own default mode.
  final toggled = mode == SwapDemoMode.max
      ? SwapDemoMode.max
      : (external ? SwapDemoMode.fee : SwapDemoMode.exact);
  return (
    fromLiquid: fromLiquid,
    external: external,
    receiveExact: mode == SwapDemoMode.exact,
    max: mode == SwapDemoMode.max,
    amountSats: switch (amount) {
      SwapDemoAmount.zero => 0,
      SwapDemoAmount.insufficient => fromLiquid ? 275001 : 340001,
      SwapDemoAmount.belowMinimum => 24999,
      SwapDemoAmount.hundredThousand || SwapDemoAmount.quoting => 100000,
      SwapDemoAmount.unrecognized => 0,
      SwapDemoAmount.preset =>
        mode == SwapDemoMode.max
            ? SwapQuoteFixture.maxAmount(fromLiquid)
            : 125000,
    },
    error: switch (amount) {
      SwapDemoAmount.insufficient => const SwapAmountInsufficientFunds(),
      SwapDemoAmount.belowMinimum => const SwapAmountBelowMinimum(
        SwapQuoteFixture.minimum,
      ),
      _ => null,
    },
    quoting: amount == SwapDemoAmount.quoting,
    pendingQuote: amount == SwapDemoAmount.hundredThousand
        ? typedVariant(SwapDemoAmount.quoting)
        : null,
    unrecognizedInput: amount == SwapDemoAmount.unrecognized,
    typed: {
      '0': typedVariant(SwapDemoAmount.zero),
      (fromLiquid ? '275001' : '340001'): typedVariant(
        SwapDemoAmount.insufficient,
      ),
      '24999': typedVariant(SwapDemoAmount.belowMinimum),
      '100000': typedVariant(SwapDemoAmount.hundredThousand),
      '125000': typedVariant(SwapDemoAmount.preset),
    },
    unrecognized: typedVariant(SwapDemoAmount.unrecognized),
    address: switch (address) {
      SwapDemoAddress.empty => '',
      SwapDemoAddress.invalid => swapDemoInvalidAddress,
      SwapDemoAddress.valid =>
        fromLiquid ? swapDemoBitcoinAddress : swapDemoLiquidAddress,
    },
    quote: external && address != SwapDemoAddress.valid
        ? null
        : _quote(fromLiquid, external, mode, amount),
    reverse: name(
      liquid: !fromLiquid,
      field: external ? reversed : address,
      chosen: mode,
      keepAmount: true,
    ),
    toggleFeeMode: mode == SwapDemoMode.max
        ? null
        : name(chosen: other, keepAmount: true),
    selectMax: name(chosen: SwapDemoMode.max),
    toggleTransfer: name(
      isExternal: !external,
      field: SwapDemoAddress.empty,
      chosen: toggled,
    ),
    clearAddress: external
        ? name(field: SwapDemoAddress.empty, keepAmount: true)
        : null,
    editAddress: external
        ? (text) => name(
            field: switch (text.trim()) {
              '' => SwapDemoAddress.empty,
              final text when text == SwapQuoteFixture.address(fromLiquid) =>
                SwapDemoAddress.valid,
              _ => SwapDemoAddress.invalid,
            },
            keepAmount: true,
          )
        : null,
  );
}

/// The swap form variants. The default is `internal`.
final swapDemoForms = <String, SwapDemoForm>{
  for (final liquid in [false, true])
    for (final external in [false, true])
      for (final address
          in external ? SwapDemoAddress.values : [SwapDemoAddress.empty])
        for (final mode in SwapDemoMode.values)
          for (final amount in SwapDemoAmount.values)
            if (amount == SwapDemoAmount.preset ||
                mode != SwapDemoMode.max ||
                amount == SwapDemoAmount.unrecognized)
              swapDemoVariant(
                fromLiquid: liquid,
                external: external,
                address: address,
                mode: mode,
                amount: amount,
              ): _form(
                liquid,
                external,
                address,
                mode,
                amount,
              ),
};

/// The form the frame shows for [variant].
SwapDemoForm swapDemoForm(String variant) =>
    swapDemoForms[variant] ?? swapDemoForms.values.first;

String swapDemoDebit(int sats) =>
    bullSignedAmount(FormatAmount.sats(sats), BullAmountSign.debit);

String swapDemoCredit(int sats) =>
    bullSignedAmount(FormatAmount.sats(sats), BullAmountSign.credit);
