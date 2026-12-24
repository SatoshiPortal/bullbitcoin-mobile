import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_exchange_account_overlays.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart' show BullInfoTone, BullStatusTone;
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum _Preview { signedIn, signedOut, disabled, unreadable, incomplete }

class ExchangeSettingsFrame extends StatefulWidget {
  final AtlasEntry entry;
  const ExchangeSettingsFrame({required this.entry, super.key});

  @override
  State<ExchangeSettingsFrame> createState() => _ExchangeSettingsFrameState();
}

class _ExchangeSettingsFrameState extends State<ExchangeSettingsFrame> {
  final _preview = ValueNotifier<(String, _Preview)?>(null);

  @override
  void dispose() {
    _preview.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) {
      final entry = widget.entry;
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
      return ValueListenableBuilder(
        valueListenable: _preview,
        builder: (context, change, _) {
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
          void update(_Preview next) => _preview.value = (variant, next);
          return ExchangeSettingsPage(
            title: 'Exchange',
            switchTitle: 'Exchange features',
            switchSubtitle: websiteOnly ? null : 'Show Exchange on Wallet Home',
            showSwitch: preview != _Preview.signedIn,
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
                  message: 'Sign out is incomplete. Finish signing out before enabling exchange.',
                  tone: BullInfoTone.warning,
                  primary: (
                    label: 'Finish signing out',
                    onPressed: () => update(_Preview.disabled),
                  ),
                  secondary: null,
                ),
              if (preview == _Preview.unreadable)
                (
                  message:
                      'Exchange access could not be read. Retry or reset it.',
                  tone: BullInfoTone.warning,
                  primary: (label: 'Retry', onPressed: () {}),
                  secondary: (
                    label: 'Reset exchange access',
                    onPressed: () async {
                      final confirmed = await _confirmTurnOff(context);
                      if (context.mounted && confirmed == true) {
                        update(_Preview.disabled);
                      }
                    },
                  ),
                ),
              if (websiteOnly)
                (
                  message: 'Cryptocurrency exchange services are not available in the Bull Bitcoin mobile application.',
                  tone: BullInfoTone.info,
                  primary: null,
                  secondary: null,
                ),
            ],
            signIn: preview == _Preview.signedOut && !websiteOnly
                ? (
                    label: 'Sign in or create an account',
                    onPressed: () => AtlasLink.open(
                      context,
                      'exchange-auth',
                      queryParameters: const {'from': 'settings'},
                    ),
                  )
                : null,
            logOut: preview == _Preview.signedIn
                ? (
                    label: 'Log out',
                    onPressed: () async {
                      final confirmed = await ExchangeDisableSheet.show(
                        context,
                        title: 'Log out of the Exchange?',
                        message: 'You will be logged out of the Exchange on this device. Existing orders, AutoBuy and recurring buys are not cancelled.',
                        cancel: 'Cancel',
                        turnOff: 'Log out',
                      );
                      if (context.mounted && confirmed == true) {
                        update(_Preview.signedOut);
                      }
                    },
                  )
                : null,
            profile: preview == _Preview.signedIn && !websiteOnly
                ? ExchangeSettingsProfile(
                    title: 'Maya Finch',
                    subtitle: 'User 70421836',
                    verification: (
                      label: 'Verified',
                      tone: BullStatusTone.success,
                    ),
                    onTap: () =>
                        AtlasLink.open(context, 'exchange-account-info'),
                  )
                : null,
            sections: preview == _Preview.signedIn && !websiteOnly
                ? _sections(context)
                : const [],
            accountActions: preview == _Preview.signedIn && websiteOnly
                ? ExchangeDeleteAccountEntry(
                    label: 'Delete Account',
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

Future<bool?> _confirmTurnOff(BuildContext context) =>
    ExchangeDisableSheet.show(
      context,
      title: 'Turn off Exchange?',
      message:
          'Resetting turns off Exchange and clears the sign-in on this device.',
      cancel: 'Cancel',
      turnOff: 'Turn off',
    );

List<ExchangeSettingsSection> _sections(BuildContext context) {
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
      title: 'Account',
      entries: [
        row(
          'Security',
          Icons.security,
          'exchange-security',
          subtitle: 'Password and 2FA on bullbitcoin.com',
        ),
        row('Statistics', Icons.bar_chart, 'exchange-statistics'),
        row('Referrals', Icons.share_outlined, 'exchange-referrals'),
      ],
    ),
    (
      key: null,
      title: 'Payments',
      entries: [
        row('Recipients', Icons.people_outline, 'exchange-pay'),
        row(
          'Default Bitcoin wallets',
          Icons.account_balance_wallet_outlined,
          'exchange-default-wallets',
        ),
        row('Transactions', Icons.receipt_long_outlined, 'activity-exchange'),
      ],
    ),
    (
      key: null,
      title: 'Account settings',
      entries: [
        row('Preferences', Icons.settings_outlined, 'exchange-app-settings'),
        row('Secure file upload', Icons.upload_file, 'exchange-secure-upload'),
      ],
    ),
  ];
}
