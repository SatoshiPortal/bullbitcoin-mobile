import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart' show spDemoReusableAddress;
import 'package:atlas/frames/send_demo.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullTypographyX, bullShortIdentifier, copyWithFeedback;
import 'package:bull_ui/pages.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart'
    show BitcoinUnit, FormatAmount, SendRouteArgs;

const _steps = ['Recipient', 'Amount', 'Confirm'];
String _stepLabel(int index, String label) => '${index + 1}: $label';
void _inert() {}

class SendPaymentFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SendPaymentFrame({required this.entry, super.key});

  @override
  State<SendPaymentFrame> createState() => _SendPaymentFrameState();
}

class _SendPaymentFrameState extends State<SendPaymentFrame> {
  final _amount = TextEditingController(text: '$sendDemoAmount');
  final _invoiceAmount = TextEditingController(text: '$sendDemoInvoiceSats');

  @override
  void dispose() {
    _amount.dispose();
    _invoiceAmount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) {
      final extra = GoRouterState.of(context).extra;
      // A wallet action always opens Recipient. Only direct previews use
      // the viewer's fixture selector, never a synthetic route argument.
      if (extra is SendRouteArgs<DemoWallet>) return _recipient(extra);
      return switch (AtlasFixtureVariants.of(context, widget.entry.id)) {
        'amount' => _amountPage(context, invoice: false),
        'invoice-amount' => _amountPage(context, invoice: true),
        'confirm' => _confirm(context),
        _ => _recipient(const SendRouteArgs()),
      };
    },
  );

  Widget _recipient(SendRouteArgs<DemoWallet> args) {
    var raw = '';
    final classic = demoSendUsesClassicAddress(args);
    return StatefulBuilder(
      builder: (context, update) {
        void input(String value) => update(() => raw = value);
        final sample = raw.trim();
        final invoice = !args.isSpMode && sample == sendDemoInvoice;
        final recognized = args.isSpMode
            ? sample == spDemoReusableAddress
            : sample == sendDemoBitcoinAddress || invoice;
        final address = SendAddressInput(
          label: classic ? "Recipient's address" : null,
          value: raw,
          enabled: true,
          hint: 'Paste a payment address or invoice',
          onInput: input,
          pasteLabel: MaterialLocalizations.of(context).pasteButtonLabel,
          scanLabel: 'Scan',
          clearLabel: 'Clear',
          onPaste: () async {
            final data = await Clipboard.getData(Clipboard.kTextPlain);
            if (data?.text case final text? when context.mounted) input(text);
          },
          onScan: _inert,
          validAddress: recognized ? _addressText(context, sample) : null,
          error: sample.isEmpty || recognized
              ? null
              : 'Invalid Bitcoin Payment Address or Invoice',
          kind: args.isSpMode
              ? 'Silent payment address'
              : invoice
              ? 'Lightning invoice · ${FormatAmount.sats(sendDemoInvoiceSats)}'
              : 'Bitcoin Address',
        );
        if (classic) {
          return SendAddressPage(
            title: args.isSweep ? 'Sweep coins' : 'Send',
            stepLabels: _steps,
            stepSemanticLabel: _stepLabel,
            loading: false,
            recipient: address,
            additionalRecipients: const WalletEmptySlot(),
            errors: const WalletEmptySlot(),
            settingsLabel: 'Advanced settings',
            onSettings: !args.isSpMode && recognized && !invoice
                ? _inert
                : null,
            footer: SendAddressContinue(
              label: 'Continue',
              onContinue: sample.isEmpty ? null : _inert,
            ),
            onBack: () =>
                AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
          );
        }
        return _payment(
          context,
          recipient: address,
          ready: false,
          invoice: invoice,
          showSettings: recognized && !invoice,
          onContinue: recognized ? _inert : null,
        );
      },
    );
  }

  Widget _amountPage(BuildContext context, {required bool invoice}) => _payment(
    context,
    recipient: sendRecipientSummary(
      address: _addressText(
        context,
        invoice ? sendDemoInvoice : sendDemoBitcoinAddress,
      ),
      editLabel: 'Edit',
      onEdit: _inert,
    ),
    ready: true,
    invoice: invoice,
    showSettings: !invoice,
    onContinue: _inert,
  );

  SendPaymentPage _payment(
    BuildContext context, {
    required Widget recipient,
    required bool ready,
    required bool invoice,
    required bool showSettings,
    required VoidCallback? onContinue,
  }) {
    final demo = AtlasWalletScope.of(context);
    final wallet = demoWallets.first;
    final field = sendAmountField(
      canonicalUnit: BitcoinUnit.sats,
      amountController: invoice ? _invoiceAmount : _amount,
      bitcoinDisplayUnit: demo.unit,
      onBitcoinUnitChanged: (unit) => demo.unit = unit,
      defaultCurrencyCode: demo.currency,
      currencies: sendDemoCurrencies,
      isLiquid: false,
      error: null,
      readOnly: invoice,
    );
    return SendPaymentPage(
      title: 'Send',
      stepLabels: _steps,
      stepSemanticLabel: _stepLabel,
      recipientLabel: 'To',
      recipient: recipient,
      amountLabel: 'Amount',
      amount: invoice
          ? sendFixedAmountField(
              context,
              field,
              'Amount set by the payment request',
            )
          : field,
      balance: sendBalanceLine(
        context,
        'Balance',
        sendBalanceValue(
          FormatAmount.sats(wallet.sats),
          context.bullType.body,
          _inert,
        ),
      ),
      fromLabel: 'From',
      wallet: sendWalletPicker(
        value: wallet.id,
        wallets: [(id: wallet.id, label: wallet.title)],
        onChanged: ready && !invoice ? (_) {} : null,
      ),
      maxLabel: 'Max',
      settingsLabel: 'Advanced settings',
      continueLabel: 'Continue',
      recipientReady: ready,
      showMax: !invoice,
      showSettings: showSettings,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
      onSettings: _inert,
      onMax: ready && !invoice ? _inert : null,
      onContinue: onContinue,
    );
  }

  ReceiveAddressText _addressText(BuildContext context, String value) =>
      ReceiveAddressText(
        value,
        style: context.bullType.body,
        onCopy: () => copyWithFeedback(context, value, 'Copied to clipboard'),
        onOpen: () => ReceiveAddressDetailDialog.show(
          context,
          builder: (dialogContext) => ReceiveAddressDetailDialog(
            data: value,
            clipboardText: value,
            copy: const (
              title: 'Address',
              addressTab: 'Address',
              paymentUriTab: 'Payment URI',
              copy: 'Tap to copy',
              copyLink: 'Copy link',
              viewInExplorer: 'View in explorer',
            ),
            getExplorerUrl: () async => null,
            onCopy: (text) {
              Clipboard.setData(ClipboardData(text: text));
              Navigator.of(dialogContext).pop();
            },
            onCopyLink: (_) {},
            onOpenLink: (_) {},
          ),
        ),
      );

  PaymentReviewPage _confirm(BuildContext context) {
    final demo = AtlasWalletScope.of(context);
    final shortened = bullShortIdentifier(sendDemoBitcoinAddress);
    final amount = MaterialLocalizations.of(context)
        .formatDecimal(sendDemoAmount);
    return PaymentReviewPage(
      title: 'Send',
      stepLabels: _steps,
      stepSemanticLabel: _stepLabel,
      hero: sendReviewHero(
        amount: amount,
        unit: 'SATS',
        hidden: false,
        fiat: '≈ ${demoWalletQuote(sendDemoAmount, demo.currency)}',
        unitTooltip: 'Show this amount in BTC',
        onUnitTap: _inert,
      ),
      facts: [
        sendReviewText('From', demoWallets.first.title),
        sendReviewRow(
          'To',
          sendReviewLink(
            shortened,
            'To: $shortened',
            () => showPaymentReviewIdentifier(
              context,
              title: 'To',
              value: sendDemoBitcoinAddress,
              copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
              copiedMessage: 'Copied to clipboard',
              shareLabel: 'Share',
              onShare: _inert,
              explorerLabel: 'View in explorer',
              onExplorer: _inert,
            ),
          ),
        ),
        sendReviewRow(
          'Note',
          sendReviewLink('Coffee', 'Edit: Note, Coffee', _inert),
        ),
        sendReviewFeeRow(
          context,
          label: 'Fees',
          detail: 'Fast · ~10 min · 8 sat/vB',
          sheet: sendReviewFeeSheet(
            title: 'Fee details',
            rows: [
              (
                label: 'Network fee',
                value: '−${FormatAmount.sats(sendDemoFee)}',
              ),
            ],
            total: (
              label: 'Total fees',
              value: '−${FormatAmount.sats(sendDemoFee)}',
            ),
            explanation: 'Fee amounts shown are for this payment.',
          ),
        ),
        sendReviewText(
          'Total debit',
          '−${FormatAmount.sats(sendDemoTotalDebit)}',
          detail: '≈ ${demoWalletQuote(sendDemoTotalDebit, demo.currency)}',
        ),
      ],
      footer: sendReviewAction('Confirm', _inert),
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
    );
  }
}
