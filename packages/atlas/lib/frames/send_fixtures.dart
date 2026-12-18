import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/bull_ui.dart' show BullAmountCurrency;

enum SendDestinationKind { bitcoin, liquid, lightningInvoice, silentPayment }

enum SendDestinationError { invalid }

enum PaymentReviewFeeKind { network, lockup, service }

enum PaymentReviewPriority { fastest }

enum PaymentReviewReferenceKind { swap }

typedef PaymentReviewFeePriority = ({
  PaymentReviewPriority priority,
  double? satPerVbyte,
});

typedef PaymentReviewWarnings = ({
  double? feePercent,
  double? providerFeePercent,
  bool slow,
  bool unconfidential,
});

// Intentionally invalid checksums. These values are display fixtures only.
const sendDemoBitcoinAddress = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3tq';
const sendDemoLiquidAddress =
    'lq1qqf8er278e6nyvuwtgf39e6ewvdcnjupn9a86rzpx655y5lhkt0walu3djf9cklkxd3ryld97hu8h3xepw7sh2rlu7q45dcewp';
const sendDemoInputAddress = 'bc1qqyqszqgpqyqszqgpqyqszqgpqyqszqgpyfl4fq';
const sendDemoChangeAddress = 'bc1qqcrqvpsxqcrqvpsxqcrqvpsxqcrqvpsxyecswq';
const sendDemoInvoice =
    'lnbc10u1p59tufasp53yuqahahgct058zglxvhezp9nyz5fvt2kn2lsl6mg9qgsts8c72spp56hym2dpcyy0878h7q5h4t30cwclp9vd0tqpn4dns0a3mmspzkh9qdqqxqyp2xqcqz95rzjqg2n4jluz7ty6mn96krzje43zm7ylttjvcxcccg99tmm30s6lm4d6zzxeyqq28qqqqqqqqqqqqqqq9gq2y9qyysgqpmw883kkclyxpr2u8mg9pl47909yhtt83pjvt3qz3s9puyf39vdp4ar7zu47r4mfawkc2s99vm292udx9n3s5fnrjyngnsxkxn2l60qpn65s0q';
const sendDemoInvoiceSats = 1000;

const sendDemoAmount = 250000;
const sendDemoExplorerUrl =
    'https://explorer.invalid/address/$sendDemoBitcoinAddress';

enum SendRecipientFixture {
  empty(),
  recognized(
    value: sendDemoBitcoinAddress,
    explorerUrl: sendDemoExplorerUrl,
    showSettings: true,
    nextVariant: 'amount',
  ),
  recognizedLiquid(
    value: sendDemoLiquidAddress,
    kind: SendDestinationKind.liquid,
    nextVariant: 'amount-liquid',
  ),
  recognizedConsolidation(
    value: sendDemoLiquidAddress,
    kind: SendDestinationKind.liquid,
    nextVariant: 'amount-consolidation',
  ),
  recognizedInvoice(
    value: sendDemoInvoice,
    kind: SendDestinationKind.lightningInvoice,
    amountSat: sendDemoInvoiceSats,
    nextVariant: 'invoice-amount',
  ),
  invalid(value: 'invalid-address', error: SendDestinationError.invalid),
  sweep(standalone: true, isSweep: true),
  silent(standalone: true, kind: SendDestinationKind.silentPayment),
  selected(standalone: true),
  liquid(standalone: true, kind: SendDestinationKind.liquid);

  final String value;
  final String? explorerUrl;
  final int? amountSat;
  final SendDestinationKind kind;
  final SendDestinationError? error;
  final bool standalone;
  final bool isSweep;
  final bool showSettings;
  final String? nextVariant;

  const SendRecipientFixture({
    this.value = '',
    this.explorerUrl,
    this.amountSat,
    this.kind = SendDestinationKind.bitcoin,
    this.error,
    this.standalone = false,
    this.isSweep = false,
    this.showSettings = false,
    this.nextVariant,
  });
}

