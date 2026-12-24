import 'package:ark_pages/ark_pages.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/ark_demo.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:material_ui/material_ui.dart';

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
      return ArkReceivePage(
        data: ArkReceiveData(
          lightning: lightning,
          loading: false,
          hidden: AtlasWalletScope.of(context).hideAmounts,
          failure: amount?.rejected == true ? const ArkRequestRejected() : null,
          destination: !lightning ? demoArkAddress : amount.invoice,
          destinationKind: !lightning
              ? ArkReceiveDestinationKind.ark
              : amount.invoice == null
              ? null
              : ArkReceiveDestinationKind.lightning,
          feeSats: amount?.invoice == null ? null : demoArkLightningReceiveFee,
          netSats: amount?.net,
          netFiat: switch (amount?.net) {
            final net? => demoArkFiatValue(net),
            null => null,
          },
        ),
        amountInput: lightning && amount.invoice == null
            ? ArkReceiveAmountField(
                input: shown,
                readOnly: false,
                equivalent: amount.sats == 0
                    ? null
                    : demoArkFiatValue(amount.sats),
                // The field reports its initial text too; only an edit moves on.
                onAmountChanged: (value) {
                  if (_typed[value] case final next? when value != shown) {
                    AtlasFixtureVariants.select(context, entry.id, next);
                  }
                },
              )
            : null,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'ark-account'),
        onSelect: (value) => AtlasFixtureVariants.select(
          context,
          entry.id,
          value ? 'lightning-amount' : 'ark',
        ),
        onCopy: (value) => copyReceiveFixture(context, value),
        onGenerate: switch (amount?.sats) {
          null || 0 => null,
          _ => () => AtlasFixtureVariants.select(
            context,
            entry.id,
            _created[variant] ?? 'lightning-invoice',
          ),
        },
      );
    },
  );
}
