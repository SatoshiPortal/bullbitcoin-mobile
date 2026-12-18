import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/send_fixtures.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:atlas/viewer/atlas_identifier_sheet.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

void _inert() {}

SendAddressInput previewSendAddressInput(
  BuildContext context,
  SendRecipientFixture fixture, {
  required Widget? validAddress,
  required VoidCallback onScan,
}) {
  final copy = BullUiLocalizations.of(context);
  return SendAddressInput(
    label: fixture.standalone ? copy.sendRecipientAddress : null,
    value: fixture.value,
    enabled: true,
    hint: copy.sendPasteAddressOrInvoice,
    onInput: (_) {},
    pasteLabel: MaterialLocalizations.of(context).pasteButtonLabel,
    scanLabel: copy.silentScan,
    clearLabel: copy.silentClearButton,
    onPaste: _inert,
    onScan: onScan,
    validAddress: validAddress,
    error: fixture.error == null ? null : copy.sendErrorInvalidAddressOrInvoice,
    kind: switch ((fixture.kind, fixture.amountSat)) {
      (SendDestinationKind.bitcoin, _) => copy.exchangeDcaAddressLabelBitcoin,
      (SendDestinationKind.liquid, _) => copy.exchangeDcaAddressLabelLiquid,
      (SendDestinationKind.lightningInvoice, final amount?) =>
        copy.sendLightningInvoiceAmount(amount),
      (SendDestinationKind.lightningInvoice, null) => copy.sendLightningInvoice,
      (SendDestinationKind.silentPayment, _) => copy.sendSilentPaymentAddress,
    },
  );
}

SendAddressPage previewSendAddressPage(
  BuildContext context, {
  required bool isSweep,
  required Widget address,
  required VoidCallback? onContinue,
  required VoidCallback onBack,
}) {
  final copy = BullUiLocalizations.of(context);
  return SendAddressPage(
    title: isSweep ? copy.coinsSweepTitle : copy.sendTitle,
    loading: false,
    recipient: address,
    additionalRecipients: const WalletEmptySlot(),
    errors: const WalletEmptySlot(),
    settingsLabel: copy.sendAdvancedSettings,
    onSettings: null,
    footer: SendAddressContinue(
      label: copy.sendContinue,
      onContinue: onContinue,
    ),
    onBack: onBack,
  );
}

SendPaymentPage previewSendPaymentPage(
  BuildContext context, {
  required SendAmountFixture fixture,
  required Widget recipient,
  required bool ready,
  required bool showSettings,
  required bool showMax,
  required TextEditingController controller,
  required VoidCallback? onContinue,
  required VoidCallback onBack,
  required VoidCallback? onConsolidate,
}) {
  final demo = AtlasWalletScope.of(context);
  final wallet = demoWallet(fixture.walletId);
  return SendPaymentPage(
    recipient: recipient,
    amount: (
      canonicalUnit: BitcoinUnit.sats,
      controller: controller,
      currencyCode: demo.currency,
      currencies: sendDemoCurrencies,
      isLiquid: fixture.liquid,
      fixedByRequest: fixture.invoice,
      issue: null,
      focusNode: null,
      onEntryChanged: null,
      isMax: false,
      maxLoading: false,
      maxAmountSat: null,
    ),
    balanceSat: wallet?.sats,
    unit: demo.unit,
    onUnitChanged: (unit) => demo.unit = unit,
    recipientAddress: ready ? fixture.address : null,
    walletId: wallet?.id,
    wallets: [
      for (final source in sendWalletChoices)
        (id: source.id, label: source.title, liquid: source.liquid),
    ],
    onWalletChanged: null,
    onConsolidate: onConsolidate,
    isBusy: false,
    recipientReady: ready,
    showMax: showMax,
    showSettings: showSettings,
    onBack: onBack,
    onSettings: _inert,
    onMax: showMax ? _inert : null,
    onContinue: onContinue,
  );
}

PaymentReviewPage previewPaymentReview(
  BuildContext context,
  SendAmountFixture fixture, {
  required VoidCallback onBack,
}) {
  final demo = AtlasWalletScope.of(context);
  return PaymentReviewPage(
    unit: demo.unit,
    loading: false,
    working: false,
    warnings: fixture.warnings,
    onUnitTap: () => demo.unit = demo.unit == BitcoinUnit.btc
        ? BitcoinUnit.sats
        : BitcoinUnit.btc,
    data: PaymentReviewData(
      recipientSat: fixture.sats,
      debitSat: fixture.debitSat,
      feeSat: fixture.feeSat,
      estimated: false,
      awaitingAmounts: false,
      lightning: fixture.invoice,
      multipleRecipients: false,
      isSelfTransfer: false,
      recipients: [
        (
          value: fixture.address,
          amountSat: null,
          conversion: null,
          onOpen: fixture.invoice
              ? null
              : (title) => showAtlasIdentifier(
                  context,
                  title: title,
                  value: fixture.address,
                ),
        ),
      ],
      walletLabel: demoWallet(fixture.walletId)?.title,
      note: 'Coffee',
      fiat: (currency: demo.currency, rate: demoWalletPrice(demo.currency)),
      reference: fixture.reference,
      feeComponents: fixture.feeComponents,
      feePriority: fixture.feePriority,
      swapFeeSheet: fixture.invoice,
      lightningSwapExplanation: fixture.invoice,
    ),
    onNote: _inert,
    onBack: onBack,
    footer: const PaymentReviewAction(kind: .confirm, onPressed: null),
  );
}
