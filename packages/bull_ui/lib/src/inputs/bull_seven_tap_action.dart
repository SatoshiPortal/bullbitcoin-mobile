import 'dart:async';

import 'package:flutter/widgets.dart';

/// A named action that activates after seven taps, with at most two seconds
/// between taps. The caller owns the action and any confirmation feedback.
class BullSevenTapAction extends StatefulWidget {
  final String label;
  final VoidCallback onActivated;
  final ValueChanged<int>? onRemainingTaps;
  final String? semanticsIdentifier;
  final Widget child;

  const BullSevenTapAction({
    super.key,
    required this.label,
    required this.onActivated,
    required this.child,
    this.onRemainingTaps,
    this.semanticsIdentifier,
  });

  @override
  State<BullSevenTapAction> createState() => _BullSevenTapActionState();
}

class _BullSevenTapActionState extends State<BullSevenTapAction> {
  int _tapCount = 0;
  Timer? _resetTimer;

  void _onTap() {
    _resetTimer?.cancel();
    final count = ++_tapCount;
    if (count == 7) {
      _tapCount = 0;
      widget.onActivated();
    } else {
      if (count >= 4) {
        widget.onRemainingTaps?.call(7 - count);
      }
      _resetTimer = Timer(const Duration(seconds: 2), () => _tapCount = 0);
    }
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: widget.semanticsIdentifier,
    label: widget.label,
    button: true,
    child: GestureDetector(
      onTap: _onTap,
      behavior: HitTestBehavior.opaque,
      child: widget.child,
    ),
  );
}
