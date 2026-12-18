import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/send_fixtures.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:atlas/viewer/atlas_identifier_sheet.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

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
    kind: switch (fixture.kind) {
      SendDestinationKind.bitcoin => copy.exchangeDcaAddressLabelBitcoin,
      SendDestinationKind.liquid => copy.exchangeDcaAddressLabelLiquid,
      SendDestinationKind.lightningInvoice =>
        fixture.amountSat == null
            ? copy.sendLightningInvoice
            : copy.sendLightningInvoiceAmount(fixture.amountSat ?? 0),
      SendDestinationKind.silentPayment => copy.sendSilentPaymentAddress,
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
  final copy = BullUiLocalizations.of(context);
  final visible = !demo.hideAmounts;
  String magnitude(int sats, BitcoinUnit unit) => FormatAmount.reviewMagnitude(
    sats,
    unit,
    locale: bullDateLocale(context),
    showAmount: visible,
    hiddenAmount: copy.amountHidden,
  );
  String debit(int sats) =>
      '${bullSignedAmount(magnitude(sats, BitcoinUnit.sats), visible ? BullAmountSign.debit : BullAmountSign.none)} sats';
  String? fiat(int sats) {
    final value = FormatAmount.reviewFiat(
      sats,
      demo.currency,
      rate: demoWalletPrice(demo.currency),
      showAmount: visible,
    );
    return value == null ? null : '≈ $value';
  }

  final recipientLabel = fixture.invoice
      ? copy.sendLightningInvoice
      : copy.sendTo;
  final address = bullShortIdentifier(fixture.address);
  final fee = fixture.feeSat;
  final warnings = fixture.warnings;
  return PaymentReviewPage(
    title: copy.sendTitle,
    hero: sendReviewHero(
      amount: magnitude(fixture.sats, demo.unit),
      unit: demo.unit.code.toUpperCase(),
      hidden: !visible,
      fiat: fiat(fixture.sats),
      unitTooltip: demo.unit == BitcoinUnit.btc
          ? copy.amountSwitchToSats
          : copy.amountSwitchToBtc,
      onUnitTap: () => demo.unit = demo.unit == BitcoinUnit.btc
          ? BitcoinUnit.sats
          : BitcoinUnit.btc,
    ),
    facts: [
      sendReviewText(copy.sendFrom, demoWallet(fixture.walletId)?.title),
      sendReviewRow(
        recipientLabel,
        fixture.invoice
            ? BullCopyValue(
                value: fixture.address,
                text: address,
                copiedMessage: copy.copiedToClipboard,
              )
            : sendReviewLink(
                address,
                '$recipientLabel: $address',
                () => showAtlasIdentifier(
                  context,
                  title: recipientLabel,
                  value: fixture.address,
                ),
              ),
      ),
      if (fixture.reference case (
        :final value,
        kind: PaymentReviewReferenceKind.swap,
      ))
        sendReviewRow(
          copy.sendSwapId,
          BullCopyValue(
            value: value,
            text: bullShortIdentifier(value),
            copiedMessage: copy.copiedToClipboard,
          ),
        ),
      sendReviewText(copy.transactionNoteHint, 'Coffee'),
      sendReviewFeeRow(
        context,
        label: copy.sendReviewFees,
        sheet: fee == null
            ? null
            : sendReviewFeeSheet(
                title: copy.txDetailsFeeDetails,
                rows: [
                  for (final row in fixture.feeComponents)
                    (
                      label: switch (row.kind) {
                        PaymentReviewFeeKind.network => copy.sendNetworkFees,
                        PaymentReviewFeeKind.lockup =>
                          copy.txDetailsLockupNetworkFee,
                        PaymentReviewFeeKind.service =>
                          copy.transactionDetailLabelTransferFee,
                      },
                      value: debit(row.sats),
                    ),
                ],
                total: (label: copy.txDetailsTotalFees, value: debit(fee)),
                explanation: copy.txDetailsFeeExplanation,
              ),
        detail: fixture.feePriority == null ? null : copy.sendFastFee,
      ),
      sendReviewText(copy.sendTotalDebited, switch (fixture.debitSat) {
        final sats? => debit(sats),
        null => null,
      }, emphasized: true),
    ],
    warning: Column(
      children: [
        if (warnings.feePercent case final percent?)
          BullNotice(
            title: copy.sendHighFeeWarning,
            body: copy.sendHighFeeWarningDescription(
              percent.toStringAsFixed(2),
            ),
            tone: BullNoticeTone.warning,
            tinted: true,
          ),
        if (warnings.slow)
          BullNotice(
            title: copy.sendSlowPaymentWarning,
            body: copy.sendSlowPaymentWarningDescription,
            tone: BullNoticeTone.warning,
            tinted: true,
          ),
      ],
    ),
    onBack: onBack,
    footer: sendReviewAction(copy.sendConfirm, null),
  );
}
