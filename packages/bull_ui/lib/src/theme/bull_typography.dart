import 'package:material_ui/material_ui.dart';

/// A text role of the [BullTypography] scale.
enum BullTextRole { display, headline, title, subtitle, body, label, caption }

/// The `bull_ui` type scale, one [TextStyle] per role, injected by the app as a [ThemeExtension] next to [BullTheme].
///
/// Components read a role through [BullTypographyX.bullType] (e.g. `context.bullType.body`) or `BullText(role: …)`. [standard] holds Bull's values.
///
/// Sizes are logical px, never pre-multiplied: [Text] applies the system text scaler. A caller may `copyWith` a role's `fontWeight` or `color`, never its `fontSize`.
@immutable
class BullTypography extends ThemeExtension<BullTypography> {
  /// Large figures, such as a balance or hero display.
  final TextStyle display;

  /// Screen headings.
  final TextStyle headline;

  /// Section and dialog titles.
  final TextStyle title;

  /// Card and list headings.
  final TextStyle subtitle;

  /// Running text and entered values.
  final TextStyle body;

  /// Buttons, tabs and field labels.
  final TextStyle label;

  /// Hints, tags and fine print; the smallest size in the scale.
  final TextStyle caption;

  const BullTypography({
    required this.display,
    required this.headline,
    required this.title,
    required this.subtitle,
    required this.body,
    required this.label,
    required this.caption,
  });

  /// The body and UI family, declared by the app's `pubspec.yaml`.
  static const fontFamily = 'Golos Text';

  /// Bull's display/brand family (`Bebas Neue`), with [fontFamily] fallback for
  /// scripts outside Latin (e.g. Cyrillic).
  static const brandFamily = 'Bebas Neue';

  /// Bull's Field Manual type scale: `Bebas Neue` on `display` and `headline`
  /// (falling back to `Golos Text` on non-Latin scripts), and `Golos Text` on
  /// `title` through `caption`, using only the shipped weights (400, 500, 700).
  static const standard = BullTypography(
    display: TextStyle(
      fontFamily: brandFamily,
      fontFamilyFallback: [fontFamily],
      fontSize: 44,
      height: 44 / 44,
      fontWeight: FontWeight.w400,
    ),
    headline: TextStyle(
      fontFamily: brandFamily,
      fontFamilyFallback: [fontFamily],
      fontSize: 28,
      height: 32 / 28,
      fontWeight: FontWeight.w400,
    ),
    title: TextStyle(
      fontFamily: fontFamily,
      fontSize: 22,
      height: 28 / 22,
      fontWeight: FontWeight.w700,
    ),
    subtitle: TextStyle(
      fontFamily: fontFamily,
      fontSize: 18,
      height: 24 / 18,
      fontWeight: FontWeight.w500,
    ),
    body: TextStyle(
      fontFamily: fontFamily,
      fontSize: 15,
      height: 21 / 15,
      fontWeight: FontWeight.w400,
    ),
    label: TextStyle(
      fontFamily: fontFamily,
      fontSize: 14,
      height: 20 / 14,
      fontWeight: FontWeight.w500,
    ),
    caption: TextStyle(
      fontFamily: fontFamily,
      fontSize: 12,
      height: 16 / 12,
      fontWeight: FontWeight.w400,
    ),
  );

