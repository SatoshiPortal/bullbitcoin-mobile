import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_exchange_account_overlays.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeSettingsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      final websiteOnly = variant == 'website-only';
      final signedOut = variant == 'signed-out';
      void signIn() => AtlasLink.open(context, 'exchange-landing');
      void open(String target) {
        if (signedOut) {
          AtlasExchangeAccountOverlays.requireSignIn(
            context,
            title: 'You Are Not Logged in',
            message: 'Please log in to your Bull Bitcoin account to access exchange settings.',
            signInLabel: 'LOGIN',
            onSignIn: signIn,
          );
        } else {
          AtlasLink.open(context, target);
        }
      }

      return ExchangeSettingsPage(
        title: 'Exchange Settings',
        entries: websiteOnly
            ? const []
            : [
                (
                  action: ExchangeSettingsAction.accountInformation,
                  label: 'Account Information',
                  onTap: () => open('exchange-account-info'),
                ),
                (
                  action: ExchangeSettingsAction.security,
                  label: 'Security Settings',
                  onTap: () => open('exchange-security'),
                ),
                (
                  action: ExchangeSettingsAction.recipients,
                  label: 'Recipients',
                  onTap: () => open('exchange-pay'),
                ),
                (
                  action: ExchangeSettingsAction.transactions,
                  label: 'Transactions',
                  onTap: () => open('activity-exchange'),
                ),
                (
                  action: ExchangeSettingsAction.defaultWallets,
                  label: 'Default Bitcoin Wallets',
                  onTap: () => open('exchange-default-wallets'),
                ),
                (
                  action: ExchangeSettingsAction.appPreferences,
                  label: 'App Settings',
                  onTap: () => open('exchange-app-settings'),
                ),
                (
                  action: ExchangeSettingsAction.secureUpload,
                  label: 'Secure File Upload',
                  onTap: () => open('exchange-secure-upload'),
                ),
                (
                  action: ExchangeSettingsAction.statistics,
                  label: 'Statistics',
                  onTap: () => open('exchange-statistics'),
                ),
                (
                  action: ExchangeSettingsAction.referrals,
                  label: 'Referrals',
                  onTap: () => open('exchange-referrals'),
                ),
                if (signedOut)
                  (
                    action: ExchangeSettingsAction.signIn,
                    label: 'Log In',
                    onTap: signIn,
                  ),
              ],
        accountActions: signedOut
            ? null
            : [
                if (websiteOnly)
                  (
                    action: ExchangeSettingsAction.deletion,
                    label: 'Delete Account',
                    onTap: () => _confirmDeletion(context),
                  ),
                (
                  action: ExchangeSettingsAction.signOut,
                  label: 'Log Out',
                  onTap: () => _confirmLogout(context),
                ),
              ],
      );
    },
  );
}

Future<void> _confirmDeletion(BuildContext context) async {
  final confirmed = await AtlasExchangeAccountOverlays.confirm(context, (
    kind: ExchangeAccountConfirmation.deletion,
    title: 'Delete Account',
    description: 'This will send an account deletion request to our support team. Your account will be deleted within 5 working days.',
    cancelLabel: 'Cancel',
    confirmLabel: 'Delete Account',
  ));
  if (confirmed && context.mounted) {
    await AtlasExchangeAccountOverlays.showDeletionRequested(context);
  }
}

// The real account screen offers Exchange Access through its failed logout
// snackbar, not through an additional row in the settings list.
Future<void> _confirmLogout(BuildContext context) async {
  final confirmed = await AtlasExchangeAccountOverlays.confirm(context, (
    kind: ExchangeAccountConfirmation.signOut,
    title: 'Confirm Logout',
    description: 'Are you sure you want to log out of your Bull Bitcoin account? You will need to log in again to access exchange features.',
    cancelLabel: 'Cancel',
    confirmLabel: 'Logout',
  ));
  if (!confirmed || !context.mounted) return;
  AtlasExchangeAccountOverlays.showIncompleteSignOut(
    context,
    message: 'Sign out didn\'t finish on this device.',
    actionLabel: 'Finish signing out',
    onAction: () {
      AtlasFixtureVariants.select(
        context,
        'exchange-access',
        'sign-out-incomplete',
      );
      AtlasLink.open(
        context,
        'exchange-access',
        queryParameters: {'signOutIncomplete': 'true'},
      );
    },
  );
}
