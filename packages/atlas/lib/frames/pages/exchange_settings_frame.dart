import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_exchange_account_overlays.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/viewer/atlas_fixture_lifecycle.dart';
import 'package:bull_ui/bull_ui.dart' show BullInfoTone;
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeDeleteAccountEntry,
        ExchangeDisableSheet,
        ExchangeLocalizations,
        ExchangeSettingsEntry,
        ExchangeSettingsPage,
        ExchangeSettingsProfile,
        ExchangeSettingsSection,
        ExchangeVerificationLevel;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum _Preview { signedIn, signedOut, disabled, unreadable, incomplete }

class ExchangeSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;
  const ExchangeSettingsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final loc = ExchangeLocalizations.of(context);
      final ready =
          GoRouterState.of(context).uri.queryParameters['accountReady'] ==
          'true';
      final variant = AtlasFixtureVariants.of(
        context,
        entry.id,
        fallback:
            ready ||
                entry.id == 'exchange-settings' ||
                entry.id == 'exchange-account'
            ? 'signed-in'
            : 'signed-out',
      );
      return AtlasFixtureState<(String, _Preview)>(
        builder: (context, change, setPreview) {
          final websiteOnly = variant == 'website-only';
          final preview = switch (change) {
            (final source, final preview) when source == variant => preview,
            _ => switch (variant) {
              'website-only' || 'signed-in' => _Preview.signedIn,
              'unreadable' => _Preview.unreadable,
              'sign-out-incomplete' => _Preview.incomplete,
              'disabled' => _Preview.disabled,
              _ => _Preview.signedOut,
            },
          };
          void update(_Preview next) => setPreview((variant, next));
          return ExchangeSettingsPage(
            showSwitch: preview != _Preview.signedIn,
            showSwitchHint: !websiteOnly,
            enabled:
                preview == _Preview.signedIn || preview == _Preview.signedOut,
            onChanged:
                preview == _Preview.unreadable ||
                    preview == _Preview.incomplete ||
                    (websiteOnly && preview == _Preview.disabled)
                ? null
                : (enabled) =>
                      update(enabled ? _Preview.signedOut : _Preview.disabled),
            onBack: () {
              if (entry.id == 'exchange-account' &&
                  preview != _Preview.signedIn) {
                context.go(AtlasLink.locationOf('settings-hub'));
              } else {
                AtlasLink.back(context, fallbackEntryId: 'settings-hub');
              }
            },
            notices: [
              if (preview == _Preview.incomplete)
                (
                  message: loc.exchangeAccessLogoutIncomplete,
                  tone: BullInfoTone.warning,
                  primary: (
                    label: loc.exchangeAccessRetryLogout,
                    onPressed: () => update(_Preview.disabled),
                  ),
                  secondary: null,
                ),
              if (preview == _Preview.unreadable)
                (
                  message: loc.exchangeAccessUnreadable,
                  tone: BullInfoTone.warning,
                  primary: (label: loc.exchangeTradingRetry, onPressed: () {}),
                  secondary: (
                    label: loc.exchangeAccessReset,
                    onPressed: () async {
                      final confirmed = await ExchangeDisableSheet.showReset(
                        context,
                      );
                      if (context.mounted && confirmed == true) {
                        update(_Preview.disabled);
                      }
                    },
                  ),
                ),
              if (websiteOnly)
                (
                  message: loc.exchangeLandingDisclaimerNotAvailable,
                  tone: BullInfoTone.info,
                  primary: null,
                  secondary: null,
                ),
            ],
            signIn: preview == _Preview.signedOut && !websiteOnly
                ? (
                    label: loc.exchangeAccessSignIn,
                    onPressed: () => AtlasLink.open(
                      context,
                      'exchange-auth',
                      queryParameters: const {'from': 'settings'},
                    ),
                  )
                : null,
            logOut: preview == _Preview.signedIn
                ? (
                    label: loc.exchangeLogOut,
                    onPressed: () async {
                      final confirmed = await ExchangeDisableSheet.showLogOut(
                        context,
                      );
                      if (context.mounted && confirmed == true) {
                        update(_Preview.signedOut);
                      }
                    },
                  )
                : null,
            profile: preview == _Preview.signedIn && !websiteOnly
                ? ExchangeSettingsProfile(
                    name: 'Maya Finch',
                    userNumber: '70421836',
                    verification: ExchangeVerificationLevel.identityVerified,
                    onTap: () =>
                        AtlasLink.open(context, 'exchange-account-info'),
                  )
                : null,
            sections: preview == _Preview.signedIn && !websiteOnly
                ? _sections(context)
                : const [],
            accountActions: preview == _Preview.signedIn && websiteOnly
                ? ExchangeDeleteAccountEntry(
                    onTap: () =>
                        AtlasExchangeAccountOverlays.requestDeletion(context),
                  )
                : null,
          );
        },
      );
    },
  );
}

List<ExchangeSettingsSection> _sections(BuildContext context) {
  final loc = ExchangeLocalizations.of(context);
  ExchangeSettingsEntry row(
    String label,
    IconData icon,
    String destination, {
    String? subtitle,
  }) => (
    label: label,
    icon: icon,
    subtitle: subtitle,
    onTap: () => AtlasLink.open(context, destination),
  );
  return [
    (
      key: null,
      title: loc.exchangeSettingsAccountGroup,
      entries: [
        row(
          loc.exchangeSettingsSecuritySettingsTitle,
          Icons.security,
          'exchange-security',
          subtitle: loc.exchangeSettingsSecuritySubtitle,
        ),
        row(
          loc.exchangeStatisticsTitle,
          Icons.bar_chart,
          'exchange-statistics',
        ),
        row(
          loc.exchangeSettingsReferralsTitle,
          Icons.share_outlined,
          'exchange-referrals',
        ),
      ],
    ),
    (
      key: null,
      title: loc.exchangeSettingsPaymentsGroup,
      entries: [
        row(
          loc.exchangeSettingsRecipientsTitle,
          Icons.people_outline,
          'exchange-pay',
        ),
        row(
          loc.exchangeBitcoinWalletsTitle,
          Icons.account_balance_wallet_outlined,
          'exchange-default-wallets',
        ),
        row(
          loc.exchangeSettingsTransactionsTitle,
          Icons.receipt_long_outlined,
          'activity-exchange',
        ),
      ],
    ),
    (
      key: null,
      title: loc.settingsAccountSettingsTitle,
      entries: [
        row(
          loc.settingsAppSettingsTitle,
          Icons.settings_outlined,
          'exchange-app-settings',
        ),
        row(
          loc.exchangeFileUploadTitle,
          Icons.upload_file,
          'exchange-secure-upload',
        ),
      ],
    ),
  ];
}
