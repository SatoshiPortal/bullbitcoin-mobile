import 'package:material_ui/material_ui.dart';

import '../theme/bull_shapes.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_typography.dart';

/// One choice in a row of filters (prototype `.chip`): an uppercase label in
/// a square outlined chip, filled in ink once selected. The drawn chip sits
/// in a 48 dp target.
final class BullChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onSelected;

  const BullChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onSelected,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: onSelected,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: kMinInteractiveDimension,
            minHeight: kMinInteractiveDimension,
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? colors.text : null,
                borderRadius: BorderRadius.circular(context.bullShapes.button),
                border: selected
                    ? null
                    : Border.all(color: colors.outlineVariant),
              ),
              child: Text(
                label.toUpperCase(),
                maxLines: 1,
                style: context.bullType.sectionLabel.copyWith(
                  color: selected ? colors.background : colors.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
