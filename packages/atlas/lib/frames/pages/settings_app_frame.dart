import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_theme_control.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, Icons, StatefulBuilder, Theme;

class SettingsAppFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SettingsAppFrame({required this.entry, super.key});

  @override
  State<SettingsAppFrame> createState() => _SettingsAppFrameState();
}

class _SettingsAppFrameState extends State<SettingsAppFrame> {
  String language = 'English';
  String currency = 'CAD';
  bool fiat = false;
  String unit = 'sats';
  bool screenPrivacy = true;
  bool paymentAnimations = true;

  String _currencyLabel(String code) => switch (code) {
    'CAD' => '🇨🇦 CAD',
    'USD' => '🇺🇸 USD',
    'EUR' => '🇪🇺 EUR',
    _ => code,
  };

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) => SettingsListPage(
        title: 'App',
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        rows: [
          SettingsListSection(
            title: 'General',
            rows: [
              SettingsListRow(
                icon: Icons.language,
                title: 'Language',
                status: language,
                density: BullListRowDensity.compact,
                onTap: () async {
                  final picked = await showSettingsPickerSheet<String>(
                    context: context,
                    title: 'Language',
                    selected: language,
                    options: [
                      for (final label in const [
                        'English',
                        'العربية',
                        'Български',
                        'বাংলা',
                        'Čeština',
                        'Deutsch',
                        'Ελληνικά',
                        'Español',
                        'فارسی',
                        'Suomi',
                        'Français',
                        'हिन्दी',
                        'Hinglish',
                        'Italiano',
                        '한국어',
                        'Português',
                        'Português (Brasil)',
                        'Русский',
                        'ภาษาไทย',
                        'Türkçe',
                        'Українська',
                        '简体中文',
                        'অসমীয়া',
                      ])
                        (value: label, label: label),
                    ],
                  );
                  if (picked == null || !context.mounted) return;
                  // Atlas fixtures supply their own English copy independently
                  // of MaterialApp's locale.
                  setPageState(() => language = picked);
                },
              ),
              SettingsListRow(
                icon: Icons.attach_money,
                title: 'Currency',
                status: _currencyLabel(currency),
                density: BullListRowDensity.compact,
                onTap: () async {
                  final picked = await showSettingsPickerSheet<String>(
                    context: context,
                    title: 'Default fiat currency',
                    selected: currency,
                    options: const [
                      (value: 'CAD', label: '🇨🇦 CAD'),
                      (value: 'USD', label: '🇺🇸 USD'),
                      (value: 'EUR', label: '🇪🇺 EUR'),
                    ],
                  );
                  if (picked == null ||
                      picked == currency ||
                      !context.mounted) {
                    return;
                  }
                  setPageState(() => currency = picked);
                },
              ),
              SettingsSegmentedRow<String>(
                icon: Icons.currency_bitcoin,
                title: 'Bitcoin unit',
                value: unit,
                options: const [
                  (value: 'BTC', label: 'BTC'),
                  (value: 'sats', label: 'sats'),
                ],
                onChanged: (value) => setPageState(() => unit = value),
              ),
              SettingsSegmentedRow<bool>(
                icon: Icons.calculate_outlined,
                title: 'Default amount input',
                value: fiat,
                options: [
                  (value: false, label: 'BTC'),
                  (value: true, label: currency),
                ],
                onChanged: (value) => setPageState(() => fiat = value),
              ),
              SettingsListRow(
                icon: Icons.tune,
                title: 'Shortcuts',
                onTap: () => AtlasLink.open(context, 'settings-shortcuts'),
              ),
            ],
          ),
          SettingsListSection(
            title: 'Security',
            rows: [
              SettingsListRow(
                icon: Icons.pin_outlined,
                title: 'Security PIN',
                onTap: () => AtlasLink.open(context, 'start-pin-settings'),
              ),
              SettingsListRow(
                icon: Icons.screenshot_monitor,
                title: 'Screen Privacy',
                trailing: SettingsNamedControl(
                  label: 'Screen Privacy',
                  child: SettingsSwitchControl(
                    value: screenPrivacy,
                    onChanged: (value) =>
                        setPageState(() => screenPrivacy = value),
                  ),
                ),
              ),
              for (final (title, icon, id) in const [
                ('Tor', Icons.vpn_lock, 'settings-tor'),
                (
                  'Permissions',
                  Icons.verified_user_outlined,
                  'settings-permissions',
                ),
              ])
                SettingsListRow(
                  icon: icon,
                  title: title,
                  onTap: () => AtlasLink.open(context, id),
                ),
            ],
          ),
          SettingsListSection(
            title: 'Appearance',
            rows: [
              SettingsListRow(
                icon: Icons.palette_outlined,
                title: 'Dark Mode',
                trailing: SettingsNamedControl(
                  label: 'Dark Mode',
                  child: SettingsSwitchControl(
                    value: Theme.of(context).brightness == Brightness.dark,
                    onChanged: AtlasThemeControl.maybeOf(context),
                  ),
                ),
              ),
              SettingsListRow(
                icon: Icons.animation,
                title: 'Payment animations',
                trailing: SettingsNamedControl(
                  label: 'Payment animations',
                  child: SettingsSwitchControl(
                    value: paymentAnimations,
                    onChanged: (value) =>
                        setPageState(() => paymentAnimations = value),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
