import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeAccountOverviewPage,
        ExchangeLocalizations,
        ExchangeVerificationLevel;
import 'package:material_ui/material_ui.dart';

final class ExchangeAccountFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeAccountFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final loc = ExchangeLocalizations.of(context);
      final variant = AtlasFixtureVariants.of(context, entry.id);
      return ExchangeAccountOverviewPage(
        info: variant == 'loading'
            ? null
            : (
                userNumber: '0042',
                verification: ExchangeVerificationLevel.identityVerified,
                email: 'demo@example.invalid',
                firstName: 'Demo',
                lastName: 'Account',
              ),
        loading: variant == 'loading',
        logOutFailed: variant == 'logout-failed',
        onBack: () =>
            AtlasLink.back(context, fallbackEntryId: 'exchange-dashboard'),
        onProfile: () => AtlasLink.open(context, 'exchange-account-info'),
        onLogOut: () => AtlasLink.open(context, 'exchange-landing'),
        rows: [
          for (final (icon, label, route) in [
            (
              Icons.security,
              loc.exchangeSettingsSecuritySettingsTitle,
              'exchange-security',
            ),
            (
              Icons.people_outline,
              loc.exchangeSettingsRecipientsTitle,
              'exchange-pay',
            ),
            (
              Icons.receipt_long_outlined,
              loc.exchangeSettingsTransactionsTitle,
              'activity-exchange',
            ),
            (
              Icons.account_balance_wallet_outlined,
              loc.exchangeBitcoinWalletsTitle,
              'exchange-default-wallets',
            ),
            (Icons.tune, loc.settingsAppSettingsTitle, 'exchange-app-settings'),
            (
              Icons.upload_file,
              loc.exchangeFileUploadTitle,
              'exchange-secure-upload',
            ),
            (
              Icons.bar_chart,
              loc.exchangeStatisticsTitle,
              'exchange-statistics',
            ),
            (
              Icons.share_outlined,
              loc.exchangeSettingsReferralsTitle,
              'exchange-referrals',
            ),
          ])
            (
              icon: icon,
              label: label,
              subtitle: null,
              onTap: () => AtlasLink.open(context, route),
            ),
        ],
      );
    },
  );
}