enum SendAmountFixture {
  bitcoin(
    amountVariant: 'amount',
    recipientVariant: 'address-recognized',
    confirmVariant: 'confirm',
    walletId: demoBitcoinWalletId,
    address: sendDemoBitcoinAddress,
    explorerUrl: sendDemoExplorerUrl,
    sats: sendDemoAmount,
    debitSat: 251240,
    feeSat: 1240,
    feeComponents: [(kind: PaymentReviewFeeKind.network, sats: 1240)],
    feePriority: (priority: PaymentReviewPriority.fastest, satPerVbyte: 8),
    liquid: false,
    invoice: false,
    showSettings: true,
    showMax: true,
  ),
  liquidPayment(
    amountVariant: 'amount-liquid',
    recipientVariant: 'address-recognized-liquid',
    confirmVariant: 'confirm-liquid',
    walletId: demoLiquidWalletId,
    address: sendDemoLiquidAddress,
    sats: sendDemoAmount,
    debitSat: 250250,
    feeSat: 250,
    feeComponents: [(kind: PaymentReviewFeeKind.network, sats: 250)],
    liquid: true,
    invoice: false,
    showSettings: false,
    showMax: true,
  ),
  consolidation(
    amountVariant: 'amount-consolidation',
    recipientVariant: 'address-recognized-consolidation',
    walletId: demoLiquidWalletId,
    address: sendDemoLiquidAddress,
    sats: sendDemoAmount,
    liquid: true,
    invoice: false,
    showSettings: false,
    showMax: true,
    consolidationWalletId: demoLiquidWalletId,
  ),
  invoicePayment(
    amountVariant: 'invoice-amount',
    recipientVariant: 'address-recognized-invoice',
    confirmVariant: 'confirm-invoice',
    walletId: demoBitcoinWalletId,
    address: sendDemoInvoice,
    sats: sendDemoInvoiceSats,
    debitSat: 1240,
    feeSat: 240,
    reference: (
      kind: PaymentReviewReferenceKind.swap,
      value: 'atlas-invoice-swap',
    ),
    feeComponents: [
      (kind: PaymentReviewFeeKind.lockup, sats: 100),
      (kind: PaymentReviewFeeKind.service, sats: 140),
    ],
    warnings: (
      feePercent: 24.0,
      providerFeePercent: null,
      slow: true,
      unconfidential: false,
    ),
    liquid: false,
    invoice: true,
    showSettings: false,
    showMax: false,
  );

  final String amountVariant;
  final String recipientVariant;
  final String? confirmVariant;
  final String walletId;
  final String address;
  final String? explorerUrl;
  final int sats;
  final int? debitSat;
  final int? feeSat;
  final List<({PaymentReviewFeeKind kind, int sats})> feeComponents;
  final ({PaymentReviewReferenceKind kind, String value})? reference;
  final PaymentReviewFeePriority? feePriority;
  final PaymentReviewWarnings warnings;
  final bool liquid;
  final bool invoice;
  final bool showSettings;
  final bool showMax;
  final String? consolidationWalletId;

  const SendAmountFixture({
    required this.amountVariant,
    required this.recipientVariant,
    required this.walletId,
    required this.address,
    required this.sats,
    required this.liquid,
    required this.invoice,
    required this.showSettings,
    required this.showMax,
    this.confirmVariant,
    this.explorerUrl,
    this.debitSat,
    this.feeSat,
    this.feeComponents = const [],
    this.reference,
    this.feePriority,
    this.warnings = (
      feePercent: null,
      providerFeePercent: null,
      slow: false,
      unconfidential: false,
    ),
    this.consolidationWalletId,
  });
}

final sendWalletChoices = List<DemoWallet>.unmodifiable([
  ?demoWallet(demoBitcoinWalletId),
  ?demoWallet(demoLiquidWalletId),
]);

final sendDemoCurrencies = List<BullAmountCurrency>.unmodifiable([
  for (final currency in demoWalletCurrencies)
    BullAmountCurrency(
      code: currency.code,
      decimals: currency.code == 'COP' ? 0 : 2,
      price: demoWalletPrice(currency.code),
      priceAt: DateTime.utc(2026, 12, 16),
    ),
]);
