/// Structural checks on every generated style this package ships.
///
/// These read the JSON the package actually bundles, so they fail if the
/// generator stops pointing at the Bull Bitcoin tile server, loses the
/// OpenStreetMap credit, reaches for a font or sprite host our server would
/// answer with a 404, or ships a language no app locale selects.
///
/// The documents are loaded from the asset bundle the test build produces: an
/// asset missing from `pubspec.yaml` fails here, not on a device.
library;

import 'dart:convert';
import 'dart:io';

import 'package:btc_map/src/ui/map_style.dart';
import 'package:flutter/services.dart' show AssetManifest, rootBundle;
import 'package:flutter_test/flutter_test.dart';

/// The themes the generator writes, one directory each.
const _themes = ['light', 'dark'];

/// The Bull Bitcoin tile server. It serves this TileJSON and the tiles it lists;
/// its `/styles`, `/fonts` and `/sprites` paths answer 404.
const _tileJsonUrl = 'https://maps.bullbitcoin.com/planet.json';

/// Official Protomaps assets on GitHub Pages.
const _glyphsUrl =
    'https://protomaps.github.io/basemaps-assets/fonts/{fontstack}/{range}.pbf';
const _spriteBase = 'https://protomaps.github.io/basemaps-assets/sprites/v4';

/// Every style the package must ship, package-relative.
final _expectedStyles = {
  for (final theme in _themes)
    for (final language in bullMapShippedLabelLanguages)
      '$bullMapStyleAssetRoot/$theme/$language.json',
};

Future<Map<String, Object?>> _loadStyle(String assetKey) async =>
    jsonDecode(await rootBundle.loadString(assetKey)) as Map<String, Object?>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ships exactly one style per theme and shipped language', () async {
    expect(bullMapShippedLabelLanguages, hasLength(19));
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final bundled = manifest
        .listAssets()
        .where((key) => key.startsWith('$bullMapStyleAssetRoot/'))
        .toSet();
    expect(bundled, _expectedStyles);
    expect(bundled, hasLength(38));
  });

  test('the style directories hold exactly those files', () {
    // The manifest proves what is bundled; this also fails on a stale document
    // left in a declared directory.
    final onDisk = {
      for (final theme in _themes)
        for (final file in Directory(
          '$bullMapStyleAssetRoot/$theme',
        ).listSync())
          '$bullMapStyleAssetRoot/$theme/${file.uri.pathSegments.last}',
    };
    expect(onDisk, _expectedStyles);
  });

  for (final theme in _themes) {
    for (final language in bullMapShippedLabelLanguages) {
      final assetKey = '$bullMapStyleAssetRoot/$theme/$language.json';

      test('$theme/$language is a compact Bull TileJSON style', () async {
        final text = await rootBundle.loadString(assetKey);
        // One physical line, so 38 documents stay reviewable in a diff.
        expect(
          text.substring(0, text.length - 1),
          isNot(contains('\n')),
          reason: 'compact JSON',
        );
        expect(text.endsWith('\n'), isTrue);

        final style = jsonDecode(text) as Map<String, Object?>;
        expect(style['version'], 8);

        final sources = style['sources'] as Map<String, Object?>;
        expect(sources.keys, ['protomaps']);
        final source = sources['protomaps'] as Map<String, Object?>;
        expect(source['type'], 'vector');
        expect(source['url'], _tileJsonUrl);
        // OpenStreetMap's licence credit must survive generation.
        expect(source['attribution'], contains('OpenStreetMap'));

        // Glyphs and sprites come from the official Protomaps assets: our
        // server serves none of its own.
        expect(style['glyphs'], _glyphsUrl);
        expect(style['sprite'], '$_spriteBase/$theme');

        final document = jsonEncode(style);
        expect(
          'maps.bullbitcoin.com'.allMatches(document).length,
          1,
          reason: 'only the TileJSON URL may mention the tile host',
        );
        for (final path in ['/fonts/', '/sprites/', '/styles/']) {
          expect(
            document.contains('maps.bullbitcoin.com$path'),
            isFalse,
            reason: 'our server answers 404 on $path',
          );
        }
        expect(
          document.toLowerCase(),
          isNot(contains('openfreemap')),
          reason: 'the previous tile provider must be gone',
        );
      });

      test('$theme/$language carries the basemap layers and labels', () async {
        final style = await _loadStyle(assetKey);
        final layers = (style['layers'] as List).cast<Map<String, Object?>>();
        // 5.7.2's layer set for a vector source with labels.
        expect(layers, hasLength(71));
        expect(layers.first['type'], 'background');
        for (final layer in layers) {
          if (layer.containsKey('source')) {
            expect(layer['source'], 'protomaps');
          }
        }
        // Label expressions name the requested language's field, which is what
        // makes the 19 assets 19 distinct styles.
        final symbols = jsonEncode(
          layers.where((layer) => layer['type'] == 'symbol').toList(),
        );
        expect(symbols, contains('name:$language'));
      });
    }
  }

  test('light and dark differ by flavour only', () async {
    final light = await _loadStyle('$bullMapStyleAssetRoot/light/en.json');
    final dark = await _loadStyle('$bullMapStyleAssetRoot/dark/en.json');
    expect(light['layers'], isNot(equals(dark['layers'])));
    expect(light['sources'], dark['sources']);
  });

  test('each shipped language has its own label expressions', () async {
    // A generator that ignored its `lang` argument would still ship 38 valid
    // documents, so every language must resolve to a distinct layer set.
    final layersByLanguage = <String, String>{};
    for (final language in bullMapShippedLabelLanguages) {
      final style = await _loadStyle(
        '$bullMapStyleAssetRoot/light/$language.json',
      );
      layersByLanguage[language] = jsonEncode(style['layers']);
    }
    expect(
      layersByLanguage.values.toSet(),
      hasLength(bullMapShippedLabelLanguages.length),
    );
  });
}
