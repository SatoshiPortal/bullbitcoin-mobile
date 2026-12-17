import 'dart:math' as math;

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

/// Presents a single-choice bottom sheet aligned with the onboarding wizard.
Future<T?> showSettingsPickerSheet<T>({
  required BuildContext context,
  required String title,
  required List<PickerChoice<T>> options,
  required T? selected,
}) => BullBottomSheet.show<T>(
  context: context,
  child: BullPickerSheet<PickerChoice<T>>(
    title: title,
    options: options,
    isSelected: (option) => option.value == selected,
    label: (option) => option.label,
    onSelected: (sheetContext, option) =>
        Navigator.pop(sheetContext, option.value),
  ),
);

/// Settings row hosting a compact proportional [BullSegmented] inline, falling
/// back to a stacked full-width control when narrow or scaled up.
class SettingsSegmentedRow<T> extends StatelessWidget {
  static const double _minInlineWidth = 120.0;
  static const double _inlineTrackExtraWidth = 6.0;
  static const double _segmentHorizontalPadding = 16.0;
  static const double _leadingWidth = 22.0 + BullSpacing.sm + BullSpacing.xs;
  static const double _minInlineTitleWidth = 132.0;

  final IconData icon;
  final String title;
  final T value;
  final List<PickerChoice<T>> options;
  final ValueChanged<T> onChanged;
  final bool enabled;

  const SettingsSegmentedRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
    this.enabled = true,
  });

  double _computeControlWidth(BuildContext context) {
    final baseStyle = context.bullType.label;
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    var maxLabelWidth = 0.0;
    for (final option in options) {
      for (final weight in [FontWeight.w500, FontWeight.w700]) {
        final painter = TextPainter(
          text: TextSpan(
            text: option.label,
            style: baseStyle.copyWith(fontWeight: weight),
          ),
          textDirection: textDirection,
          textScaler: textScaler,
          maxLines: 1,
        )..layout();
        maxLabelWidth = math.max(maxLabelWidth, painter.width);
        painter.dispose();
      }
    }
    final minSegmentWidth = math.max(
      BullSizes.touchTarget,
      maxLabelWidth + _segmentHorizontalPadding,
    );
    return math.max(
      _minInlineWidth,
      minSegmentWidth * options.length + _inlineTrackExtraWidth,
    );
  }

  @override
  Widget build(BuildContext context) {
    final keys = <String>{for (var i = 0; i < options.length; i++) '$i'};
    final selectedIndex = options.indexWhere((option) => option.value == value);
    final initialKey = selectedIndex >= 0 ? '$selectedIndex' : '0';
    final control = BullSegmented(
      compact: true,
      items: keys,
      initialValue: initialKey,
      disabledItems: enabled ? const {} : keys,
      labelBuilder: (key) => options[int.parse(key)].label,
      onSelected: (key) => onChanged(options[int.parse(key)].value),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final controlWidth = _computeControlWidth(context);
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final minTitleWidth =
            _minInlineTitleWidth * math.max(1.0, textScale * 0.85);
        final fitsInline =
            constraints.hasBoundedWidth &&
            constraints.maxWidth -
                    _leadingWidth -
                    BullSpacing.sm -
                    controlWidth >=
                minTitleWidth;

        if (fitsInline) {
          return SettingsListRow(
            icon: icon,
            title: title,
            density: BullListRowDensity.compact,
            enabled: enabled,
            trailing: SizedBox(width: controlWidth, child: control),
          );
        }

        final colors = context.bull;
        final row = Padding(
          padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, size: 22, color: colors.text),
                  const Gap(BullSpacing.sm + BullSpacing.xs),
                  Expanded(
                    child: Text(
                      title,
                      style: context.bullType.body.copyWith(
                        color: colors.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const Gap(BullSpacing.xxs),
              control,
            ],
          ),
        );
        return enabled ? row : Opacity(opacity: 0.5, child: row);
      },
    );
  }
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
