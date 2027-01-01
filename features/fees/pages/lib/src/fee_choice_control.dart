import 'package:bull_ui/bull_ui.dart';

/// A small, controlled choice of fee presets, optionally including a custom fee.
class FeeChoiceControl<T extends Enum> extends StatelessWidget {
  const FeeChoiceControl({
    super.key,
    required this.choices,
    required this.selected,
    required this.onSelected,
  });

  final Map<T, String> choices;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final byName = {for (final choice in choices.keys) choice.name: choice};
    return BullSegmented(
      outlined: true,
      controlled: true,
      items: byName.keys.toSet(),
      initialValue: selected.name,
      labelBuilder: (name) =>
          choices.entries.firstWhere((entry) => entry.key.name == name).value,
      onSelected: (name) {
        if (byName[name] case final choice?) onSelected(choice);
      },
      height: BullSpacing.xxl,
      fitLabels: true,
    );
  }
}
