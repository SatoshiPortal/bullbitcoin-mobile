import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../theme/bull_icon.dart';
import 'bull_field_action.dart';

/// A copy field action whose icon turns into a check for a moment after
/// [onCopy] runs, as the prototype's copyable values do.
final class BullCopyAction extends StatefulWidget {
  final String label;
  final VoidCallback onCopy;

  const BullCopyAction({super.key, required this.label, required this.onCopy});

  static const confirmation = Duration(seconds: 2);

  @override
  State<BullCopyAction> createState() => _BullCopyActionState();
}

final class _BullCopyActionState extends State<BullCopyAction> {
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  void _copy() {
    widget.onCopy();
    _reset?.cancel();
    setState(() {
      _reset = Timer(BullCopyAction.confirmation, () {
        if (mounted) setState(() => _reset = null);
      });
    });
  }

  @override
  Widget build(BuildContext context) => BullFieldAction(
    icon: _reset == null ? BullIcons.contentCopy : BullIcons.check,
    label: widget.label,
    onPressed: _copy,
  );
}
