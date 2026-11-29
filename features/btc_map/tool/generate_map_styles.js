#!/usr/bin/env node
// Reproducible generator for the Protomaps styles features/btc_map ships.
//
// The only input is pinned: @protomaps/basemaps 5.7.2, the official CJS build,
// fetched once from the package tarball unpkg serves:
//
//   https://unpkg.com/@protomaps/basemaps@5.7.2/dist/cjs/index.cjs
//   sha256 21bc02e59536a61e78f0cbb92a845e1c5d3ef18dc1e20be2b2ac2351b17e7780
//
// A file with any other digest is a hard failure, because every style
// downstream is reviewed against this exact layer set. The build is not
// vendored in this repository: pass the path to a local copy.
//
// usage:
//   node features/btc_map/tool/generate_map_styles.js <basemaps-5.7.2.cjs> [outDir]
//
//   outDir defaults to features/btc_map/assets/map_styles, resolved from this
//   file, so the command rewrites the shipped assets in place. A different
//   outDir lets a reviewer regenerate into scratch space and compare.
//
// It writes 2 themes x 19 label languages = 38 documents, each a single line
// (`JSON.stringify(...)` + "\n") and nothing else. An unrelated file already in
// outDir is reported, never deleted.
//
// Node runs at generation time only: the app build and features/btc_map's
// pubspec do not depend on it, and no JavaScript ships in the app.

"use strict";

const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");

const BASEMAPS_SHA256 =
  "21bc02e59536a61e78f0cbb92a845e1c5d3ef18dc1e20be2b2ac2351b17e7780";

// The Bull Bitcoin tile server. It serves /planet.json and the tiles its
// TileJSON lists; its /styles, /fonts and /sprites paths answer 404, so glyphs
// and sprites come from the official Protomaps assets below.
const TILEJSON_URL = "https://maps.bullbitcoin.com/planet.json";
const GLYPHS_URL =
  "https://protomaps.github.io/basemaps-assets/fonts/{fontstack}/{range}.pbf";
const SPRITE_BASE = "https://protomaps.github.io/basemaps-assets/sprites/v4";
// The TileJSON carries the OpenStreetMap credit as well; keeping it in the
// style means the credit survives whether or not the TileJSON is loaded.
const ATTRIBUTION =
  '<a href="https://github.com/protomaps/basemaps">Protomaps</a> © ' +
  '<a href="https://osm.org/copyright">OpenStreetMap</a>';

const THEMES = ["light", "dark"];

// Every app language the basemap can label, 18 app locales Protomaps v5
// supports verbatim plus `zh` -> `zh-Hans`. Assamese, Bengali, Armenian,
// Georgian, Swahili and Thai have no Protomaps label fields and read English.
// Keep in sync with bullMapShippedLabelLanguages in
// features/btc_map/lib/src/ui/map_style.dart; features/btc_map's asset test
// fails on a mismatch.
const LANGUAGES = [
  "ar",
  "bg",
  "cs",
  "de",
  "el",
  "en",
  "es",
  "fa",
  "fi",
  "fr",
  "hi",
  "it",
  "ko",
  "pt",
  "ru",
  "tr",
  "uk",
  "vi",
  "zh-Hans",
];

const DEFAULT_OUT = path.join(__dirname, "..", "assets", "map_styles");

function verifyPinnedInput(cjsPath) {
  const contents = fs.readFileSync(cjsPath);
  const digest = crypto.createHash("sha256").update(contents).digest("hex");
  if (digest !== BASEMAPS_SHA256) {
    console.error(
      `Refusing to generate: ${cjsPath}\n  sha256 ${digest}\n  expected ${BASEMAPS_SHA256}\n` +
        "Fetch @protomaps/basemaps 5.7.2 from the URL in this file's header.",
    );
    process.exit(1);
  }
  return digest;
}

function buildStyle(basemaps, flavor, language) {
  // `layers` and `namedFlavor` come from the pinned build, not from this repo:
  // no Bull style, font or sprite is invented here.
  return {
    version: 8,
    name: `Bull Bitcoin basemap (${flavor}, ${language})`,
    sources: {
      protomaps: {
        type: "vector",
        attribution: ATTRIBUTION,
        url: TILEJSON_URL,
      },
    },
    glyphs: GLYPHS_URL,
    sprite: `${SPRITE_BASE}/${flavor}`,
    layers: basemaps.layers("protomaps", basemaps.namedFlavor(flavor), {
      lang: language,
    }),
  };
}

function main() {
  const [, , cjsArg, outArg] = process.argv;
  if (!cjsArg) {
    console.error(
      "usage: node features/btc_map/tool/generate_map_styles.js <basemaps-5.7.2.cjs> [outDir]",
    );
    process.exit(2);
  }
  const cjsPath = path.resolve(cjsArg);
  const outDir = path.resolve(outArg ?? DEFAULT_OUT);

  const digest = verifyPinnedInput(cjsPath);
  console.log(`@protomaps/basemaps 5.7.2 CJS sha256 ${digest}`);

  const basemaps = require(cjsPath);
  if (
    typeof basemaps.layers !== "function" ||
    typeof basemaps.namedFlavor !== "function"
  ) {
    console.error(
      "Refusing to generate: the pinned build exports no layers()/namedFlavor().",
    );
    process.exit(1);
  }

  const written = [];
  for (const theme of THEMES) {
    const dir = path.join(outDir, theme);
    fs.mkdirSync(dir, { recursive: true });
    for (const language of LANGUAGES) {
      const style = buildStyle(basemaps, theme, language);
      const text = `${JSON.stringify(style)}\n`;
      const file = path.join(dir, `${language}.json`);
      fs.writeFileSync(file, text);
      written.push({
        file,
        bytes: Buffer.byteLength(text),
        layers: style.layers.length,
      });
    }
  }

  const expected = new Set(written.map((entry) => entry.file));
  for (const theme of THEMES) {
    for (const name of fs.readdirSync(path.join(outDir, theme))) {
      const file = path.join(outDir, theme, name);
      if (name.endsWith(".json") && !expected.has(file)) {
        console.warn(`stale, left in place: ${path.relative(outDir, file)}`);
      }
    }
  }

  const layerCounts = new Set(written.map((entry) => entry.layers));
  const total = written.reduce((sum, entry) => sum + entry.bytes, 0);
  for (const entry of written) {
    console.log(
      `${path.relative(outDir, entry.file).padEnd(16)} ${String(entry.layers).padStart(2)} layers ${String(entry.bytes).padStart(6)} B`,
    );
  }
  console.log(
    `${written.length} styles written (${layerCounts.size} distinct layer counts), ${total} B total`,
  );
}

main();
