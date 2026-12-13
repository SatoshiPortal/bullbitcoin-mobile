import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/post_apocalypse_localizations.dart';
import '../generated/l10n/post_apocalypse_localizations_en.dart';
import 'domain/post_apocalypse_failure.dart';

/// Falls back to English copy when the host locale has no translation.
const LocalizationsDelegate<PostApocalypseLocalizations>
postApocalypseLocalizationsDelegate = _Delegate();

class _Delegate extends LocalizationsDelegate<PostApocalypseLocalizations> {
  const _Delegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<PostApocalypseLocalizations> load(Locale locale) {
    final d = PostApocalypseLocalizations.delegate;
    return d.load(d.isSupported(locale) ? locale : const Locale('en'));
  }

  @override
  bool shouldReload(_Delegate old) => false;
}

extension PostApocalypseLocX on BuildContext {
  PostApocalypseLocalizations get paLoc =>
      Localizations.of<PostApocalypseLocalizations>(
        this,
        PostApocalypseLocalizations,
      ) ??
      PostApocalypseLocalizationsEn();
  String errText(PostApocalypseFailure f) => switch (f) {
    PostApocalypseNoDefaultWallet() => paLoc.noDefaultError,
    PostApocalypseSyncFailure() => paLoc.syncError,
    PostApocalypseUnsupportedNetwork() ||
    PostApocalypseSecretFailure() ||
    PostApocalypsePreferencesFailure() ||
    PostApocalypseStorageFailure() => paLoc.failedError,
  };
}

PostApocalypseLocalizations postApocalypseLocalizationsForLanguage(String _) =>
    PostApocalypseLocalizationsEn();
