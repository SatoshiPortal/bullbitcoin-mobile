import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/ark_localizations.dart';
import '../generated/l10n/ark_localizations_en.dart';
import '../generated/l10n/ark_localizations_fr.dart';

/// Public entry widgets also work when native Ark composition is unavailable.
/// The app locale still controls the package's French/English fallback.
ArkLocalizations arkLocalizationsOf(BuildContext context) =>
    ArkLocalizations.of(context) ??
    arkLocalizationsForLanguage(
      Localizations.maybeLocaleOf(context)?.languageCode ?? 'en',
    );

extension ArkLocalizationsContext on BuildContext {
  ArkLocalizations get loc => arkLocalizationsOf(this);
}

/// Shared by context-free settings catalogues as well as visible entry widgets.
ArkLocalizations arkLocalizationsForLanguage(String localeName) =>
    localeName.split(RegExp('[-_]')).first.toLowerCase() == 'fr'
    ? ArkLocalizationsFr()
    : ArkLocalizationsEn();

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
