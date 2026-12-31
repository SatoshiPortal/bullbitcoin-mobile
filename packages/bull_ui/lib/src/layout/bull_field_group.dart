import 'package:material_ui/material_ui.dart';

import '../theme/bull_shapes.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import 'bull_attached_card.dart';

/// A shared card surface for fields and action rows.
///
/// Boxed kit fields and bordered tiles omit their own resting outline within
/// the group. Interactive rows retain their own focus, errors and semantics.
final class BullFieldGroup extends StatelessWidget {
  final List<Widget> rows;

  const BullFieldGroup({super.key, required this.rows});

  /// Whether the surrounding group supplies this field's resting chrome.
  static bool suppliesOutline(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_FieldGroupSurface>() != null;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final colors = context.bull;
    return BullAttachedCard(
      backgroundColor: colors.cardBackground,
      borderColor: colors.border,
      radius: context.bullShapes.input,
      child: _FieldGroupSurface(
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var index = 0; index < rows.length; index++) ...[
                if (index > 0)
                  Divider(
                    height: BullSizes.borderHairline,
                    thickness: BullSizes.borderHairline,
                    color: colors.outlineVariant,
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: BullSizes.input),
                  child: rows[index],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

final class _FieldGroupSurface extends InheritedWidget {
  const _FieldGroupSurface({required super.child});

  @override
  bool updateShouldNotify(_FieldGroupSurface oldWidget) => false;
}
