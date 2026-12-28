import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/send_fixtures.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:atlas/viewer/atlas_amount_preview.dart';
import 'package:atlas/viewer/atlas_identifier_sheet.dart';
import 'package:bull_ui/bull_ui.dart' show BullTypographyX, copyWithFeedback;
import 'package:address_view_pages/address_view_pages.dart'
    show ReceiveAddressDetailDialog, ReceiveAddressText;
import 'package:overview_pages/overview_pages.dart' show WalletEmptySlot;
import 'package:send_pages/send_pages.dart'
    show
        PaymentReviewAction,
        PaymentReviewData,
        PaymentReviewPage,
        SendAddressContinue,
        SendAddressInput,
        SendAddressPage,
        SendPaymentPage;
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
      if (extra is SendRouteArgs<DemoWallet>) {
        final fixture = switch (extra) {
          SendRouteArgs(isSweep: true) => SendRecipientFixture.sweep,
          SendRouteArgs(isSpMode: true) => SendRecipientFixture.silent,
          SendRouteArgs(:final selectedOutpoints)
              when selectedOutpoints.isNotEmpty =>
            SendRecipientFixture.selected,
          SendRouteArgs(:final wallet) when wallet?.liquid == true =>
            SendRecipientFixture.liquid,
          _ => SendRecipientFixture.empty,
        };
        return _recipient(context, fixture);
      }
      return switch (AtlasFixtureVariants.of(context, entry.id)) {
        'address-recognized' => _recipient(
          context,
          SendRecipientFixture.recognized,
        ),
        'address-recognized-liquid' => _recipient(
          context,
          SendRecipientFixture.recognizedLiquid,
        ),
        'address-recognized-consolidation' => _recipient(
          context,
          SendRecipientFixture.recognizedConsolidation,
        ),
        'address-recognized-invoice' => _recipient(
          context,
          SendRecipientFixture.recognizedInvoice,
        ),
        'address-invalid' => _recipient(context, SendRecipientFixture.invalid),
        'amount' => _amountPage(context, SendAmountFixture.bitcoin),
        'amount-liquid' => _amountPage(
          context,
          SendAmountFixture.liquidPayment,
        ),
        'amount-consolidation' => _amountPage(
          context,
          SendAmountFixture.consolidation,
        ),
        'invoice-amount' => _amountPage(
          context,
          SendAmountFixture.invoicePayment,
        ),
        'confirm' => _confirm(context, SendAmountFixture.bitcoin),
        'confirm-liquid' => _confirm(context, SendAmountFixture.liquidPayment),
        'confirm-invoice' => _confirm(
          context,
          SendAmountFixture.invoicePayment,
        ),
        _ => _recipient(context, SendRecipientFixture.empty),
      };
    },
  );

  Widget _recipient(BuildContext context, SendRecipientFixture fixture) {
    final next = fixture.nextVariant;
    final onContinue = next == null ? null : () => _select(context, next);
    final address = SendAddressInput(
      showLabel: fixture.standalone,
      value: fixture.value,
      enabled: true,
      onInput: (_) {},
      onPaste: () {},
      onScan: () =>
          AtlasLink.follow(context, AtlasNavigationAction.scanRecipientQr),
      validAddress: next == null
          ? null
          : _addressText(
              context,
              fixture.value,
              explorerUrl: fixture.explorerUrl,
            ),
      error: fixture.error,
      kind: fixture.kind,
      amountSat: fixture.amountSat,
    );
    void back() => AtlasLink.back(context, fallbackEntryId: 'home-wallet');
    if (fixture.standalone) {
      return SendAddressPage(
        isSweep: fixture.isSweep,
        loading: false,
        recipient: address,
        additionalRecipients: const WalletEmptySlot(),
        errors: const WalletEmptySlot(),
        onSettings: null,
        footer: SendAddressContinue(onContinue: onContinue),
        onBack: back,
      );
    }
    return _payment(
      context,
      fixture: SendAmountFixture.bitcoin,
      recipient: address,
      ready: false,
      showSettings: fixture.showSettings,
      showMax: false,
      onContinue: onContinue,
      onBack: back,
    );
  }

  Widget _amountPage(BuildContext context, SendAmountFixture fixture) {
    final next = fixture.confirmVariant;
    return _payment(
      context,
      fixture: fixture,
      recipient: const WalletEmptySlot(),
      ready: true,
      showSettings: fixture.showSettings,
      showMax: fixture.showMax,
      onContinue: next == null ? null : () => _select(context, next),
      onBack: () => _select(context, fixture.recipientVariant),
      onConsolidate: switch (fixture.consolidationWalletId) {
        final walletId? => () => AtlasLink.follow(
          context,
          AtlasNavigationAction.consolidate,
          pathParameters: {'walletId': walletId},
        ),
        null => null,
      },
    );
  }

  void _select(BuildContext context, String variant) =>
      AtlasFixtureVariants.select(context, entry.id, variant);

  Widget _payment(
    BuildContext context, {
    required SendAmountFixture fixture,
    required Widget recipient,
    required bool ready,
    required bool showSettings,
    required bool showMax,
    required VoidCallback? onContinue,
    required VoidCallback onBack,
    VoidCallback? onConsolidate,
  }) {
    final demo = AtlasWalletScope.of(context);
    final wallet = demoWallet(fixture.walletId);
    return AtlasAmountPreview(
      key: ValueKey((fixture.amountVariant, ready)),
      initialSat: fixture.sats,
      editable: true,
      builder: (controller) => SendPaymentPage(
        recipient: recipient,
        amount: (
          canonicalUnit: BitcoinUnit.sats,
          controller:
              controller ?? (throw StateError('Missing preview controller')),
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
      ),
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

  PaymentReviewPage _confirm(BuildContext context, SendAmountFixture fixture) {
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
        note: sendDemoNote,
        fiat: (currency: demo.currency, rate: demoWalletPrice(demo.currency)),
        reference: fixture.reference,
        feeComponents: fixture.feeComponents,
        providerFeePercent: fixture.providerFeePercent,
        feePriority: fixture.feePriority,
        swapFeeSheet: fixture.invoice,
        lightningSwapExplanation: fixture.invoice,
      ),
      onNote: _inert,
      onBack: () => _select(context, fixture.amountVariant),
      footer: const PaymentReviewAction(kind: .confirm, onPressed: null),
    );
  }
}
