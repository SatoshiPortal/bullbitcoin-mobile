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
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, SendRouteArgs;

const _steps = ['Recipient', 'Amount', 'Confirm'];
String _stepLabel(int index, String label) => '${index + 1}: $label';
void _inert() {}

class SendPaymentFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SendPaymentFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final extra = GoRouterState.of(context).extra;
      // A wallet action always opens Recipient. Only direct previews use
      // the viewer's fixture selector, never a synthetic route argument.
      if (extra is SendRouteArgs<DemoWallet>) return _recipient(extra);
      return switch (AtlasFixtureVariants.of(context, entry.id)) {
        'amount' => _amountPage(context, invoice: false, liquid: false),
        'amount-liquid' => _amountPage(context, invoice: false, liquid: true),
        'invoice-amount' => _amountPage(context, invoice: true, liquid: false),
        'confirm' => _confirm(context),
        final variant => _recipient(const SendRouteArgs(), variant: variant),
      };
    },
  );

  Widget _recipient(
    SendRouteArgs<DemoWallet> args, {
    String variant = 'address',
  }) {
    final classic = demoSendUsesClassicAddress(args);
    return Builder(
      builder: (context) {
        final sample = switch (variant) {
          'address-recognized' when args.isSpMode => spDemoReusableAddress,
          'address-recognized' => sendDemoBitcoinAddress,
          'address-invalid' => 'invalid-address',
          _ => '',
        };
        final recognized = variant == 'address-recognized';
        final error = variant == 'address-invalid'
            ? SendDestinationError.invalid
            : null;
        final onContinue = recognized
            ? () => AtlasFixtureVariants.select(context, entry.id, 'amount')
            : null;
        final address = SendAddressInput(
          showLabel: classic,
          value: sample,
          enabled: true,
          onInput: null,
          onPaste: _inert,
          onScan: _inert,
          validAddress: recognized ? _addressText(context, sample) : null,
          error: error,
          kind: args.isSpMode
              ? SendDestinationKind.silentPayment
              : SendDestinationKind.bitcoin,
          amountSat: null,
        );
        if (classic) {
          return SendAddressPage(
            isSweep: args.isSweep,
            loading: false,
            recipient: address,
            additionalRecipients: const WalletEmptySlot(),
            errors: const WalletEmptySlot(),
            onSettings:
                !args.isSpMode && recognized && args.wallet?.liquid != true
                ? _inert
                : null,
            footer: SendAddressContinue(onContinue: onContinue),
            onBack: () =>
                AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
          );
        }
        return _payment(
          context,
          recipient: address,
          ready: false,
          invoice: false,
          showSettings: recognized,
          onRecipientContinue: onContinue,
        );
      },
    );
  }

  Widget _amountPage(
    BuildContext context, {
    required bool invoice,
    required bool liquid,
  }) => _payment(
    context,
    recipient: _addressText(
      context,
      invoice ? sendDemoInvoice : sendDemoBitcoinAddress,
    ),
    ready: true,
    invoice: invoice,
    liquid: liquid,
    showSettings: !invoice && !liquid,
  );

  SendPaymentPage _payment(
    BuildContext context, {
    required Widget recipient,
    required bool ready,
    required bool invoice,
    required bool showSettings,
    bool liquid = false,
    VoidCallback? onRecipientContinue,
  }) {
    final demo = AtlasWalletScope.of(context);
    final wallets = demoSendWalletChoices(invoice: invoice);
    final wallet = demoWallet(
      liquid ? demoLiquidWalletId : demoBitcoinWalletId,
    );
    return SendPaymentPage(
      recipient: recipient,
      amount: (
        canonicalUnit: BitcoinUnit.sats,
        controller: null,
        initialSat: invoice ? sendDemoInvoiceSats : sendDemoAmount,
        currencyCode: demo.currency,
        currencies: sendDemoCurrencies,
        isLiquid: liquid,
        fixedByRequest: invoice,
        error: null,
        focusNode: null,
        onEntryChanged: null,
        isMax: false,
        maxLoading: false,
        maxAmountSat: null,
      ),
      balanceSat: wallet?.sats,
      walletId: wallet?.id,
      wallets: [
        for (final source in wallets) (id: source.id, label: source.title),
      ],
      onWalletChanged: null,
      unit: demo.unit,
      onUnitChanged: (unit) => demo.unit = unit,
      recipientReady: ready,
      showMax: !invoice,
      showSettings: showSettings,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
      onSettings: null,
      onMax: null,
      onContinue: ready
          ? invoice || liquid
                ? null
                : () =>
                      AtlasFixtureVariants.select(context, entry.id, 'confirm')
          : onRecipientContinue,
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
