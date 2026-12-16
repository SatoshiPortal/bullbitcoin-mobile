import 'package:flutter/widgets.dart';

/// Brand images shared with the host's other flows.
final class WizardBranding {
  /// Transparent brand glyph shown on the welcome page, where its seven taps
  /// toggle the superuser mode.
  final ImageProvider logo;

  const WizardBranding({required this.logo});
}
