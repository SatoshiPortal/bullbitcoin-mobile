import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_exchange_account_overlays.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeAuthFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeAuthFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      void exit() =>
          AtlasLink.back(context, fallbackEntryId: 'exchange-access');
      final variant = AtlasFixtureVariants.of(context, entry.id);
      const browsing = ExchangeAuthPage.browsing(
        hostContentLabel: 'External sign-in page is not rendered in the atlas.',
      );
      return switch (variant) {
        'loading' => const ExchangeAuthPage.loading(),
        'failure' => ExchangeAuthPage.failure(
          error: 'Could not load sign-in. Tap to retry.',
          onExit: exit,
          onRetry: () =>
              AtlasFixtureVariants.select(context, entry.id, 'loading'),
        ),
        'browsing' => browsing,
        'login-failure' => AtlasExchangeLoginFailure(
          onDismissed: (retry) => AtlasFixtureVariants.select(
            context,
            entry.id,
            retry ? 'loading' : 'browsing',
          ),
          child: browsing,
        ),
        _ => ExchangeAuthPage.unavailable(
          title: 'BULL Exchange',
          message: 'Trading is unavailable.',
          retryLabel: 'Retry',
          onExit: exit,
          onRetry: () =>
              AtlasFixtureVariants.select(context, entry.id, 'loading'),
        ),
      };
    },
  );
}
