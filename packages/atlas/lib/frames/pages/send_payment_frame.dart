import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart' show spDemoReusableAddress;
import 'package:atlas/frames/send_fixtures.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:atlas/viewer/atlas_identifier_sheet.dart';
import 'package:bull_ui/bull_ui.dart' show BullTypographyX, copyWithFeedback;
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, SendRouteArgs;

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
        'amount-consolidation' => _amountPage(
          context,
          invoice: false,
          liquid: true,
          consolidation: true,
        ),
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
    final classic =
        args.isSpMode ||
        args.isSweep ||
        args.selectedOutpoints.isNotEmpty ||
        args.wallet?.id == demoLiquidWalletId;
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
          onInput: (_) {},
          onPaste: _inert,
          onScan: () =>
              AtlasLink.follow(context, AtlasNavigationAction.scanRecipientQr),
          validAddress: recognized
              ? _addressText(
                  context,
                  sample,
                  explorerUrl: args.isSpMode ? null : sendDemoExplorerUrl,
                )
              : null,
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
    bool consolidation = false,
  }) => _payment(
    context,
    recipient: _addressText(
      context,
      invoice ? sendDemoInvoice : sendDemoBitcoinAddress,
      explorerUrl: invoice ? null : sendDemoExplorerUrl,
    ),
    ready: true,
    invoice: invoice,
    liquid: liquid,
    showSettings: !invoice && !liquid,
    onConsolidate: consolidation
        ? () => AtlasLink.follow(
            context,
            AtlasNavigationAction.consolidate,
            pathParameters: const {'walletId': demoLiquidWalletId},
          )
        : null,
  );

  SendPaymentPage _payment(
    BuildContext context, {
    required Widget recipient,
    required bool ready,
    required bool invoice,
    required bool showSettings,
    bool liquid = false,
    VoidCallback? onRecipientContinue,
    VoidCallback? onConsolidate,
  }) {
    final demo = AtlasWalletScope.of(context);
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
      onConsolidate: onConsolidate,
      walletId: wallet?.id,
      wallets: [
        for (final source in sendWalletChoices)
          (id: source.id, label: source.title),
      ],
      onWalletChanged: null,
      unit: demo.unit,
      onUnitChanged: (unit) => demo.unit = unit,
      recipientReady: ready,
      isBusy: false,
      showMax: !invoice,
      showSettings: showSettings,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
      onSettings: _inert,
      onMax: null,
      onContinue: ready
          ? invoice || liquid
                ? null
                : () =>
                      AtlasFixtureVariants.select(context, entry.id, 'confirm')
          : onRecipientContinue,
    );
  }

  ReceiveAddressText _addressText(
    BuildContext context,
    String value, {
    String? explorerUrl,
  }) {
    final copy = ReceiveAddressDetailDialog.localizedCopy(context);
    final copiedMessage = ReceiveAddressDetailDialog.copiedMessage(context);
    return ReceiveAddressText(
      value,
      style: context.bullType.body,
      onCopy: () => copyWithFeedback(context, value, copiedMessage),
      onOpen: () => ReceiveAddressDetailDialog.show(
        context,
        builder: (dialogContext) {
          void copyAndClose(String text) {
            copyWithFeedback(dialogContext, text, copiedMessage);
            Navigator.of(dialogContext).pop();
          }

          return ReceiveAddressDetailDialog(
            data: value,
            clipboardText: value,
            copy: copy,
            getExplorerUrl: () async => explorerUrl,
            onCopy: copyAndClose,
            onCopyLink: copyAndClose,
            onOpenLink: (_) {},
          );
        },
      ),
    );
  }

  PaymentReviewPage _confirm(BuildContext context) {
    final session = AtlasWalletScope.of(context);
    return PaymentReviewPage(
      loading: false,
      working: false,
      warnings: const (
        feePercent: null,
        providerFeePercent: null,
        slow: false,
        unconfidential: false,
      ),
      unit: session.unit,
      onUnitTap: () => session.unit = session.unit == BitcoinUnit.btc
          ? BitcoinUnit.sats
          : BitcoinUnit.btc,
      data: PaymentReviewData(
        recipientSat: sendDemoAmount,
        debitSat: 251240,
        feeSat: 1240,
        estimated: false,
        awaitingAmounts: false,
        lightning: false,
        multipleRecipients: false,
        isSelfTransfer: false,
        recipients: [
          (
            value: sendDemoBitcoinAddress,
            amountSat: null,
            conversion: null,
            onOpen: (title) => showAtlasIdentifier(
              context,
              title: title,
              value: sendDemoBitcoinAddress,
            ),
          ),
        ],
        walletLabel: demoWallets.first.title,
        note: 'Coffee',
        fiat: (
          currency: session.currency,
          rate: demoWalletPrice(session.currency),
        ),
        feeComponents: const [(kind: PaymentReviewFeeKind.network, sats: 1240)],
        feePriority: const (
          priority: PaymentReviewPriority.fastest,
          satPerVbyte: 8,
        ),
      ),
      footer: const PaymentReviewAction(
        kind: PaymentReviewActionKind.confirm,
        onPressed: null,
      ),
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
    );
  }
}
