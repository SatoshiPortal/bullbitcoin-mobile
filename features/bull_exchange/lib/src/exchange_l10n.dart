import 'package:bull_ui/bull_ui.dart'
    show BullTheme, BullThemeX, BullUiLocalizations;
import 'package:flutter/widgets.dart';

import 'package:exchange_pages/exchange_pages.dart';

extension ExchangeL10n on BuildContext {
  ExchangeLocalizations get loc => ExchangeLocalizations.of(this);
  BullUiLocalizations get kitLoc => BullUiLocalizations.of(this);
}

extension ExchangeTheme on BuildContext {
  BullTheme get appColors => bull;
}
