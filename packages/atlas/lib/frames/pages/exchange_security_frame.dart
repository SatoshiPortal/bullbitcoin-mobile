import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:exchange_pages/exchange_pages.dart' show ExchangeSecurityPage;
import 'package:material_ui/material_ui.dart';

class ExchangeSecurityFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeSecurityFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ExchangeSecurityPage(
      title: 'Security',
      description: 'Manage 2FA and password',
      accessSettingsLabel: 'Access Settings',
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'exchange-settings'),
      onAccessSettings:
          AtlasFixtureVariants.of(context, entry.id) == 'unavailable'
          ? null
          : () {},
    ),
  );
}
