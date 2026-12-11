import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// A 390x844 phone body, notch-free, with a subtle shadow.
///
/// The child is laid out at the real device size and scaled down when the pane
/// is smaller, so the frame always shows what the screen looks like on a
/// supported phone. The overridden [MediaQuery] keeps `size`, padding and text
/// scaling at that size whatever the browser window is.
class AtlasPhoneFrame extends StatelessWidget {
  const AtlasPhoneFrame({required this.child, super.key});

  static const Size size = Size(390, 844);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox.fromSize(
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
      ),
    );
  }
}
