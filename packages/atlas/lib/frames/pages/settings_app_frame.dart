import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons, StatefulBuilder;

class SettingsAppFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SettingsAppFrame({required this.entry, super.key});

  @override
  State<SettingsAppFrame> createState() => _SettingsAppFrameState();
}

class _SettingsAppFrameState extends State<SettingsAppFrame> {
  String language = 'English (US)';
  String currency = 'CAD';
  bool fiat = false;
  bool darkMode = false;
  bool screenPrivacy = true;
  bool paymentAnimations = true;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) => SettingsListPage(
        title: 'App Settings',
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        rows: [
          BullSettingsEntryItem(
            icon: Icons.language,
            title: 'Language',
            trailing: BullLanguagePicker(
              value: language,
              tooltip: 'Language',
              languages: const [
                BullPickerItem(value: 'English (US)', label: 'English (US)'),
                BullPickerItem(value: 'English (UK)', label: 'English (UK)'),
              ],
              onChanged: (value) => setPageState(() => language = value),
            ),
          ),
          BullSettingsEntryItem(
            icon: Icons.attach_money,
            title: 'Currency',
            trailing: BullPickerChip(
              value: currency,
              tooltip: 'Default fiat currency',
              items: const [
                BullPickerItem(value: 'CAD', label: '🇨🇦 CAD'),
                BullPickerItem(value: 'USD', label: '🇺🇸 USD'),
                BullPickerItem(value: 'EUR', label: '🇪🇺 EUR'),
              ],
              onChanged: (value) => setPageState(() => currency = value),
            ),
          ),
          BullSettingsEntryItem(
            icon: BullIcons.payments,
            title: 'Enter amounts in',
            trailing: BullPickerChip(
              value: fiat,
              tooltip: 'Enter amounts in',
              items: [
                const BullPickerItem(value: false, label: 'Bitcoin'),
                BullPickerItem(value: true, label: currency),
              ],
              onChanged: (value) => setPageState(() => fiat = value),
            ),
          ),
          for (final (title, icon, id) in const [
            ('Quick Actions', Icons.tune, 'settings-quick-actions'),
            ('Security PIN', Icons.fiber_pin, 'start-pin-settings'),
            ('Tor Settings', Icons.vpn_lock, 'settings-tor'),
          ])
            BullSettingsEntryItem(
              icon: icon,
              title: title,
              onTap: () => AtlasLink.open(context, id),
            ),
          BullSettingsEntryItem(
            icon: Icons.palette,
            title: 'Dark Mode',
            trailing: Semantics(
              label: 'Dark Mode',
              child: BullSwitch(
                value: darkMode,
                onChanged: (value) => setPageState(() => darkMode = value),
              ),
            ),
          ),
          BullSettingsEntryItem(
            icon: Icons.screenshot_monitor,
            title: 'Screen Privacy',
            trailing: Semantics(
              label: 'Screen Privacy',
              child: BullSwitch(
                value: screenPrivacy,
                onChanged: (value) => setPageState(() => screenPrivacy = value),
              ),
            ),
          ),
          BullSettingsEntryItem(
            icon: Icons.animation,
            title: 'Payment animations',
            subtitle: 'When off, payments open their details directly.',
            trailing: Semantics(
              label: 'Payment animations',
              child: BullSwitch(
                value: paymentAnimations,
                onChanged: (value) =>
                    setPageState(() => paymentAnimations = value),
              ),
            ),
          ),
          BullSettingsEntryItem(
            icon: Icons.verified_user_outlined,
            title: 'Permissions',
            onTap: () => AtlasLink.open(context, 'settings-permissions'),
          ),
        ],
      ),
    ),
  );
}
