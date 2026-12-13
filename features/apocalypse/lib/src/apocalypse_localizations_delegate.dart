import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/apocalypse_localizations.dart';

/// Uses the English catalog in app locales awaiting translation.
const LocalizationsDelegate<ApocalypseLocalizations>
apocalypseLocalizationsDelegate = _ApocalypseLocalizationsDelegate();

class _ApocalypseLocalizationsDelegate
    extends LocalizationsDelegate<ApocalypseLocalizations> {
  const _ApocalypseLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<ApocalypseLocalizations> load(Locale locale) =>
      ApocalypseLocalizations.delegate.load(
        ApocalypseLocalizations.delegate.isSupported(locale)
            ? locale
            : const Locale('en'),
      );

  @override
  bool shouldReload(_ApocalypseLocalizationsDelegate old) => false;
}
