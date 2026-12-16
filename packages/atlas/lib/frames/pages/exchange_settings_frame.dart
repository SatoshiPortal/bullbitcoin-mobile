import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart' show BullInfoTone;
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

enum _Preview { signedIn, signedOut, disabled, unreadable }

class ExchangeSettingsFrame extends StatefulWidget {
  final AtlasEntry entry;
  final bool unreadable;

  const ExchangeSettingsFrame({
    required this.entry,
    this.unreadable = false,
    super.key,
  });

  @override
  State<ExchangeSettingsFrame> createState() => _ExchangeSettingsFrameState();
}

class _ExchangeSettingsFrameState extends State<ExchangeSettingsFrame> {
  late final _preview = ValueNotifier(
    widget.unreadable ? _Preview.unreadable : _Preview.signedIn,
  );

  @override
  void dispose() {
    _preview.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => ValueListenableBuilder(
      valueListenable: _preview,
      builder: (context, preview, _) => ExchangeSettingsPage(
        title: 'Exchange',
        switchTitle: 'Exchange features',
        switchSubtitle: 'Turning this off signs you out',
        enabled: preview == _Preview.signedIn || preview == _Preview.signedOut,
        onChanged: preview == _Preview.unreadable
            ? null
            : (enabled) async {
                if (enabled) {
                  _preview.value = _Preview.signedOut;
                  return;
                }
                final confirmed = await _confirmTurnOff(context);
                if (context.mounted && confirmed == true) {
                  _preview.value = _Preview.disabled;
                }
              },
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        notices: [
          if (preview == _Preview.unreadable)
            (
              message: 'Exchange access could not be read. Retry or reset it.',
              tone: BullInfoTone.warning,
              primary: (label: 'Retry', onPressed: () {}),
              secondary: (
                label: 'Reset exchange access',
                onPressed: () async {
                  final confirmed = await _confirmTurnOff(context);
                  if (context.mounted && confirmed == true) {
                    _preview.value = _Preview.disabled;
                  }
                },
              ),
            ),
        ],
        signIn: preview == _Preview.signedOut
            ? (
                label: 'Sign in or create an account',
                onPressed: () => AtlasLink.open(context, 'exchange-auth'),
              )
            : null,
        sections: preview == _Preview.signedIn ? _sections(context) : const [],
      ),
    ),
  );
}

Future<bool?> _confirmTurnOff(BuildContext context) =>
    ExchangeDisableSheet.show(
      context,
      title: 'Turn off Exchange?',
      message: 'You will be signed out. Existing orders, AutoBuy and recurring buys are not cancelled.',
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
          'Account information',
          Icons.account_circle_outlined,
          'exchange-account-info',
        ),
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
        row(
          'Preferences',
          Icons.settings_outlined,
          'exchange-app-settings',
          subtitle: 'Language, currency, email',
        ),
        row('Secure file upload', Icons.upload_file, 'exchange-secure-upload'),
      ],
    ),
  ];
}
