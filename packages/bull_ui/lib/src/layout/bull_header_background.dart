import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../theme/bull_header_style.dart';

/// The patterned backdrop of a balance header: [image] from its bottom edge, treated as the theme's [BullHeaderStyle] says (in Bull, its middle, darkened, under a fade from the top).
///
/// A dark theme shows [darkImage] instead, when one is given.
class BullHeaderBackground extends StatelessWidget {
  const BullHeaderBackground(this.image, {super.key, this.darkImage});

  final ImageProvider image;
  final ImageProvider? darkImage;

  @override
  Widget build(BuildContext context) {
    final shade = context.appColors.homeHeaderBackground;
    final style = context.bullHeaderStyle;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      fit: StackFit.expand,
      children: [
        FittedBox(
          fit: BoxFit.cover,
          alignment: Alignment.bottomCenter,
          child: ClipRect(
            child: Align(
              alignment: Alignment.bottomCenter,
              widthFactor: style.imageWidthFactor,
              child: Image(image: dark ? darkImage ?? image : image),
            ),
          ),
        ),
        if (style.dim > 0)
          ColoredBox(color: shade.withValues(alpha: style.dim)),
        if (style.fadeFromTop)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [shade, shade.withValues(alpha: 0)],
                stops: const [0, 0.7],
              ),
            ),
          ),
      ],
    );
  }
}
