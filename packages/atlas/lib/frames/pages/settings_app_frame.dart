import 'package:settings_pages/settings_pages.dart' show SettingsLocalizations;
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_theme_control.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/settings_state_fixture.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:material_ui/material_ui.dart' show Brightness, Icons, Theme;

class SettingsAppFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsAppFrame({required this.entry, super.key});

  String _currencyLabel(String code) => switch (code) {
    'CAD' => '🇨🇦 CAD',
    'USD' => '🇺🇸 USD',
    'EUR' => '🇪🇺 EUR',
    _ => code,
  };

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final copy = SettingsLocalizations.of(context);
      final state = SettingsStateFixture.read(context, entry.id);
      final language = state['language'] ?? 'English';
      final currency = state['currency'] ?? 'CAD';
      final unit = state['unit'] ?? 'sats';
      void select(String key, String value) =>
          SettingsStateFixture.select(context, entry.id, state, {key: value});
      return SettingsListPage(
        title: copy.settingsAppTitle,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        rows: [
          SettingsListSection(
            title: copy.settingsGeneralSection,
            rows: [
              SettingsListRow(
                icon: Icons.language,
                title: copy.settingsLanguageTitle,
                status: language,
                density: BullListRowDensity.compact,
                onTap: () async {
                  final picked = await showSettingsPickerSheet<String>(
                    context: context,
                    title: copy.settingsLanguageTitle,
                    selected: language,
                    options: [
                      for (final label in SettingsStateFixture.languages)
                        (value: label, label: label),
                    ],
                  );
                  if (picked == null || !context.mounted) return;
                  select('language', picked);
                },
              ),
              SettingsListRow(
                icon: Icons.attach_money,
                title: copy.settingsCurrencyTitle,
                status: _currencyLabel(currency),
                density: BullListRowDensity.compact,
                onTap: () async {
                  final picked = await showSettingsPickerSheet<String>(
                    context: context,
                    title: copy.currencySettingsDefaultFiatCurrencyLabel,
                    selected: currency,
                    options: [
                      for (final code in const ['CAD', 'USD', 'EUR'])
                        (value: code, label: _currencyLabel(code)),
                    ],
                  );
                  if (picked == null ||
                      picked == currency ||
                      !context.mounted) {
                    return;
                  }
                  select('currency', picked);
                },
              ),
              SettingsSegmentedRow<String>(
                icon: Icons.currency_bitcoin,
                title: copy.settingsBitcoinUnitTitle,
                value: unit,
                options: [
                  (value: 'BTC', label: BitcoinUnit.btc.code),
                  (value: 'sats', label: copy.settingsPayjoinSatsUnit),
                ],
                onChanged: (value) => select('unit', value),
              ),
              SettingsSegmentedRow<bool>(
                icon: Icons.calculate_outlined,
                title: copy.amountInputTitle,
                value: state['amount'] == 'fiat',
                options: [
                  (value: false, label: BitcoinUnit.btc.code),
                  (value: true, label: currency),
                ],
                onChanged: (value) => select('amount', value ? 'fiat' : 'BTC'),
              ),
              SettingsListRow(
                icon: Icons.tune,
                title: copy.quickActionsSettingsTitle,
                onTap: () => AtlasLink.open(context, 'settings-shortcuts'),
              ),
            ],
          ),
          SettingsListSection(
            title: copy.settingsSecuritySection,
            rows: [
              SettingsListRow(
                icon: Icons.pin_outlined,
                title: copy.settingsSecurityPinTitle,
                onTap: () => AtlasLink.open(context, 'start-pin-settings'),
              ),
              SettingsListRow(
                icon: Icons.screenshot_monitor,
                title: copy.settingsScreenPrivacyTitle,
                trailing: SettingsNamedControl(
                  label: copy.settingsScreenPrivacyTitle,
                  child: SettingsSwitchControl(
                    value: state['privacy'] == 'on',
                    onChanged: (value) =>
                        select('privacy', SettingsStateFixture.flag(value)),
                  ),
                ),
              ),
              for (final (title, icon, id) in [
                (copy.torSettingsTitle, Icons.vpn_lock, 'settings-tor'),
                (
                  copy.permissionsTitle,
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
            title: copy.settingsAppearanceSection,
            rows: [
              SettingsListRow(
                icon: Icons.palette_outlined,
                title: copy.settingsDarkModeTitle,
                trailing: SettingsNamedControl(
                  label: copy.settingsDarkModeTitle,
                  child: SettingsSwitchControl(
                    value: Theme.of(context).brightness == Brightness.dark,
                    onChanged: AtlasThemeControl.maybeOf(context),
                  ),
                ),
              ),
              SettingsListRow(
                icon: Icons.animation,
                title: copy.settingsPaymentAnimationsTitle,
                trailing: SettingsNamedControl(
                  label: copy.settingsPaymentAnimationsTitle,
                  child: SettingsSwitchControl(
                    value: state['animations'] == 'on',
                    onChanged: (value) =>
                        select('animations', SettingsStateFixture.flag(value)),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}
