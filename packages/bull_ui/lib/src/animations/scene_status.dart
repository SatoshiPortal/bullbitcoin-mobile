import 'package:material_ui/material_ui.dart';

import '../theme/bull_typography.dart';

/// The large status under a scene, in capitals.
class SceneStatus extends StatelessWidget {
  final String text;
  final Color color;

  /// Whether the status is also the title of its page.
  final bool header;

  const SceneStatus(
    this.text, {
    super.key,
    required this.color,
    this.header = true,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    label: text,
    header: header,
    liveRegion: true,
    child: ExcludeSemantics(
      child: Text(
        text.toUpperCase(),
        style: context.bullType.display.copyWith(
          fontFamily: BullTypography.brandFamily,
          height: 1,
          letterSpacing: .4,
          fontWeight: FontWeight.w400,
          color: color,
        ),
      ),
    ),
  );
}
