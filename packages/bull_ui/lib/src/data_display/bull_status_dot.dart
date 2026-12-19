import 'package:material_ui/material_ui.dart';

import 'bull_status_block.dart';

/// The dot before a short status (prototype `.status .dot`), such as
/// "Waiting for your payment"; the status text carries the meaning.
class BullStatusDot extends StatelessWidget {
  const BullStatusDot({super.key, this.tone = BullStatusTone.neutral});

  final BullStatusTone tone;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: 8,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tone.textColor(context),
          shape: BoxShape.circle,
        ),
      ),
    ),
  );
}
