import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_exchange_account_overlays.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:exchange_pages/exchange_pages.dart' show ExchangeAuthPage;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeAuthFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeAuthFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      void exit() {
        if (GoRouterState.of(context).uri.queryParameters['from'] ==
                'settings' &&
            context.canPop()) {
          context.pop();
        } else {
          context.go(AtlasLink.locationOf('home-wallet'));
        }
      }

      final variant = AtlasFixtureVariants.of(context, entry.id);
      const browsing = ExchangeAuthPage.browsing(content: Offstage());
      return switch (variant) {
        'loading' => const ExchangeAuthPage.loading(),
        'failure' => ExchangeAuthPage.failure(
          error: 'Oops! Something went wrong',
          retryLabel: 'Retry',
          onExit: exit,
          onRetry: () =>
              AtlasFixtureVariants.select(context, entry.id, 'loading'),
        ),
        'browsing' => browsing,
        'login-failure' => AtlasExchangeLoginFailure(
          onDismissed: (_) =>
              AtlasFixtureVariants.select(context, entry.id, 'browsing'),
          child: browsing,
        ),
        _ => ExchangeAuthPage.unavailable(
          title: 'BULL Exchange',
          message: 'Trading is unavailable.',
          retryLabel: 'Retry',
          onExit: () => context.go(AtlasLink.locationOf('home-wallet')),
          onRetry: () =>
              AtlasFixtureVariants.select(context, entry.id, 'loading'),
        ),
      };
    },
  );
}
