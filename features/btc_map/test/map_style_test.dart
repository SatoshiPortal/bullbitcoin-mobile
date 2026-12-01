/// Which style URL a theme and a locale select, including the fallback to
/// English for an app language Protomaps does not label.
///
/// These are pure URL-construction tests: they never touch the network.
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

/// The URL a theme and label language select on the Bull style server.
String _styleUrl(String theme, String language) =>
    '$bullMapStyleServer/styles/$theme/$language.json';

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

  group('bullMapStyleUrl', () {
    test('points at the Bull style server', () {
      // The style is fetched over HTTPS from one centralized host, so a theme
      // or language change only ever swaps the URL path.
      expect(bullMapStyleServer, 'https://maps.bullbitcoin.com');
      expect(
        bullMapStyleUrl(brightness: Brightness.light, localeTag: 'en'),
        _styleUrl('light', 'en'),
      );
      expect(
        bullMapStyleUrl(brightness: Brightness.dark, localeTag: 'en'),
        _styleUrl('dark', 'en'),
      );
      expect(
        bullMapStyleUrl(brightness: Brightness.light, localeTag: 'en'),
        startsWith('https://maps.bullbitcoin.com/styles/'),
      );
    });

    test('follows the locale into a labelled language', () {
      expect(
        bullMapStyleUrl(brightness: Brightness.dark, localeTag: 'fr-CA'),
        _styleUrl('dark', 'fr'),
      );
      expect(
        bullMapStyleUrl(brightness: Brightness.light, localeTag: 'zh-CN'),
        _styleUrl('light', 'zh-Hans'),
      );
    });

    test('falls back to en for an app language Protomaps does not label', () {
      expect(
        bullMapStyleUrl(brightness: Brightness.light, localeTag: 'th'),
        _styleUrl('light', 'en'),
      );
    });

    test('never requests a language the map does not show', () {
      // `zh-Hant` is a Protomaps language the app cannot reach: it resolves,
      // then clamps to the English style rather than a style it never asks for.
      expect(resolveMapLabelLanguage('zh-TW'), 'zh-Hant');
      expect(
        bullMapStyleUrl(brightness: Brightness.light, localeTag: 'zh-TW'),
        _styleUrl('light', 'en'),
      );
      for (final theme in Brightness.values) {
        for (final language in protomapsLabelLanguages) {
          // Every Protomaps language ends up either in its own style or in
          // English, never in a language the app cannot select.
          final expected = bullMapStyleLabelLanguages.contains(language)
              ? language
              : 'en';
          expect(
            bullMapStyleUrl(brightness: theme, localeTag: language),
            _styleUrl(theme.name, expected),
            reason: '$theme $language',
          );
        }
      }
    });

    test('covers one style URL per theme and label language', () {
      expect(bullMapStyleLabelLanguages, hasLength(19));
      final urls = {
        for (final theme in Brightness.values)
          for (final language in bullMapStyleLabelLanguages)
            bullMapStyleUrl(brightness: theme, localeTag: language),
      };
      // 2 themes x 19 languages, each URL distinct.
      expect(urls, hasLength(38));
      expect(urls, {
        for (final theme in Brightness.values)
          for (final language in bullMapStyleLabelLanguages)
            _styleUrl(theme.name, language),
      });
    });
  });

  group('the app locales', () {
    test('every requested language is one the app can reach', () {
      final reachable = _appLocaleLabelLanguages.values.toSet();
      expect(reachable, bullMapStyleLabelLanguages);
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
            bullMapStyleUrl(brightness: Brightness.light, localeTag: tag),
            _styleUrl('light', language),
            reason: tag,
          );
          expect(
            bullMapStyleUrl(brightness: Brightness.dark, localeTag: tag),
            _styleUrl('dark', language),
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
