import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:material_ui/material_ui.dart';

/// The mark of a finished step: the [icon] of what is done, in a green disc,
/// such as the bolt of an accelerated payout or the repeat of a recurring buy.
class BullSuccessIcon extends StatelessWidget {
  const BullSuccessIcon(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        color: context.bull.success,
        shape: BoxShape.circle,
      ),
      child: BullIcon(icon, size: 36, color: context.bull.onSuccess),
    ),
  );
}
