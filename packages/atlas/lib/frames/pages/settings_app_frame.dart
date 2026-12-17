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
  String currency = 'CAD';
  bool fiat = false;
  String unit = 'sats';
  bool screenPrivacy = true;
  bool paymentAnimations = true;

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
                density: BullListRowDensity.compact,
                trailing: SettingsLanguageControl<String>(
                  value: 'English',
                  languages: [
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
                  // Atlas fixtures supply their own English copy independently of
                  // MaterialApp's locale. Picking a language must not imply otherwise.
                  onChanged: (_) {},
                ),
              ),
              SettingsListRow(
                icon: Icons.attach_money,
                title: 'Currency',
                density: BullListRowDensity.compact,
                trailing: SettingsPickerControl<String>(
                  value: currency,
                  tooltip: 'Default fiat currency',
                  items: const [
                    (value: 'CAD', label: '🇨🇦 CAD'),
                    (value: 'USD', label: '🇺🇸 USD'),
                    (value: 'EUR', label: '🇪🇺 EUR'),
                  ],
                  onChanged: (value) => setPageState(() => currency = value),
                ),
              ),
              SettingsListRow(
                icon: Icons.currency_bitcoin,
                title: 'Bitcoin unit',
                density: BullListRowDensity.compact,
                trailing: SettingsPickerControl<String>(
                  tooltip: 'Bitcoin unit',
                  value: unit,
                  items: const [
                    (value: 'BTC', label: 'BTC'),
                    (value: 'sats', label: 'sats'),
                  ],
                  onChanged: (value) => setPageState(() => unit = value),
                ),
              ),
              SettingsListRow(
                icon: Icons.calculate_outlined,
                title: 'Default amount input',
                density: BullListRowDensity.compact,
                trailing: SettingsPickerControl<bool>(
                  value: fiat,
                  tooltip: 'Default amount input',
                  items: [
                    (value: false, label: 'Bitcoin'),
                    (value: true, label: currency),
                  ],
                  onChanged: (value) => setPageState(() => fiat = value),
                ),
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
                subtitle: 'When off, payments open their details directly.',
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
