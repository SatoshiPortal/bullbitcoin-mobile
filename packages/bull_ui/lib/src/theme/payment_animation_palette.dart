import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// Colors used by the payment storyboard, independently of the app theme.
class PaymentAnimationPalette extends ThemeExtension<PaymentAnimationPalette> {
  const PaymentAnimationPalette();

  static const standard = PaymentAnimationPalette();

  @override
  PaymentAnimationPalette copyWith() => this;

  @override
  PaymentAnimationPalette lerp(PaymentAnimationPalette? other, double t) =>
      this;

  Color get background => AppColors.dark.background;
  Color get foreground => AppColors.dark.text;

  /// Background grid of the scene frame: the foreground at 15 % opacity.
  Color get grid => foreground.withValues(alpha: .15);
  Color get bitcoin => const Color(0xfff7931a);

  /// Bitcoin inside the swap pump, softer than [bitcoin] beside Liquid teal.
  Color get swapBitcoin => const Color(0xffe29648);
  Color get lightning => const Color(0xffffd84a);
  Color get liquid => AppColors.dark.liquidTeal;
  Color get ark => const Color(0xff6d9bff);
  Color get boltz => const Color(0xffb38cff);
  Color get payjoin => const Color(0xff9be3ff);

  /// Value moving through Bull: a light tint of the brand red, kept well apart
  /// from [failure].
  Color get exchange => const Color(0xffff9c94);
  Color get tor => const Color(0xffa07ccc);

  /// The kit's error tone; the brand red is kept for actions.
  Color get failure => AppColors.dark.error;
  Color get success => AppColors.dark.success;

  /// A broadcast transaction waiting for its confirmation.
  Color get broadcast => AppColors.dark.warning;
  Color get gray => AppColors.dark.textMuted;
}
