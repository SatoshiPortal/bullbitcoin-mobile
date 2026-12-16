import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeSettingsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final websiteOnly =
          AtlasFixtureVariants.of(context, entry.id) == 'website-only';
      return ExchangeSettingsPage(
        title: 'Exchange Settings',
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        entries: websiteOnly
            ? const []
            : [
                (
                  icon: Icons.account_circle,
                  label: 'Account Information',
                  onTap: () => AtlasLink.open(context, 'exchange-account-info'),
                ),
                (
                  icon: Icons.security,
                  label: 'Security Settings',
                  onTap: () => AtlasLink.open(context, 'exchange-security'),
                ),
                (icon: Icons.people, label: 'Recipients', onTap: () {}),
                (icon: Icons.history, label: 'Transactions', onTap: () {}),
                (
                  icon: Icons.currency_bitcoin,
                  label: 'Default Bitcoin Wallets',
                  onTap: () =>
                      AtlasLink.open(context, 'exchange-default-wallets'),
                ),
                (
                  icon: Icons.settings,
                  label: 'App Settings',
                  onTap: () => AtlasLink.open(context, 'exchange-app-settings'),
                ),
                (
                  icon: Icons.upload_file,
                  label: 'Secure File Upload',
                  onTap: () =>
                      AtlasLink.open(context, 'exchange-secure-upload'),
                ),
                (
                  icon: Icons.bar_chart,
                  label: 'Statistics',
                  onTap: () => AtlasLink.open(context, 'exchange-statistics'),
                ),
                (
                  icon: Icons.share,
                  label: 'Referrals',
                  onTap: () => AtlasLink.open(context, 'exchange-referrals'),
                ),
              ],
        accountActions: ExchangeSettingsRows(
          entries: [
            if (websiteOnly)
              (
                icon: Icons.delete_forever,
                label: 'Delete Account',
                onTap: () => _confirmDeletion(context),
              ),
            (
              icon: Icons.logout,
              label: 'Log Out',
              onTap: () => _confirmLogout(context),
            ),
          ],
        ),
      );
    },
  );
}

Future<void> _confirmDeletion(BuildContext context) =>
    BullBottomSheet.show<void>(
      context: context,
      child: Builder(
        builder: (sheetContext) => ExchangeAccountConfirmationSheet(
          icon: Icons.delete_forever,
          title: 'Delete Account',
          description: 'This will send an account deletion request to our support team. Your account will be deleted within 5 working days.',
          descriptionMaxLines: 5,
          cancelLabel: 'Cancel',
          confirmLabel: 'Delete Account',
          onCancel: () => Navigator.of(sheetContext).pop(),
          onConfirm: () => Navigator.of(sheetContext).pop(),
        ),
      ),
    );

// The real account screen offers Exchange Access through its failed logout
// snackbar, not through an additional row in the settings list.
Future<void> _confirmLogout(BuildContext context) async {
  final confirmed = await BullBottomSheet.show<bool>(
    context: context,
    child: Builder(
      builder: (sheetContext) => ExchangeAccountConfirmationSheet(
        icon: Icons.logout,
        title: 'Confirm Logout',
        description: 'Are you sure you want to log out of your Bull Bitcoin account? You will need to log in again to access exchange features.',
        descriptionMaxLines: 4,
        cancelLabel: 'Cancel',
        confirmLabel: 'Logout',
        onCancel: () => Navigator.of(sheetContext).pop(false),
        onConfirm: () => Navigator.of(sheetContext).pop(true),
      ),
    ),
  );
  if (confirmed != true || !context.mounted) return;
  BullSnackBar.show(
    context,
    message: 'Sign out didn\'t finish on this device.',
    actionLabel: 'Finish signing out',
    onAction: () => AtlasLink.open(context, 'exchange-access'),
  );
}
