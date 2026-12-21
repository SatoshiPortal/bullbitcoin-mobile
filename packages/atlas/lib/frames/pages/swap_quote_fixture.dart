import 'package:bull_ui/bull_ui.dart' show BullAmountSign, bullSignedAmount;
import 'package:bull_ui/pages.dart'
    show SwapFeeItem, SwapFeeLine, SwapFeeLineKind;
import 'package:primitives/primitives.dart' show FormatAmount;

// Synthetic destinations with intentionally invalid checksums. Only the
// Atlas allowlist recognizes them; they must never be payable.
const swapDemoBitcoinAddress = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3tq';
const swapDemoLiquidAddress =
    'lq1qq0r7uz2f8csrfnr2a4pseszaugm4fefuf6kr0sw0vpk4p5uvfe9yvtg8w8ayllvg7hd39dk6wsma6jvcwyd8sfyk485w2528q';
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
final class SwapQuoteFixture {
  const SwapQuoteFixture({
    this.amount = 125000,
    this.fromLiquid = false,
    this.receiveExact = false,
    this.rbf = true,
    this.externalAddress,
    this.conversion,
  });

  final int amount;
  final bool fromLiquid;
  final bool receiveExact;
  final bool rbf;
  final String? externalAddress;
  final String? conversion;

  static const minimum = 25000;
  static const maximum = 5000000;
  static const _feeBase = 1000000;
  static const _providerParts = 2544;

  static int balance(bool liquid) => liquid ? 275000 : 340000;
  static int lockupFee(bool liquid) => liquid ? 500 : 400;
  static int maxAmount(bool liquid) => balance(liquid) - lockupFee(liquid);
  static String address(bool fromLiquid) =>
      fromLiquid ? swapDemoBitcoinAddress : swapDemoLiquidAddress;

  String get fromWalletId => fromLiquid ? 'liquid' : 'btc';
  String get fromLabel => fromLiquid ? 'Instant payments' : 'Secure Bitcoin';
  String get destinationWallet =>
      fromLiquid ? 'Secure Bitcoin' : 'Instant payments';
  bool get external => externalAddress != null;
  int get claimFee => fromLiquid ? 240 : 23;
  int get serverFee => fromLiquid ? 260 : 178;
  int get _fixedFees => claimFee + serverFee;
  int _roundUp(int numerator, int denominator) =>
      (numerator + denominator - 1) ~/ denominator;
  int _providerFee(int principal) =>
      _roundUp(principal * _providerParts, _feeBase);

  // Find the principal whose rounded service fee leaves exactly the requested credit.
  int get lockupAmount {
    if (!receiveExact) return amount;
    final beforeService = amount + _fixedFees;
    return beforeService +
        _roundUp(beforeService * _providerParts, _feeBase - _providerParts);
  }

  int get debit => lockupAmount + lockupFee(fromLiquid);
  int get credit => lockupAmount - _fixedFees - _providerFee(lockupAmount);
  int get totalFees => debit - credit;

  List<SwapFeeItem> get feeItems => [
    (kind: SwapFeeLineKind.lockupNetworkFee, sats: lockupFee(fromLiquid)),
    (kind: SwapFeeLineKind.receiveNetworkFee, sats: claimFee),
    (kind: SwapFeeLineKind.serverNetworkFees, sats: serverFee),
    (kind: SwapFeeLineKind.transferFee, sats: _providerFee(lockupAmount)),
  ];

  List<SwapFeeLine> get feeLines => [
    (label: 'Lockup network fee', value: swapDemoDebit(lockupFee(fromLiquid))),
    (label: 'Receive network fee', value: swapDemoDebit(claimFee)),
    (label: 'Server network fees', value: swapDemoDebit(serverFee)),
    (label: 'Swap fee', value: swapDemoDebit(_providerFee(lockupAmount))),
  ];
}

String swapDemoDebit(int sats) =>
    bullSignedAmount(FormatAmount.sats(sats), BullAmountSign.debit);

String swapDemoCredit(int sats) =>
    bullSignedAmount(FormatAmount.sats(sats), BullAmountSign.credit);