  /// Section eyebrow style: bold tracked caption derived from [caption].
  TextStyle get eyebrow =>
      caption.copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.0);

  /// Field Manual page title (prototype `.title`): [display] at 40 with a
  /// tight 0.95 line height.
  TextStyle get pageTitle => display.copyWith(fontSize: 40, height: 0.95);

  /// Field Manual title of a finished flow (prototype `.title` at 44, as on
  /// `ex-limit-done` and `ex-dca-done`): [pageTitle], larger.
  TextStyle get doneTitle => pageTitle.copyWith(fontSize: 44);

  /// Field Manual sheet, dialog and section heading (prototype `.h2`):
  /// [display] at 30 on a single-line height.
  TextStyle get sheetTitle => display.copyWith(fontSize: 30, height: 1);

  /// Field Manual amount being entered or reviewed (prototype `.amt .big`):
  /// [display] at 72 on a tight 0.95 line height.
  TextStyle get heroAmount => display.copyWith(fontSize: 72, height: 0.95);

  /// The unit beside a hero amount (prototype `.amt .unit`): 42 % of the
  /// number's own size, so it shrinks with a long amount.
  TextStyle heroUnit(TextStyle amount) {
    final size = amount.fontSize ?? heroAmount.fontSize;
    return amount.copyWith(fontSize: size == null ? null : size * 0.42);
  }

  /// Field Manual amount summary at the top of a review or result screen
  /// (prototype `.big`): [display] at 60.
  TextStyle get bigAmount => display.copyWith(fontSize: 60, height: 0.95);

  /// Field Manual uppercase section label (prototype `.sec`): bold tracked
  /// caption.
  TextStyle get sectionLabel =>
      caption.copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.2);

  /// Compact Field Manual heading (prototype `.h2` at 20): [display] on a
  /// single-line height, for a screen title that carries no bar.
  TextStyle get compactHeading => display.copyWith(fontSize: 20, height: 1);

  /// Tabular numeric / identifier style derived from [label].
  TextStyle get mono =>
      label.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// Full identifiers use equally wide glyphs so split lines align.
  TextStyle get identifier => body.copyWith(
    fontFamily: 'monospace',
    fontFamilyFallback: const ['Menlo', 'Courier New'],
  );

  /// Compact identifier in a read-only list, such as a server host
  /// (prototype `.mono`): [identifier] at 13.
  TextStyle get identifierCompact => identifier.copyWith(fontSize: 13);

  /// Display magnitude and accompanying unit in a transaction hero.
  TextStyle get transactionAmount =>
      display.copyWith(fontSize: 60, height: .95);
  TextStyle get transactionUnit => display.copyWith(fontSize: 30);

  /// Wallet detail's monetary block, distinct from transaction details.
  TextStyle get walletDetailAmount =>
      display.copyWith(fontSize: 64, height: .95, letterSpacing: .5);
  TextStyle get walletDetailUnit => display.copyWith(fontSize: 32);

  /// Compact notice typography on the wallet detail.
  TextStyle get walletDetailNote => body.copyWith(fontSize: 13.5, height: 1.45);
  TextStyle get walletDetailNoticeTitle => body.copyWith(fontSize: 14);
  TextStyle get walletDetailNoticeCaption => caption.copyWith(fontSize: 12.5);

  /// Compact magnitude and unit for a caption below the Status scene.
  TextStyle get transactionStatusAmount =>
      display.copyWith(fontSize: 44, height: .95);
  TextStyle get transactionStatusUnit => display.copyWith(fontSize: 22);

  /// Resolves the scale once at the theme boundary, before projecting it.
  ///
  /// Material must not fill missing properties from slot-specific defaults:
  /// two slots of the same role must remain identical apart from their weight.
  /// Explicit colour keeps non-inheriting styles legible in both brightnesses.
  BullTypography resolved(Color defaultColor) {
    TextStyle resolve(TextStyle style) => style.copyWith(
      inherit: false,
      color: style.color ?? defaultColor,
      letterSpacing: style.letterSpacing ?? 0,
      textBaseline: style.textBaseline ?? TextBaseline.alphabetic,
      leadingDistribution:
          style.leadingDistribution ?? TextLeadingDistribution.even,
    );
    return BullTypography(
      display: resolve(display),
      headline: resolve(headline),
      title: resolve(title),
      subtitle: resolve(subtitle),
      body: resolve(body),
      label: resolve(label),
      caption: resolve(caption),
    );
  }

  /// This scale set in [family]: every size, line height and weight stays.
  BullTypography withFamily(String family) => BullTypography(
    display: display.copyWith(fontFamily: family),
    headline: headline.copyWith(fontFamily: family),
    title: title.copyWith(fontFamily: family),
    subtitle: subtitle.copyWith(fontFamily: family),
    body: body.copyWith(fontFamily: family),
    label: label.copyWith(fontFamily: family),
    caption: caption.copyWith(fontFamily: family),
  );

  /// The style of [role].
  TextStyle of(BullTextRole role) => switch (role) {
    BullTextRole.display => display,
    BullTextRole.headline => headline,
    BullTextRole.title => title,
    BullTextRole.subtitle => subtitle,
    BullTextRole.body => body,
    BullTextRole.label => label,
    BullTextRole.caption => caption,
  };

  /// Projects the roles onto Material's [TextTheme] slots, so widgets that read `Theme.of(context).textTheme` follow the same scale.
  TextTheme toTextTheme() => TextTheme(
    displayLarge: display,
    displayMedium: display,
    displaySmall: headline,
    headlineLarge: subtitle.copyWith(fontWeight: FontWeight.w700),
    headlineMedium: subtitle.copyWith(fontWeight: FontWeight.w500),
    headlineSmall: subtitle.copyWith(fontWeight: FontWeight.w400),
    titleLarge: title,
    titleMedium: body.copyWith(fontWeight: FontWeight.w500),
    titleSmall: label,
    bodyLarge: body.copyWith(fontWeight: FontWeight.w500),
    bodyMedium: body,
    bodySmall: label.copyWith(fontWeight: FontWeight.w400),
    labelLarge: label,
    labelMedium: caption,
    labelSmall: caption,
  );

  @override
  BullTypography copyWith({
    TextStyle? display,
    TextStyle? headline,
    TextStyle? title,
    TextStyle? subtitle,
    TextStyle? body,
    TextStyle? label,
    TextStyle? caption,
  }) {
    return BullTypography(
      display: display ?? this.display,
      headline: headline ?? this.headline,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      body: body ?? this.body,
      label: label ?? this.label,
      caption: caption ?? this.caption,
    );
  }

  @override
  BullTypography lerp(
    covariant ThemeExtension<BullTypography>? other,
    double t,
  ) {
    if (other is! BullTypography) return this;
    TextStyle mix(TextStyle a, TextStyle b) => TextStyle.lerp(a, b, t) ?? a;
    return BullTypography(
      display: mix(display, other.display),
      headline: mix(headline, other.headline),
      title: mix(title, other.title),
      subtitle: mix(subtitle, other.subtitle),
      body: mix(body, other.body),
      label: mix(label, other.label),
      caption: mix(caption, other.caption),
    );
  }
}

/// Accessor for the injected [BullTypography] off any [BuildContext].
extension BullTypographyX on BuildContext {
  /// The active [BullTypography]. Throws a [StateError] if the app did not register one in its `ThemeData.extensions`.
  BullTypography get bullType {
    final type = Theme.of(this).extension<BullTypography>();
    if (type == null) {
      throw StateError(
        'No BullTypography registered: add BullTypography.standard to ThemeData.extensions.',
      );
    }
    return type;
  }
}
