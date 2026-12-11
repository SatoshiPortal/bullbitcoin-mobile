/// Which Protomaps label language the map shows, and which Bull style server
/// URL draws it.
///
/// The Bull Bitcoin style server serves one generated Protomaps basemap per
/// theme and label language at
/// `https://maps.bullbitcoin.com/styles/{theme}/{language}.json`. Each document
/// points at the same server's TileJSON, glyphs and sprites.
library;

import 'dart:ui' show Brightness, PlatformDispatcher;

/// BCP-47 codes the Protomaps v5 styles carry label fields for
/// (docs.protomaps.com/basemaps/localization), re-checked against the
/// `language_script_pairs` table in @protomaps/basemaps 5.7.2.
const Set<String> protomapsLabelLanguages = {
  'ar',
  'bg',
  'zh-Hans',
  'zh-Hant',
  'hr',
  'cs',
  'da',
  'nl',
  'en',
  'et',
  'fi',
  'fr',
  'de',
  'el',
  'he',
  'hi',
  'hu',
  'id',
  'ga',
  'it',
  'ja',
  'ko',
  'lv',
  'lt',
  'mt',
  'mr',
  'ne',
  'no',
  'fa',
  'pl',
  'pt',
  'ro',
  'ru',
  'sk',
  'sl',
  'es',
  'sv',
  'tr',
  'uk',
  'ur',
  'vi',
};

/// The label languages the map requests a style for, one per theme: the 18 app
/// languages Protomaps labels, plus simplified Chinese for the app's `zh`
/// locale.
///
/// The app's Assamese, Bengali, Armenian, Georgian, Swahili and Thai have no
/// Protomaps label fields, so they read English labels. Protomaps languages
/// outside this set (`ja`, `zh-Hant`, …) also end up in English.
///
/// The style server serves one style per theme and language; the URL test
/// covers every combination below.
const Set<String> bullMapStyleLabelLanguages = {
  'ar',
  'bg',
  'cs',
  'de',
  'el',
  'en',
  'es',
  'fa',
  'fi',
  'fr',
  'hi',
  'it',
  'ko',
  'pt',
  'ru',
  'tr',
  'uk',
  'vi',
  'zh-Hans',
};

/// The Bull Bitcoin style server, which serves the Protomaps basemaps the map
/// draws. It is the single host these styles come from.
const bullMapStyleServer = 'https://maps.bullbitcoin.com';

/// The best Protomaps label language for [userLocaleTag], or for the device
/// locale when it is null. Falls back to `en` when nothing matches.
///
/// A bare `zh` resolves to `zh-Hans` (simplified, the wider speaker base);
/// traditional-script regions resolve to `zh-Hant` first.
///
/// Copied from the reference implementation
/// (`packages/basemap/lib/src/map_remote_data_source.dart`, Furtive commit
/// b9b4bcd8ba387bc8a4ebb0c457a876e3f75a085e) and kept behaviourally identical:
/// exact tag, then region or script dropped, then English.
String resolveMapLabelLanguage(String? userLocaleTag) {
  final tag =
      userLocaleTag ?? PlatformDispatcher.instance.locale.toLanguageTag();
  if (protomapsLabelLanguages.contains(tag)) return tag;
  if (tag == 'zh-TW' ||
      tag == 'zh_TW' ||
      tag == 'zh-HK' ||
      tag == 'zh_HK' ||
      tag == 'zh-MO' ||
      tag == 'zh_MO') {
    return 'zh-Hant';
  }
  final lang = tag.split(RegExp(r'[-_]')).first;
  if (lang == 'zh') return 'zh-Hans';
  if (protomapsLabelLanguages.contains(lang)) return lang;
  return 'en';
}

/// The style URL for [brightness] and [localeTag], as the value
/// `MapLibreMap.styleString` takes.
///
/// [localeTag] is the app's own locale, so a language change relabels the map
/// with the app. A language Protomaps labels but the map does not request
/// (`zh-Hant`) reads English: the style is selected by URL, so there is no
/// fallback from a style that is never asked for.
String bullMapStyleUrl({
  required Brightness brightness,
  required String? localeTag,
}) {
  final requested = resolveMapLabelLanguage(localeTag);
  final language = bullMapStyleLabelLanguages.contains(requested)
      ? requested
      : 'en';
  final theme = brightness == Brightness.dark ? 'dark' : 'light';
  return '$bullMapStyleServer/styles/$theme/$language.json';
}
