import 'package:atlas/atlas_entry.dart';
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
    builder: (context) => ExchangeSettingsPage(
      title: 'Exchange Settings',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      entries: [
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
          onTap: () => AtlasLink.open(context, 'exchange-default-wallets'),
        ),
        (
          icon: Icons.settings,
          label: 'App Settings',
          onTap: () => AtlasLink.open(context, 'exchange-app-settings'),
        ),
        (icon: Icons.upload_file, label: 'Secure File Upload', onTap: () {}),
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
      accountActions: BullSettingsEntryItem(
        icon: Icons.logout,
        title: 'Log Out',
        onTap: () => _confirmLogout(context),
      ),
    ),
  );
}

// The real account screen offers Exchange Access through its failed logout
// snackbar, not through an additional row in the settings list.
Future<void> _confirmLogout(BuildContext context) async {
  final confirmed = await BullBottomSheet.show<bool>(
    context: context,
    child: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(BullSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BullIcon(Icons.logout, size: BullSpacing.xxl),
            const Gap(BullSpacing.md),
            Semantics(header: true, child: const BullText('Confirm Logout')),
            const Gap(BullSpacing.xs),
            const BullText(
              'Are you sure you want to log out of your Bull Bitcoin account? You will need to log in again to access exchange features.',
            ),
            const Gap(BullSpacing.lg),
            Builder(
              builder: (sheetContext) => Row(
                children: [
                  Expanded(
                    child: BullButton.secondary(
                      label: 'Cancel',
                      onPressed: () => Navigator.of(sheetContext).pop(false),
                    ),
                  ),
                  const Gap(BullSpacing.sm),
                  Expanded(
                    child: BullButton.primary(
                      label: 'Logout',
                      onPressed: () => Navigator.of(sheetContext).pop(true),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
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
