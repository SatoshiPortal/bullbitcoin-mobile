/// Brightness-invariant component sizes (px).
abstract final class BullSizes {
  /// Minimum height shared by the cards stacked on a home screen: the quick
  /// action bar, a wallet card and the banners above them. Tall enough for a
  /// home warning with a one-line title and a two-line description.
  static const double homeCard = 88;

  /// Space between the cards stacked on a home screen, and between the
  /// shortcuts bar and the first card.
  static const double homeCardGap = 8;

  /// Minimum interactive tap target across the design system (accessibility floor).
  static const double touchTarget = 48;

  /// Minimum height for compact inline actions on launch screens.
  static const double compactTouchTarget = 44;

  /// Standard action button height.
  static const double button = 54;

  /// Compact button visual height (keeps [touchTarget] hit box when permitted).
  static const double buttonCompact = 40;

  /// Letter spacing for button labels (validated against long FR/DE/RU copy).
  static const double buttonTracking = 0.4;

  /// Inline glyph for a role action button.
  static const double buttonIcon = 20;

  /// Ink outline on secondary and on-dark actions.
  static const double outlinedButtonBorder = 1.5;

  /// Standard top app bar height.
  static const double topBar = 52;

  /// Standard single-line text input height.
  static const double input = 52;

  /// Width of a short value field set beside its row label, wide enough for
  /// eight digits and a unit.
  static const double inlineField = 136;

  /// Box and glyph for a guidance heading.
  static const double guidanceIconBox = 52;
  static const double guidanceIcon = 22;

  /// Minimum height of a compact list row.
  static const double rowCompact = 48;

  /// Minimum height of a standard list row.
  static const double row = 60;

  /// Minimum height of a tall list row (icon + two lines or rich leading).
  static const double rowTall = 68;

  /// Standard hairline divider / outline stroke width.
  static const double borderHairline = 1;

  /// Left accent bar thickness on [BullNotice].
  static const double noticeAccent = 3;
}

/// Brightness-invariant spacing scale (px).
///
/// A fixed design-system scale — spacing never scales with screen size.
abstract final class BullSpacing {
  static const double zero = 0;
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;

  /// Standard horizontal page gutter shared by page bodies, footers and sheets.
  static const double page = 20;

  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
  static const double xxxl = 64;
}
