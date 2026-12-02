import 'package:flutter/widgets.dart';

import '../generated/l10n/legacy_rescue_localizations.dart';

extension LegacyRescueLocalizationsContext on BuildContext {
  LegacyRescueLocalizations get loc => LegacyRescueLocalizations.of(this);
}
