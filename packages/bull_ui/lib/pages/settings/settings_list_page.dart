import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

sealed class SettingsRowData {
  final IconData icon;
  final String title;
  final String? subtitle;

  const SettingsRowData({
    required this.icon,
    required this.title,
    this.subtitle,
  });
}

final class SettingsNavigationRow extends SettingsRowData {
  final VoidCallback onTap;

  const SettingsNavigationRow({
    required super.icon,
    required super.title,
    super.subtitle,
    required this.onTap,
  });
}

final class SettingsSwitchRow extends SettingsRowData {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const SettingsSwitchRow({
    required super.icon,
    required super.title,
    super.subtitle,
    required this.value,
    required this.onChanged,
  });
}

final class SettingsLanguageRow<T> extends SettingsRowData {
  final T value;
  final String tooltip;
  final List<BullPickerItem<T>> languages;
  final ValueChanged<T> onChanged;

  const SettingsLanguageRow({
    required super.icon,
    required super.title,
    required this.value,
    required this.tooltip,
    required this.languages,
    required this.onChanged,
  });

  Widget _buildTile() => BullSettingsEntryItem(
    icon: icon,
    title: title,
    trailing: BullLanguagePicker<T>(
      value: value,
      tooltip: tooltip,
      languages: languages,
      onChanged: onChanged,
    ),
  );
}

final class SettingsPickerRow<T> extends SettingsRowData {
  final T value;
  final String tooltip;
  final List<BullPickerItem<T>> items;
  final ValueChanged<T> onChanged;

  const SettingsPickerRow({
    required super.icon,
    required super.title,
    required this.value,
    required this.tooltip,
    required this.items,
    required this.onChanged,
  });

  Widget _buildTile() => BullSettingsEntryItem(
    icon: icon,
    title: title,
    trailing: BullPickerChip<T>(
      value: value,
      tooltip: tooltip,
      items: items,
      onChanged: onChanged,
    ),
  );
}

/// The common scrolling layout for the app and wallet settings lists.
class SettingsListPage extends StatelessWidget {
  final String title;
  final List<SettingsRowData> items;
  final List<Widget> rows;
  final VoidCallback? onBack;

  const SettingsListPage({
    super.key,
    required this.title,
    this.items = const [],
    this.rows = const [],
    this.onBack,
  });

  Widget _buildItem(SettingsRowData item) => switch (item) {
    SettingsNavigationRow(
      :final icon,
      :final title,
      :final subtitle,
      :final onTap,
    ) =>
      BullSettingsEntryItem(
        icon: icon,
        title: title,
        subtitle: subtitle,
        onTap: onTap,
      ),
    SettingsSwitchRow(
      :final icon,
      :final title,
      :final subtitle,
      :final value,
      :final onChanged,
    ) =>
      BullSettingsEntryItem(
        icon: icon,
        title: title,
        subtitle: subtitle,
        trailing: Semantics(
          label: title,
          child: BullSwitch(value: value, onChanged: onChanged),
        ),
      ),
    final SettingsLanguageRow<dynamic> row => row._buildTile(),
    final SettingsPickerRow<dynamic> row => row._buildTile(),
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      title: Text(title),
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [for (final item in items) _buildItem(item), ...rows],
          ),
        ),
      ),
    ),
  );
}
