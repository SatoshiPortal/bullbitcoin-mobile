import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/inputs/picker_choice.dart';
import 'package:material_ui/material_ui.dart';

class SettingsListRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? status;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Widget? leading;
  final Color? iconColor;
  final bool enabled;
  final bool external;
  final BullListRowDensity? density;

  const SettingsListRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.status,
    this.onTap,
    this.trailing,
    this.leading,
    this.iconColor,
    this.enabled = true,
    this.external = false,
    this.density,
  }) : assert(status == null || (trailing == null && !external));

  @override
  Widget build(BuildContext context) {
    final statusLabel = status;
    final row = BullListRow(
      icon: leading == null ? icon : null,
      leading: leading,
      iconColor: iconColor,
      title: title,
      subtitle: subtitle,
      onTap: onTap,
      enabled: enabled,
      density:
          density ??
          (subtitle != null
              ? BullListRowDensity.tall
              : trailing == null
              ? BullListRowDensity.compact
              : BullListRowDensity.standard),
      padding: density == BullListRowDensity.compact
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(vertical: BullSpacing.xxs),
      trailing: external
          ? Icon(Icons.open_in_new, size: 20, color: context.bull.textMuted)
          : statusLabel == null
          ? trailing
          : ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width / 3,
              ),
              child: SettingsInlineLabel(statusLabel),
            ),
      showChevron: !external && onTap != null,
    );
    return external
        ? MergeSemantics(child: Semantics(link: true, child: row))
        : statusLabel != null && onTap != null
        ? MergeSemantics(
            child: Semantics(button: true, enabled: enabled, child: row),
          )
        : row;
  }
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

  const SettingsSwitchControl({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) =>
      BullSwitch(value: value, onChanged: onChanged);
}

/// A feature's independent navigation and opt-in controls in a single row.
class SettingsExperimentalFeatureRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String openLabel;
  final bool enabled;
  final VoidCallback? onOpen;
  final ValueChanged<bool>? onChanged;

  const SettingsExperimentalFeatureRow({
    super.key,
    required this.icon,
    required this.title,
    required this.openLabel,
    required this.enabled,
    required this.onOpen,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => BullListRow(
    icon: icon,
    title: title,
    onTap: enabled ? onOpen : null,
    tapLabel: openLabel,
    padding: const EdgeInsets.symmetric(vertical: BullSpacing.xxs),
    trailing: BullSwitch(
      semanticLabel: title,
      value: enabled,
      onChanged: onChanged,
    ),
  );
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

/// A passive text value in the trailing column of a settings row.
class SettingsInlineLabel extends StatelessWidget {
  final String label;

  const SettingsInlineLabel(this.label, {super.key});

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: context.bullType.caption.copyWith(color: context.bull.text),
    textAlign: TextAlign.end,
  );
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
      if (warning)
        DecoratedBox(
          decoration: BoxDecoration(
            color: context.bull.errorContainer,
            border: BorderDirectional(
              start: BorderSide(
                color: context.bull.error,
                width: BullSizes.noticeAccent,
              ),
            ),
          ),
          child: BullSectionHeader(
            title: title,
            padding: const EdgeInsets.symmetric(
              horizontal: BullSpacing.sm,
              vertical: BullSpacing.xs,
            ),
          ),
        )
      else
        BullSectionHeader(title: title),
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
  final VoidCallback? onSearch;
  final String? searchLabel;
  final Widget? footer;
  final double spacing;

  const SettingsListPage({
    super.key,
    required this.title,
    required this.rows,
    this.onBack,
    this.onSearch,
    this.searchLabel,
    this.footer,
    this.spacing = 0,
  });

  @override
  Widget build(BuildContext context) => BullScaffold(
    appBar: SettingsPageBar(
      title: title,
      onBack: onBack,
      onAction: onSearch,
      actionIcon: onSearch == null ? null : BullIcons.search,
      actionTooltip: searchLabel,
    ),
    bottomNavigationBar: footer,
    body: SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: BullSpacing.page,
            vertical: BullSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: spacing,
            children: rows,
          ),
        ),
      ),
    ),
  );
}

class SettingsPageBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final VoidCallback? onBack;
  final VoidCallback? onAction;
  final IconData? actionIcon;
  final String? actionTooltip;

  const SettingsPageBar({
    super.key,
    required this.title,
    this.onBack,
    this.onAction,
    this.actionIcon,
    this.actionTooltip,
  });

  @override
  Size get preferredSize =>
      const Size.fromHeight(BullSizes.touchTarget + BullSpacing.xs);

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: BullTopBar(
      title: title,
      onBack: onBack,
      onAction: onAction,
      actionIcon: actionIcon,
      actionTooltip: actionTooltip,
    ),
  );
}
