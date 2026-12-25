import 'package:flutter/widgets.dart';

import 'package:onboarding_pages/onboarding_pages.dart';

extension OnboardingLocalizationsContext on BuildContext {
  OnboardingLocalizations get loc => OnboardingLocalizations.of(this);
}
