/// Which style asset a theme and a locale select, including the fallback to
/// English for an app language Protomaps does not label.
library;

import 'dart:io';
import 'dart:ui' show Brightness, PlatformDispatcher;

import 'package:btc_map/src/ui/map_style.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every app locale's ARB file mapped to the label language its map reads.
///
/// The keys are the ARB names in `localization/` without the `app_` prefix and
/// `.arb` suffix, so the test below fails when an app language is added without
/// deciding what its map labels say. The feature's ARBs mirror the app's own
/// (`localization/app_*.arb` at the repository root).
const _appLocaleLabelLanguages = {
  'ar': 'ar',
  'as': 'en',
  'bg': 'bg',
  'bn': 'en',
  'cs': 'cs',
  'de': 'de',
  'el': 'el',
  'en': 'en',
  'es': 'es',
  'fa': 'fa',
  'fi': 'fi',
  'fr': 'fr',
  'hi': 'hi',
  'hi_Latn': 'hi',
  'hy': 'en',
  'it': 'it',
  'ka': 'en',
  'ko': 'ko',
  'pt': 'pt',
  'pt_BR': 'pt',
  'ru': 'ru',
  'sw': 'en',
  'th': 'en',
  'tr': 'tr',
  'uk': 'uk',
  'vi': 'vi',
  'zh': 'zh-Hans',
};

