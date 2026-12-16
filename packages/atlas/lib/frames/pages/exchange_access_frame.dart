import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeAccessFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeAccessFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final initialIncomplete =
          GoRouterState.of(context).uri.queryParameters['signOutIncomplete'] ==
          'true';
      final incomplete =
          AtlasFixtureVariants.of(
            context,
            entry.id,
            fallback: initialIncomplete ? 'sign-out-incomplete' : 'enabled',
          ) ==
          'sign-out-incomplete';
      return ExchangeAccessPage(
        settingsTitle: 'BULL Exchange',
        settingsLabel: 'Exchange features',
        settingsOnHint: 'Exchange features are enabled.',
        settingsOffHint: 'Enable to sign in or create a Bull Bitcoin account.',
        logoutIncomplete: 'Sign out is incomplete. Finish signing out before enabling exchange.',
        retryLogout: 'Finish signing out',
        expiring: 'Your session expired. Signing you out on this device.',
        unreadable: 'Exchange access could not be read. Retry or reset it.',
        exchangeTradingRetry: 'Retry',
        reset: 'Reset exchange access',
        settingsErrorSavingSetting:
            'That setting could not be saved. Please try again.',
        settingsAccountSettingsTitle: 'Account Settings',
        signIn: 'Sign in or create an account',
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),

        description: 'Show Buy, Sell and Pay on the home screen. Swap remains available.',
        showControls: !incomplete,
        showIncomplete: incomplete,
        showUnreadable: false,
        showExpiring: false,
        showError: false,
        signedIn: false,
        enabled: !incomplete,
        busy: false,
        activationAllowed: true,
        canChange: true,
        onRetrySignOut: () {},
        onRetry: () {},
        onReset: () {},
        onOpenAccount: () => AtlasLink.open(context, 'exchange-settings'),
        onAuthenticate: () => AtlasLink.open(
          context,
          'exchange-auth',
          queryParameters: {'from': 'settings'},
        ),
        onChanged: (_) {},
      );
    },
  );
}
