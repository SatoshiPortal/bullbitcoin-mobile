/// Which Protomaps label language the map shows, and which generated style
/// asset draws it.
///
/// The styles are JSON documents generated from @protomaps/basemaps 5.7.2 by
/// `features/btc_map/tool/generate_map_styles.js` and shipped as assets of this
/// package. Each one points at the Bull Bitcoin tile server's TileJSON for its
/// tiles and at the official Protomaps GitHub assets for glyphs and sprites:
/// our server serves only `/planet.json` and `/planet/{z}/{x}/{y}.mvt` (its
/// `/styles`, `/fonts` and `/sprites` paths answer 404).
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

/// The label languages this package ships a style for, one per theme: the 18
/// app languages Protomaps labels, plus simplified Chinese for the app's `zh`
/// locale.
///
/// The app's Assamese, Bengali, Armenian, Georgian, Swahili and Thai have no
/// Protomaps label fields, so they read English labels. Every other Protomaps
/// language (`ja`, `zh-Hant`, …) is unreachable from the app and gets no asset.
///
/// Keep in sync with `LANGUAGES` in `tool/generate_map_styles.js`; the asset
/// test fails on a mismatch in either direction.
const Set<String> bullMapShippedLabelLanguages = {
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

/// Where the generated styles live, relative to this package.
const bullMapStyleAssetRoot = 'assets/map_styles';

/// MapLibre Native resolves `MapLibreMap.styleString` against the root app's
/// bundled assets, and the plugin passes the key through without adding a
/// package, so the key carries the package name explicitly. An unqualified key
/// would resolve to the root app's own `assets/` and fail to load.
const _packageAssetPrefix = 'packages/btc_map';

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

/// The style asset for [brightness] and [localeTag], as the key
/// `MapLibreMap.styleString` takes.
///
/// [localeTag] is the app's own locale, so a language change relabels the map
/// with the app. A language Protomaps labels but this package ships no style
/// for (`zh-Hant`) reads English: MapLibre cannot fall back from a style that
/// is not there.
String bullMapStyleAsset({
  required Brightness brightness,
  required String? localeTag,
}) {
  final requested = resolveMapLabelLanguage(localeTag);
  final language = bullMapShippedLabelLanguages.contains(requested)
      ? requested
      : 'en';
  final theme = brightness == Brightness.dark ? 'dark' : 'light';
  return '$_packageAssetPrefix/$bullMapStyleAssetRoot/$theme/$language.json';
}
