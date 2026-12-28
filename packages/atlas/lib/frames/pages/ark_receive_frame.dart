import 'package:address_view_pages/address_view_pages.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/ark_demo.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:atlas/viewer/atlas_amount_preview.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receive_pages/receive_pages.dart';

/// What each Lightning variant of the receive route shows: the amount typed,
/// the invoice made from it and what the wallet keeps once the fee is paid.
typedef _Amount = ({int sats, int? net, String? invoice, bool rejected});

const _amounts = <String, _Amount>{
  'lightning-amount': (sats: 25000, net: null, invoice: null, rejected: false),
  'lightning-invoice': (
    sats: 25000,
    net: demoArkReceiveNet,
    invoice: demoArkInvoice25000,
    rejected: false,
  ),
  'lightning-large': (sats: 100000, net: null, invoice: null, rejected: false),
  'lightning-invoice-large': (
    sats: 100000,
    net: demoArkLargeReceiveNet,
    invoice: demoArkInvoice100000,
    rejected: false,
  ),
  'lightning-empty': (sats: 0, net: null, invoice: null, rejected: false),
  'lightning-minimum': (sats: 369, net: null, invoice: null, rejected: false),
  'lightning-rejected': (sats: 369, net: null, invoice: null, rejected: true),
  'lightning-low': (sats: 370, net: null, invoice: null, rejected: false),
  'lightning-invoice-low': (
    sats: 370,
    net: demoArkMinimumNet,
    invoice: demoArkInvoice370,
    rejected: false,
  ),
};

/// The variant an amount typed in the field selects.
/// Intermediate input stays in the field until it matches a fixture amount.
const _typed = {
  '': 'lightning-empty',
  '369': 'lightning-minimum',
  '370': 'lightning-low',
  '25000': 'lightning-amount',
  '100000': 'lightning-large',
};

/// The variant that creating the request moves to.
const _created = {
  'lightning-amount': 'lightning-invoice',
  'lightning-large': 'lightning-invoice-large',
  'lightning-low': 'lightning-invoice-low',
  'lightning-minimum': 'lightning-rejected',
  'lightning-rejected': 'lightning-rejected',
  'lightning-empty': 'lightning-empty',
};

class ArkReceiveFrame extends StatelessWidget {
  const ArkReceiveFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      final amount = _amounts[variant];
      final lightning = amount != null;
      final shown = switch (amount?.sats) {
        null || 0 => '',
        final sats => sats.toString(),
      };
      final invoice = amount?.invoice;
      void openAddress() => ReceiveAddressSheet.show(
        context,
        builder: (_) => ReceiveAddressSheet(
          address: demoArkAddress,
          request: demoArkAddress,
          onShare: () {},
        ),
      );
      void copyAddress() => copyReceiveFixture(context, demoArkAddress);
      return ArkReceivePage(
        lightning: lightning,
        loading: false,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'ark-account'),
        onSelect: (value) => AtlasFixtureVariants.select(
          context,
          entry.id,
          value ? 'lightning-amount' : 'ark',
        ),
        child: amount == null
            ? ReceiveQrPage(
                isLightning: false,
                qrPayload: demoArkAddress,
                addressText: demoArkAddress,
                address: ReceiveAddressText(
                  demoArkAddress,
                  onOpen: openAddress,
                  onCopy: copyAddress,
                ),
                onOpenAddress: openAddress,
                onCopyAddress: copyAddress,
              )
            : invoice == null
            ? ReceiveAmountPage(
                amountInput: AtlasAmountPreview(
                  key: ValueKey(variant),
                  initialSat: amount.sats == 0 ? null : amount.sats,
                  editable: true,
                  builder: (controller) => ReceiveAmountField(
                    controller:
                        controller ??
                        (throw StateError('Missing preview controller')),
                    readOnly: false,
                    isLiquid: false,
                    framed: false,
                    hero: true,
                    defaultCurrencyCode: 'USD',
                    currencies: receiveQuotes,
                    // The field reports its initial text too; only an edit moves on.
                    onEntryChanged: (entered) {
                      final typed = entered.sats?.toString() ?? '';
                      if (_typed[typed] case final next?
                          when entered.isEdit && typed != shown) {
                        AtlasFixtureVariants.select(context, entry.id, next);
                      }
                    },
                  ),
                ),
                failure: amount.rejected
                    ? const ArkRequestRejected().text(context)
                    : null,
                action: ReceiveAmountAction.createInvoice,
                onContinue: amount.sats == 0
                    ? null
                    : () => AtlasFixtureVariants.select(
                        context,
                        entry.id,
                        _created[variant] ?? 'lightning-invoice',
                      ),
              )
            : ReceiveQrPage(
                isLightning: true,
                qrPayload: invoice,
                addressText: invoice,
                address: ReceiveInvoicePreview(
                  data: invoice,
                  clipboardText: invoice,
                ),
                onOpenAddress: () => ReceiveInvoicePreview.showDetail(
                  context,
                  data: invoice,
                  clipboardText: invoice,
                ),
                onCopyAddress: () => copyReceiveFixture(context, invoice),
                invoice: ReceiveInvoiceData(
                  amount: receiveFixtureAmount(amount.sats),
                  fees: receiveFixtureAmount(demoArkLightningReceiveFee),
                  net: switch (amount.net) {
                    final net? => receiveFixtureAmount(net),
                    null => null,
                  },
                  note: '',
                ),
                onEditAmount: () => AtlasFixtureVariants.select(
                  context,
                  entry.id,
                  'lightning-amount',
                ),
              ),
      );
    },
  );
}
