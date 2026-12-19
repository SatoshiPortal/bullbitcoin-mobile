import 'package:bull_ui/bull_ui.dart'
    show BullPatternBackground, BullPatternScrim, BullPatternTone, BullThemeX;
import 'package:material_ui/material_ui.dart';

/// The patterned dark backdrop behind a home balance (prototype `.hero.pat`),
/// shared by the wallet and exchange homes.
class HomeHeroBackdrop extends StatelessWidget {
  const HomeHeroBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final ink = context.bull.onSurfaceFixed;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, .6, 1],
          colors: [
            ink.withValues(alpha: .92),
            ink.withValues(alpha: .55),
            ink.withValues(alpha: .15),
          ],
        ),
      ),
      child: const BullPatternBackground(
        tone: BullPatternTone.bitcoin,
        scrim: BullPatternScrim.none,
      ),
    );
  }
}
