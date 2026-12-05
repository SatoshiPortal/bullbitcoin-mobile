import 'package:material_ui/material_ui.dart';

/// The brand art a pattern header surface can wear.
enum BullPatternScheme { launch, bitcoin, instant, ark }

/// The fixed colours of one pattern tile.
///
/// This is brand artwork, not theme-role colour: the pattern keeps the same
/// values in a light and a dark theme, so the raw colour literals live here
/// and nowhere else.
///
/// A tile is 207.846 × 120 units, painted at 150 × 86.6 logical px (the
/// prototype's `background-size: 150px 86.6px`). [gradient] runs top to
/// bottom over the tiled surface and darkens its top.
@immutable
class BullPatternColors {
  /// Creates a palette from its tile fill, two strokes and overlay gradient.
  const BullPatternColors({
    required this.base,
    required this.shade,
    required this.line,
    required this.gradient,
    required this.stops,
  });

  /// The tile rectangle.
  final Color base;

  /// The wide stroke, drawn first.
  final Color shade;

  /// The narrow stroke, drawn on top.
  final Color line;

  /// The top-to-bottom overlay colours.
  final List<Color> gradient;

  /// The positions of [gradient], aligned with it.
  final List<double> stops;

  /// The palette of [scheme].
  static BullPatternColors of(BullPatternScheme scheme) => switch (scheme) {
    BullPatternScheme.launch => launch,
    BullPatternScheme.bitcoin => bitcoin,
    BullPatternScheme.instant => instant,
    BullPatternScheme.ark => ark,
  };

  /// The red launch surface, dark from its top to near-black at its foot.
  static const launch = BullPatternColors(
    base: Color(0xFFC80A0A),
    shade: Color(0xFFA10606),
    line: Color(0xFFC80A0A),
    gradient: [Color(0x0D0E0F12), Color(0x400E0F12), Color(0xF70E0F12)],
    stops: [0, 0.4, 1],
  );

  /// The red Bitcoin account surface, dark at its top and clear at its foot.
  static const bitcoin = BullPatternColors(
    base: Color(0xFFC80A0A),
    shade: Color(0xFFA10606),
    line: Color(0xFFC80A0A),
    gradient: [Color(0xED0E0F12), Color(0x9E0E0F12), Color(0x2E0E0F12)],
    stops: [0, 0.55, 1],
  );

  /// The teal Instant account surface.
  static const instant = BullPatternColors(
    base: Color(0xFF0F6E68),
    shade: Color(0xFF0A4F4B),
    line: Color(0xFF0F6E68),
    gradient: [Color(0xEB0A0E10), Color(0x8C0A0E10), Color(0x1F0A0E10)],
    stops: [0, 0.6, 1],
  );

  /// The graphite Ark account surface.
  static const ark = BullPatternColors(
    base: Color(0xFF34363E),
    shade: Color(0xFF24252B),
    line: Color(0xFF34363E),
    gradient: [Color(0xD90A0A0C), Color(0x730A0A0C), Color(0x1A0A0A0C)],
    stops: [0, 0.6, 1],
  );
}

/// The fixed foreground of a pattern surface, legible on every scheme.
abstract final class BullPatternInk {
  /// Primary text and icons.
  static const text = Color(0xFFF5F4F0);

  /// Eyebrows and quiet detail.
  static const muted = Color(0xFFA3A29C);

  /// Unit suffixes and secondary values.
  static const strongMuted = Color(0xFFD8D6D0);

  /// Rules, outlines and dotted underlines on the pattern.
  static const hairline = Color(0x55FFFFFF);

  /// Success signal on the ink surface; the light-theme green is too dark there.
  static const success = Color(0xFF4CC27A);

  /// Warning signal on the ink surface; the light-theme amber is too dark there.
  static const warning = Color(0xFFE39B2E);

  /// Error signal on the ink surface; reads on the darkened tile.
  static const error = Color(0xFFE0302A);
}
