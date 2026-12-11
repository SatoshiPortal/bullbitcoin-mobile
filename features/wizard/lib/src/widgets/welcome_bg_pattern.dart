import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Red + `bgLong` pattern painted behind the whole `Scaffold` body on
/// the welcome page so the splash visual extends under the dots and
/// Next button strip. Mirrors `OnboardingSplash._BG`.
class WelcomeBgPattern extends StatelessWidget {
  const WelcomeBgPattern({required this.pattern, super.key});

  final ImageProvider pattern;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: ColoredBox(color: context.appColors.primaryFixed),
        ),
        // BJ launch background; anchored to the bottom so the palms stay
        // in view on any screen height.
        Positioned.fill(
          child: Image(
            image: pattern,
            fit: BoxFit.cover,
            alignment: Alignment.bottomCenter,
          ),
        ),
      ],
    );
  }
}
