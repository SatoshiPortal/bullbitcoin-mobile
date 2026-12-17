import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/inputs/picker_choice.dart';
import 'package:material_ui/material_ui.dart';

class SettingsListRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Widget? leading;
  final bool isSuperUser;
  final Color? iconColor;
  final Color? textColor;

  const SettingsListRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.leading,
    this.isSuperUser = false,
    this.iconColor,
    this.textColor,
  });

  @override
  Widget build(BuildContext context) => BullSettingsEntryItem(
    icon: icon,
    title: title,
    subtitle: subtitle,
    onTap: onTap,
    trailing: trailing,
    leading: leading,
    isSuperUser: isSuperUser,
    iconColor: iconColor,
    textColor: textColor,
  );
}

class SettingsLanguageControl<T> extends StatelessWidget {
  final T value;
  final List<PickerChoice<T>> languages;
  final ValueChanged<T> onChanged;

  const SettingsLanguageControl({
    super.key,
    required this.value,
    required this.languages,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => BullLanguagePicker<T>(
    value: value,
    languages: pickerItemsOf(languages),
    onChanged: onChanged,
  );
}

class SettingsPickerControl<T> extends StatelessWidget {
  final T value;
  final String tooltip;
  final List<PickerChoice<T>> items;
  final ValueChanged<T> onChanged;

  const SettingsPickerControl({
    super.key,
    required this.value,
    required this.tooltip,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => BullPickerChip<T>(
    value: value,
    tooltip: tooltip,
    items: pickerItemsOf(items),
    onChanged: onChanged,
  );
}

class SettingsSwitchControl extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool useMaterialSwitch;

  const SettingsSwitchControl({
    super.key,
    required this.value,
    required this.onChanged,
    this.useMaterialSwitch = false,
  });

  @override
  Widget build(BuildContext context) => useMaterialSwitch
      ? Switch(value: value, onChanged: onChanged)
      : BullSwitch(value: value, onChanged: onChanged);
}

class SettingsNamedControl extends StatelessWidget {
  final String label;
  final Widget child;

  const SettingsNamedControl({
    super.key,
    required this.label,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Semantics(label: label, child: child);
}

class SettingsListSection extends StatelessWidget {
  final String title;
  final List<Widget> rows;
  final bool warning;

  const SettingsListSection({
    super.key,
    required this.title,
    required this.rows,
    this.warning = false,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      BullSectionHeader(
        title: title,
        color: warning ? context.bull.warning : null,
      ),
      BullListGroup(children: rows),
    ],
  );
}

class SettingsListGroup extends StatelessWidget {
  final List<Widget> rows;

  const SettingsListGroup({super.key, required this.rows});

  @override
  Widget build(BuildContext context) => BullListGroup(children: rows);
}

/// The common scrolling layout for the app and wallet settings lists.
class SettingsListPage extends StatelessWidget {
  final String title;
  final List<Widget> rows;
  final VoidCallback? onBack;

  const SettingsListPage({
    super.key,
    required this.title,
    required this.rows,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) => BullScaffold(
    appBar: AppBar(
      automaticallyImplyLeading: false,
      forceMaterialTransparency: true,
      flexibleSpace: BullTopBar(title: title, onBack: onBack),
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(BullSpacing.page),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: BullSpacing.md,
            children: rows,
          ),
        ),
      ),
    ),
  );
}
