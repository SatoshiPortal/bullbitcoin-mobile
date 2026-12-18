import 'package:bull_ui/bull_ui.dart' show Locale, LocalizationsDelegate;

import '../../generated/l10n/ark_localizations.dart';

/// Use the application's locale for translated Ark copy and English for
/// locales with no Ark catalogue.
final class ArkFallbackDelegate
    extends LocalizationsDelegate<ArkLocalizations> {
  const ArkFallbackDelegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<ArkLocalizations> load(Locale locale) =>
      ArkLocalizations.delegate.load(
        ArkLocalizations.delegate.isSupported(locale)
            ? locale
            : const Locale('en'),
      );
  @override
  bool shouldReload(ArkFallbackDelegate old) => false;
}
