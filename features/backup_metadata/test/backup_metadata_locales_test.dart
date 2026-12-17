import 'package:backup_metadata/generated/l10n/backup_metadata_localizations.dart';
import 'package:backup_metadata/src/backup_metadata_localizations_delegate.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<BackupMetadataLocalizations> load(Locale locale) =>
      backupMetadataLocalizationsDelegate.load(locale);

  test('declares the locales of the other members', () {
    final codes = BackupMetadataLocalizations.supportedLocales
        .map((locale) => locale.toLanguageTag())
        .toSet();
    expect(
      codes,
      containsAll(['en', 'fr', 'de', 'ar', 'pt-BR', 'zh', 'hi-Latn']),
    );
    expect(codes, hasLength(27));
  });

  for (final code in ['de', 'ar']) {
    test('resolves $code to its own catalog', () async {
      final english = await load(const Locale('en'));
      final localized = await load(Locale(code));
      expect(localized.localeName, code);
      expect(localized.backUpNow, isNot(english.backUpNow));
    });
  }

  test('a locale without a catalog still reads English', () async {
    final english = await load(const Locale('en'));
    final unknown = await load(const Locale('xx'));
    expect(unknown.backUpNow, english.backUpNow);
  });
}
