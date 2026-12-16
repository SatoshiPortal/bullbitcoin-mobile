import 'dart:math' as math;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// A 390x844 phone body, notch-free, with a subtle shadow.
///
/// The child is laid out at the real device size and scaled down when the pane
/// is smaller, so the frame always shows what the screen looks like on a
/// supported phone. The overridden [MediaQuery] keeps `size`, padding and text
/// scaling at that size whatever the browser window is.
class AtlasPhoneFrame extends StatelessWidget {
  const AtlasPhoneFrame({
    required this.child,
    this.fitWidth = false,
    super.key,
  });

  static const Size size = Size(390, 844);

  final Widget child;

  /// When true, scales the frame to the available width (capped at 1.0) so its
  /// height grows to `844 * scale` inside a scrollable narrow pane.
  final bool fitWidth;

  @override
  Widget build(BuildContext context) {
    final body = SizedBox.fromSize(
      size: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(context.bullShapes.card),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 28,
              spreadRadius: 2,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(context.bullShapes.card),
          child: MediaQuery(
            data: const MediaQueryData(
              size: size,
              devicePixelRatio: 1,
              textScaler: TextScaler.noScaling,
            ),
            child: child,
          ),
        ),
      ),
    );

    if (!fitWidth) {
      return FittedBox(fit: BoxFit.contain, child: body);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = constraints.hasBoundedWidth
            ? math.min(1.0, constraints.maxWidth / size.width)
            : 1.0;
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: size.width * scale,
            height: size.height * scale,
            child: FittedBox(fit: BoxFit.contain, child: body),
          ),
        );
      },
    );
  }
}
