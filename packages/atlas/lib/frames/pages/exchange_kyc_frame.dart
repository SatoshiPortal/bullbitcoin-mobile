import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeKycFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeKycFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ExchangeDashboardSurface(
      body: switch (AtlasFixtureVariants.of(context, entry.id)) {
        'loading' => const ExchangeKycPage.loading(),
        'ready' => const ExchangeKycPage.ready(
          body: ExternalWebContentPreview(
            message: 'External verification page is not rendered in the atlas.',
          ),
        ),
        _ => ExchangeKycPage.failure(
          message: 'Could not load verification. Tap to retry.',
          onClose: () =>
              AtlasLink.back(context, fallbackEntryId: 'exchange-dashboard'),
          onRetry: () =>
              AtlasFixtureVariants.select(context, entry.id, 'loading'),
        ),
      },
    ),
  );
}
