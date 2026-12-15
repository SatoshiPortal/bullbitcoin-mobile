import 'package:material_ui/material_ui.dart';

import '../layout/gap.dart';
import '../theme/bull_tokens.dart';
import 'bull_button.dart';

/// A localized action and its handler, or a disabled action if null.
final class BullStackAction {
  final String label;
  final VoidCallback? onPressed;

  const BullStackAction({required this.label, required this.onPressed});
}

/// Footer with exactly one filled action first, followed by outlined actions.
///
/// Place in the page or sheet's pinned footer slot; the host owns insets.
final class BullActionStack extends StatelessWidget {
  final BullStackAction primary;
  final List<BullStackAction> secondary;

  const BullActionStack({
    super.key,
    required this.primary,
    this.secondary = const [],
  });

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullButton.primary(
        label: primary.label,
        onPressed: primary.onPressed,
        uppercase: true,
        wrapLabel: true,
      ),
      for (final action in secondary) ...[
        const Gap(BullSpacing.xs),
        BullButton.secondary(
          label: action.label,
          onPressed: action.onPressed,
          uppercase: true,
          wrapLabel: true,
        ),
      ],
    ],
  );
}
