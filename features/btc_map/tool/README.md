# Generating the map styles

`generate_map_styles.js` writes the 38 Protomaps styles `features/btc_map` ships: 2 themes (light, dark) times the 19 label languages the app can reach. They are the whole basemap; the merchant overlay is drawn at runtime by `lib/src/ui/bull_map_view.dart`.

The only input is pinned: `@protomaps/basemaps` 5.7.2, the official CJS build, from

```
https://unpkg.com/@protomaps/basemaps@5.7.2/dist/cjs/index.cjs
```

with `sha256 21bc02e59536a61e78f0cbb92a845e1c5d3ef18dc1e20be2b2ac2351b17e7780`. The script refuses any other file, because every style is reviewed against that exact layer set. The build is not vendored here.

```sh
node features/btc_map/tool/generate_map_styles.js /path/to/basemaps-5.7.2.cjs
```

With no second argument it rewrites `features/btc_map/assets/map_styles/{light,dark}/<language>.json` in place, one compact line each. Pass an output directory to regenerate somewhere else and compare instead:

```sh
node features/btc_map/tool/generate_map_styles.js /path/to/basemaps-5.7.2.cjs /tmp/styles
diff -r /tmp/styles features/btc_map/assets/map_styles
```

The script never deletes: a JSON file it did not write is reported as stale and left alone. `test/map_styles_assets_test.dart` fails on such a leftover, on a missing or extra style, and on any document that stops pointing at the Bull Bitcoin TileJSON, loses the OpenStreetMap credit, or reaches for a font or sprite host our tile server would answer with a 404.

Each style is a JSON document that points at:

- tiles: the Bull Bitcoin TileJSON, `https://maps.bullbitcoin.com/planet.json`;
- glyphs: `https://protomaps.github.io/basemaps-assets/fonts/{fontstack}/{range}.pbf`;
- sprites: `https://protomaps.github.io/basemaps-assets/sprites/v4/{light|dark}`.

Our tile server serves only `/planet.json` and the tiles its TileJSON lists; its `/styles`, `/fonts` and `/sprites` paths answer 404.

The language list lives in two places that must agree: `LANGUAGES` in the script and `bullMapShippedLabelLanguages` in `lib/src/ui/map_style.dart`. The asset test compares the shipped files with the Dart set, so a mismatch fails the suite.

Node runs at generation time only. Nothing here is a pubspec dependency, and no JavaScript ships in the app.
