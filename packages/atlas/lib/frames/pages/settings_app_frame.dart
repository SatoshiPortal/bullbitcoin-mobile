import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

class SettingsAppFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsAppFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const _AppSettingsFixture(),
  );
}

class _AppSettingsFixture extends StatefulWidget {
  const _AppSettingsFixture();

  @override
  State<_AppSettingsFixture> createState() => _AppSettingsFixtureState();
}

class _AppSettingsFixtureState extends State<_AppSettingsFixture> {
  String language = 'English (US)';
  String currency = 'CAD';
  bool fiat = false;

  @override
  Widget build(BuildContext context) => SettingsListPage(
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
          onChanged: (value) => setState(() => language = value),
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
          onChanged: (value) => setState(() => currency = value),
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
          onChanged: (value) => setState(() => fiat = value),
        ),
      ),
      for (final (title, icon, id) in [
        ('Quick Actions', Icons.tune, 'settings-quick-actions'),
        ('Security PIN', Icons.fiber_pin, 'start-pin-settings'),
        ('Tor Settings', Icons.vpn_lock, 'settings-tor'),
      ])
        BullSettingsEntryItem(
          icon: icon,
          title: title,
          onTap: () => AtlasLink.open(context, id),
        ),
      for (final (title, icon, initial) in [
        ('Dark Mode', Icons.palette, false),
        ('Screen Privacy', Icons.screenshot_monitor, true),
        ('Payment animations', Icons.animation, true),
      ])
        _ExampleSwitch(
          title: title,
          icon: icon,
          initial: initial,
          subtitle: title == 'Payment animations'
              ? 'When off, payments open their details directly.'
              : null,
        ),
      BullSettingsEntryItem(
        icon: Icons.verified_user_outlined,
        title: 'Permissions',
        onTap: () => AtlasLink.open(context, 'settings-permissions'),
      ),
    ],
  );
}

class _ExampleSwitch extends StatefulWidget {
  final String title;
  final IconData icon;
  final bool initial;
  final String? subtitle;

  const _ExampleSwitch({
    required this.title,
    required this.icon,
    required this.initial,
    this.subtitle,
  });

  @override
  State<_ExampleSwitch> createState() => _ExampleSwitchState();
}

class _ExampleSwitchState extends State<_ExampleSwitch> {
  late bool value = widget.initial;

  @override
  Widget build(BuildContext context) => BullSettingsEntryItem(
    icon: widget.icon,
    title: widget.title,
    subtitle: widget.subtitle,
    trailing: Semantics(
      label: widget.title,
      child: BullSwitch(
        value: value,
        onChanged: (value) => setState(() => this.value = value),
      ),
    ),
  );
}