void main() {
  group('resolveMapLabelLanguage', () {
    test('keeps a locale Protomaps supports', () {
      expect(resolveMapLabelLanguage('en'), 'en');
      expect(resolveMapLabelLanguage('fr'), 'fr');
      expect(resolveMapLabelLanguage('zh-Hans'), 'zh-Hans');
    });

    test('drops the region of a supported language', () {
      expect(resolveMapLabelLanguage('fr-CA'), 'fr');
      expect(resolveMapLabelLanguage('pt-BR'), 'pt');
      expect(resolveMapLabelLanguage('de-DE'), 'de');
      expect(resolveMapLabelLanguage('en-US'), 'en');
    });

    test('drops a script subtag the way it drops a region', () {
      // The app's Hinglish locale is `hi` + script `Latn`; Protomaps labels
      // Hindi in Devanagari only.
      expect(resolveMapLabelLanguage('hi-Latn'), 'hi');
    });

    test('accepts underscore tags', () {
      expect(resolveMapLabelLanguage('pt_BR'), 'pt');
      expect(resolveMapLabelLanguage('hi_Latn'), 'hi');
      expect(resolveMapLabelLanguage('en_US'), 'en');
    });

    test('maps a bare zh to simplified Chinese', () {
      expect(resolveMapLabelLanguage('zh'), 'zh-Hans');
      expect(resolveMapLabelLanguage('zh-CN'), 'zh-Hans');
      expect(resolveMapLabelLanguage('zh_CN'), 'zh-Hans');
    });

    test('maps traditional-script regions to zh-Hant', () {
      for (final tag in [
        'zh-TW',
        'zh_TW',
        'zh-HK',
        'zh_HK',
        'zh-MO',
        'zh_MO',
      ]) {
        expect(resolveMapLabelLanguage(tag), 'zh-Hant', reason: tag);
      }
    });

    test('falls back to en for a language Protomaps does not label', () {
      // The app's own locales without Protomaps label fields.
      for (final tag in ['as', 'bn', 'hy', 'ka', 'sw', 'th']) {
        expect(resolveMapLabelLanguage(tag), 'en', reason: tag);
      }
      // And a language the app cannot reach at all.
      expect(resolveMapLabelLanguage('xx'), 'en');
      expect(resolveMapLabelLanguage('xx-YY'), 'en');
    });

    test('falls back to en for an empty or unresolvable tag', () {
      expect(resolveMapLabelLanguage(''), 'en');
      expect(resolveMapLabelLanguage('-'), 'en');
    });

    test('reads the device locale when given nothing', () {
      final deviceTag = PlatformDispatcher.instance.locale.toLanguageTag();
      expect(resolveMapLabelLanguage(null), resolveMapLabelLanguage(deviceTag));
    });
  });

  group('bullMapStyleAsset', () {
    test('uses a package-qualified asset key', () {
      // MapLibre Native resolves the key against the root app's bundle, so the
      // package name has to be part of it; an unqualified key would not load.
      expect(
        bullMapStyleAsset(brightness: Brightness.light, localeTag: 'en'),
        'packages/btc_map/assets/map_styles/light/en.json',
      );
      expect(
        bullMapStyleAsset(brightness: Brightness.dark, localeTag: 'en'),
        'packages/btc_map/assets/map_styles/dark/en.json',
      );
      expect(
        bullMapStyleAsset(brightness: Brightness.light, localeTag: 'en'),
        startsWith('packages/btc_map/$bullMapStyleAssetRoot/'),
      );
    });

    test('follows the locale into a shipped language', () {
      expect(
        bullMapStyleAsset(brightness: Brightness.dark, localeTag: 'fr-CA'),
        'packages/btc_map/assets/map_styles/dark/fr.json',
      );
      expect(
        bullMapStyleAsset(brightness: Brightness.light, localeTag: 'zh-CN'),
        'packages/btc_map/assets/map_styles/light/zh-Hans.json',
      );
    });

    test('falls back to en for an app language Protomaps does not label', () {
      expect(
        bullMapStyleAsset(brightness: Brightness.light, localeTag: 'th'),
        'packages/btc_map/assets/map_styles/light/en.json',
      );
    });

    test('never selects a language without a shipped style', () {
      // `zh-Hant` is a Protomaps language the app cannot reach: it resolves,
      // then clamps to the English style rather than a missing asset.
      expect(resolveMapLabelLanguage('zh-TW'), 'zh-Hant');
      expect(
        bullMapStyleAsset(brightness: Brightness.light, localeTag: 'zh-TW'),
        'packages/btc_map/assets/map_styles/light/en.json',
      );
      for (final theme in Brightness.values) {
        for (final language in protomapsLabelLanguages) {
          // Every Protomaps language ends up either in its own style or in
          // English, never in an asset this package does not ship.
          final expected = bullMapShippedLabelLanguages.contains(language)
              ? language
              : 'en';
          expect(
            bullMapStyleAsset(brightness: theme, localeTag: language),
            endsWith('/${theme.name}/$expected.json'),
            reason: '$theme $language',
          );
        }
      }
    });

    test('every shipped language has an asset and no other language does', () {
      expect(bullMapShippedLabelLanguages, hasLength(19));
      for (final theme in Brightness.values) {
        for (final language in bullMapShippedLabelLanguages) {
          expect(
            bullMapStyleAsset(brightness: theme, localeTag: language),
            endsWith('/${theme.name}/$language.json'),
            reason: '$theme $language',
          );
        }
      }
    });
  });

  group('the app locales', () {
    test('every shipped language is one the app can reach', () {
      final reachable = _appLocaleLabelLanguages.values.toSet();
      expect(reachable, bullMapShippedLabelLanguages);
    });

    test('the six app locales without Protomaps labels read English', () {
      // The app's Assamese, Bengali, Armenian, Georgian, Swahili and Thai have
      // no Protomaps label fields. Kept explicit so a resolver change cannot
      // silently claim otherwise.
      expect(
        _appLocaleLabelLanguages.entries
            .where((entry) => entry.value == 'en' && entry.key != 'en')
            .map((entry) => entry.key)
            .toSet(),
        {'as', 'bn', 'hy', 'ka', 'sw', 'th'},
      );
    });

    for (final entry in _appLocaleLabelLanguages.entries) {
      test('${entry.key} reads ${entry.value} labels', () {
        final language = entry.value;
        // The app hands the resolver its own locale: `Locale.fromSubtags` with
        // the language, then region and script as `toLanguageTag` writes them.
        for (final tag in {entry.key, entry.key.replaceAll('_', '-')}) {
          expect(resolveMapLabelLanguage(tag), language, reason: tag);
          expect(
            bullMapStyleAsset(brightness: Brightness.light, localeTag: tag),
            'packages/btc_map/assets/map_styles/light/$language.json',
            reason: tag,
          );
          expect(
            bullMapStyleAsset(brightness: Brightness.dark, localeTag: tag),
            'packages/btc_map/assets/map_styles/dark/$language.json',
            reason: tag,
          );
        }
      });
    }

    test('the ARB files on disk are exactly the mapped locales', () {
      final files = Directory('localization')
          .listSync()
          .map((file) => file.uri.pathSegments.last)
          .where((name) => name.startsWith('app_') && name.endsWith('.arb'))
          .map((name) => name.substring(4, name.length - 4))
          .toSet();
      expect(files, _appLocaleLabelLanguages.keys.toSet());
    });
  });
}
