import 'package:bull_ui/bull_ui.dart' show Locale, LocalizationsDelegate;

import '../../generated/l10n/shortcuts_localizations.dart';

/// Uses French when available and English for other application locales.
final class ShortcutsFallbackDelegate
    extends LocalizationsDelegate<ShortcutsLocalizations> {
  const ShortcutsFallbackDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<ShortcutsLocalizations> load(Locale locale) => ShortcutsLocalizations
      .delegate
      .load(Locale(locale.languageCode == 'fr' ? 'fr' : 'en'));

  @override
  bool shouldReload(ShortcutsFallbackDelegate old) => false;
}
