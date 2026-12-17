import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart' show spDemoReusableAddress;
import 'package:atlas/frames/send_demo.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountInputValue,
        BullTypographyX,
        bullShortIdentifier,
        copyWithFeedback;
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
  ({BigInt? sats, bool valid}) _amountEntry = (
    sats: BigInt.from(sendDemoAmount),
    valid: true,
  );
  String _walletId = demoBitcoinWalletId;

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
        'amount' => _amountPage(invoice: false),
        'invoice-amount' => _amountPage(invoice: true),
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
            onSettings:
                !args.isSpMode && recognized && args.wallet?.liquid != true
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
          onRecipientContinue: recognized ? _inert : null,
        );
      },
    );
  }

  Widget _amountPage({required bool invoice}) => StatefulBuilder(
    builder: (context, update) => _payment(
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
      onAmountChanged: (entry) {
        final next = (sats: entry.sats, valid: entry.isValid);
        if (next != _amountEntry) update(() => _amountEntry = next);
      },
      onWalletChanged: (id) => update(() => _walletId = id),
    ),
  );

  SendPaymentPage _payment(
    BuildContext context, {
    required Widget recipient,
    required bool ready,
    required bool invoice,
    required bool showSettings,
    VoidCallback? onRecipientContinue,
    ValueChanged<BullAmountInputValue>? onAmountChanged,
    ValueChanged<String>? onWalletChanged,
  }) {
    final demo = AtlasWalletScope.of(context);
    final wallets = demoSendWalletChoices(invoice: invoice);
    final wallet = wallets
        .where((wallet) => wallet.id == _walletId)
        .firstOrNull;
    final canChoose =
        ready &&
        (!invoice ||
            wallets.length > 1 ||
            (wallets.length == 1 && wallets.single.id != wallet?.id));
    final canContinue = invoice
        ? sendDemoInvoiceSats > 0 && wallet != null
        : _amountEntry.valid &&
              (_amountEntry.sats ?? BigInt.zero) > BigInt.zero;
    final field = sendAmountField(
      canonicalUnit: BitcoinUnit.sats,
      amountController: invoice ? _invoiceAmount : _amount,
      bitcoinDisplayUnit: demo.unit,
      onBitcoinUnitChanged: (unit) => demo.unit = unit,
      defaultCurrencyCode: demo.currency,
      currencies: sendDemoCurrencies,
      isLiquid: wallet?.liquid == true,
      error: null,
      readOnly: invoice,
      onEntryChanged: ready && !invoice ? onAmountChanged : null,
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
        wallet == null
            ? const WalletEmptySlot()
            : sendBalanceValue(
                '${demoSendMagnitude(context, wallet.sats, demo.unit)} ${demo.unit.code}',
                context.bullType.body,
                () => demo.unit = demo.unit == BitcoinUnit.btc
                    ? BitcoinUnit.sats
                    : BitcoinUnit.btc,
              ),
      ),
      fromLabel: 'From',
      wallet: sendWalletPicker(
        value: wallet?.id,
        wallets: [
          for (final source in wallets) (id: source.id, label: source.title),
        ],
        onChanged: canChoose ? onWalletChanged : null,
      ),
      maxLabel: 'Max',
      settingsLabel: 'Advanced settings',
      continueLabel: 'Continue',
      recipientReady: ready,
      showMax: !invoice,
      showSettings: showSettings && wallet?.liquid != true,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
      onSettings: _inert,
      onMax: ready && !invoice ? _inert : null,
      onContinue: ready ? (canContinue ? _inert : null) : onRecipientContinue,
    );
  }

  ReceiveAddressText _addressText(BuildContext context, String value) =>
      ReceiveAddressText(
        value,
        style: context.bullType.body,
        onCopy: () => copyWithFeedback(context, value, 'Copied to clipboard'),
        onOpen: () => ReceiveAddressDetailDialog.show(
          context,
          builder: (dialogContext) {
            void copyAndClose(String text) {
              copyWithFeedback(dialogContext, text, 'Copied to clipboard');
              Navigator.of(dialogContext).pop();
            }

            return ReceiveAddressDetailDialog(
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
              getExplorerUrl: () async =>
                  value == sendDemoBitcoinAddress ? sendDemoExplorerUrl : null,
              onCopy: copyAndClose,
              onCopyLink: copyAndClose,
              onOpenLink: (_) {},
            );
          },
        ),
      );

  PaymentReviewPage _confirm(BuildContext context) {
    final money = DemoSendReviewMoney(context);
    final shortened = bullShortIdentifier(sendDemoBitcoinAddress);
    return PaymentReviewPage(
      title: 'Send',
      stepLabels: _steps,
      stepSemanticLabel: _stepLabel,
      hero: sendReviewHero(
        amount: money.hero(sendDemoAmount),
        unit: money.unit.code.toUpperCase(),
        hidden: money.hidden,
        fiat: money.fiat(sendDemoAmount),
        unitTooltip: money.unitTooltip,
        onUnitTap: money.toggleUnit,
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
                value: money.sats(sendDemoFee, debit: true),
              ),
            ],
            total: (
              label: 'Total fees',
              value: money.sats(sendDemoFee, debit: true),
            ),
            explanation: 'Fee amounts shown are for this payment.',
          ),
        ),
        sendReviewText(
          'Total debit',
          money.sats(sendDemoTotalDebit, debit: true),
          detail: money.fiat(sendDemoTotalDebit),
        ),
      ],
      footer: sendReviewAction('Confirm', _inert),
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
    );
  }
}
