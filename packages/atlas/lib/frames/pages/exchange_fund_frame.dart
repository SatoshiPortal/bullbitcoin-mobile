import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeFundInstructions,
        ExchangeFundInstructionsPage,
        ExchangeFundMethodsPage,
        ExchangeLocalizations;
import 'package:material_ui/material_ui.dart';

final class ExchangeFundFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeFundFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final loc = ExchangeLocalizations.of(context);
      final variant = AtlasFixtureVariants.of(context, entry.id);
      void select(String state) =>
          AtlasFixtureVariants.select(context, entry.id, state);
      void exit() =>
          AtlasLink.back(context, fallbackEntryId: 'exchange-dashboard');
      if (variant == 'interac') {
        return ExchangeFundInstructionsPage(
          onBack: () => select('canada'),
          onDone: exit,
          instructions: ExchangeFundInstructions(
            heading: loc.fundExchangeETransferTitle,
            intro: [
              [(text: loc.fundExchangeETransferDescription, bold: false)],
            ],
            note: loc.fundExchangeETransferNoCryptoNote,
            rows: [
              (
                label: loc.fundExchangeETransferLabelBeneficiaryName,
                value: 'Demo Exchange',
                help: null,
                notice: null,
              ),
              (
                label: loc.fundExchangeETransferLabelEmail,
                value: 'deposit@example.invalid',
                help: null,
                notice: null,
              ),
            ],
          ),
        );
      }
      if (variant == 'sepa') {
        return ExchangeFundInstructionsPage(
          onBack: () => select('europe'),
          onDone: exit,
          instructions: ExchangeFundInstructions(
            heading: loc.fundExchangeSepaTitle,
            intro: [
              [
                (text: loc.fundExchangeSepaDescription, bold: false),
                (text: loc.fundExchangeSepaDescriptionExactly, bold: true),
              ],
            ],
            notice: loc.fundExchangeInstantSepaInfo,
            rows: [
              (
                label: loc.fundExchangeLabelIban,
                value: 'XX00 DEMO 0000 0000',
                help: null,
                notice: null,
              ),
              (
                label: loc.fundExchangeLabelBeneficiaryName,
                value: 'Demo Exchange',
                help: null,
                notice: loc.fundExchangeInfoBeneficiaryNameLeonod,
              ),
              (
                label: loc.fundExchangeLabelTransferCode,
                value: 'DEMO-0042',
                help: null,
                notice: loc.fundExchangeInfoPaymentDescription,
              ),
            ],
          ),
        );
      }
      final locations = {
        'canada': loc.fundExchangeJurisdictionCanada,
        'europe': loc.fundExchangeJurisdictionEurope,
      };
      return ExchangeFundMethodsPage<String>(
        onBack: exit,
        busy: variant == 'loading',
        restricted: variant == 'restricted',
        picking: variant != 'loading' && variant != 'restricted',
        jurisdiction: locations.containsKey(variant) ? variant : 'canada',
        jurisdictions: [
          for (final region in locations.entries)
            (value: region.key, label: region.value),
        ],
        onJurisdiction: select,
        methods: variant == 'europe'
            ? [
                (
                  title: loc.fundExchangeMethodInstantSepa,
                  subtitle: loc.fundExchangeMethodInstantSepaSubtitle,
                  onTap: () => select('sepa'),
                ),
              ]
            : [
                (
                  title: loc.fundExchangeMethodEmailETransfer,
                  subtitle: loc.fundExchangeMethodEmailETransferSubtitle,
                  onTap: () => select('interac'),
                ),
              ],
      );
    },
  );
}
