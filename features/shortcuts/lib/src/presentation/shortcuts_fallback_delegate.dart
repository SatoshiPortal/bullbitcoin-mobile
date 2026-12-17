import 'package:bull_ui/bull_ui.dart' show Locale, LocalizationsDelegate;

import '../../generated/l10n/shortcuts_localizations.dart';

/// Uses the requested catalogue when available, otherwise English.
final class ShortcutsFallbackDelegate
    extends LocalizationsDelegate<ShortcutsLocalizations> {
  const ShortcutsFallbackDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<ShortcutsLocalizations> load(Locale locale) =>
      ShortcutsLocalizations.delegate.load(
        ShortcutsLocalizations.delegate.isSupported(locale)
            ? locale
            : const Locale('en'),
      );

  @override
  bool shouldReload(ShortcutsFallbackDelegate old) => false;
}
