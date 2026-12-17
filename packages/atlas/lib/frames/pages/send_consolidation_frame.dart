import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';

class SendConsolidationFrame extends StatelessWidget {
  const SendConsolidationFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialPathParameters: const {'walletId': 'demo-liquid'},
    builder: (context) => ConsolidationPage(
      amountLocale: Localizations.localeOf(context).toLanguageTag(),
      status: AtlasFixtureVariants.of(context, entry.id) == 'success'
          ? ConsolidationPageStatus.success
          : ConsolidationPageStatus.review,
      review: const (
        amountSat: 612000,
        feeSat: 960,
        outputs: 300,
        transactions: 2,
      ),
      onBack: () {
        if (AtlasFixtureVariants.of(context, entry.id) == 'success') {
          context.go(AtlasLink.locationOf('home-wallet'));
        } else {
          AtlasLink.back(context, fallbackEntryId: 'home-wallet');
        }
      },
      onSubmit: () {},
    ),
  );
}
