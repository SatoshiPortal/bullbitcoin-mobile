# tools/

Developer scripts for this repo. Run Dart and Flutter through `fvm` (see `AGENTS.md`).
Each script is documented in its own section below.

## Local regtest

Run `make regtest-up` for the image-only Bitcoin, Liquid and Boltz stack. See the [local regtest guide](regtest/README.md) for ports, engine selection, funding and Android build settings.

## Workspace dependency docs

Run `make workspace-graph` to regenerate [WORKSPACE.md](../WORKSPACE.md) and [DEPENDENCIES.md](../DEPENDENCIES.md) from the Dart and Rust manifests. `make workspace-graph-check` compares both outputs without rewriting either file. Resolve the workspace with `make deps` first.

## arb.dart — manage the `.arb` localization files

ARB files are easy to corrupt by hand. This tool
reads them with a JSON parser and mutates them with surgical line edits, so every
other key stays byte-for-byte unchanged and JSON never breaks. It refuses to edit
a file that doesn't match the expected 2-space-per-top-level-key layout.

```
fvm dart tools/arb.dart <command> [--catalog MEMBER_DIR]
```

From the workspace root, commands default to `localization/app_*.arb`. Use
`--catalog` to read the member's `l10n.yaml` and select its ARB directory and
English template. These commands export missing German messages from `receive`
and preview applying the reviewed translations.

```sh
fvm dart tools/arb.dart missing-detail de --catalog features/receive/pages
fvm dart tools/arb.dart fill de --catalog features/receive/pages --translations-file /path/to/reviewed-de.json --dry-run
```

The `dead` command searches the app's source tree and is available for the root
catalog only. `make translations` writes a separate `untranslated-messages.txt`
report for each catalog. These files hold JSON keyed by locale and reflect the
generator's language fallback rules. For a variant such as `hi_Latn`,
`missing-detail` lists keys absent from that ARB file, while the Flutter report
also accounts for values inherited from `hi`.

Read:

| Command | What it does |
| --- | --- |
| `get KEY [--locale L]` | Print the description and the value across locales |
| `check KEY` | Which locales have KEY, which are missing it |
| `missing [--locale L] [--list]` | Keys in the `en` template absent from a locale |
| `orphans [--locale L] [--list]` | Keys in a locale absent from the template (unreachable — gen-l10n only reads template keys) |
| `missing-detail LOCALE` | JSON `{key: {en, description, placeholders}}` for every key missing in LOCALE — feed to a translator, then to `fill` |
| `audit-identical [--locale L] [--list]` | Values byte-identical to the `en` template — a likely untranslated/copy-pasted string (brand names, acronyms, or shared official document names are expected false positives) |
| `audit-placeholders [--locale L] [--list]` | Values whose top-level `{placeholder}` tokens don't match the `en` template's — a near-certain bug, since a missing placeholder silently drops data at render time |
| `dead [--list]` | Template keys with no apparent reference in `lib/` or `test/` (heuristic) |
| `validate` | Parse every file and confirm the layout invariant |

Write (other keys left untouched):

| Command | What it does |
| --- | --- |
| `add KEY --translations '{"en":"...","fr":"..."}' [--description ...] [--placeholders '{"count":{"type":"int"}}']` | Add a new key. `en` is required; the template also gets the metadata block |
| `set KEY LOCALE VALUE` | Set or update one locale's value (KEY must already be in the template) |
| `fill LOCALE --translations-file PATH [--overwrite]` | Bulk-add/update many key/value translations for one locale in a single pass (PATH is `{"key":"value",...}`, typically produced by translating the output of `missing-detail`). Existing keys are left untouched unless `--overwrite` |
| `set-meta KEY [--description ...] [--placeholders '{...}']` | Update an existing key's template metadata in place, without touching translations |
| `rename OLD NEW` | Rename a key across every locale in place, preserving values + metadata |
| `delete KEY [KEY...]` | Remove keys and their `@KEY` metadata from every file (all-or-nothing: aborts if any key is unknown) |

Unknown options are rejected rather than ignored, so a typo fails loudly — and
an option that isn't valid for the specific command (e.g. `get KEY --description
x`) is rejected too, not silently dropped. To pass a value that begins with `--`
(e.g. `set KEY LOCALE -- --dash`), put it after a bare `--`. Add `--dry-run` to
any write command to see which files *would* change without touching disk.

The tool relies on one layout invariant: every top-level key sits on its own
line indented by exactly two spaces, in the same order as the parsed JSON, with
the closing `}` on its own column-0 line. This is what `make translations`
currently produces. If `validate` starts failing repo-wide after a Flutter /
`gen-l10n` / formatter bump, that output shape changed — update `_topKeyLine`
and `_assertInvariant` in `arb.dart` to match, don't hand-patch the files.

After any write command (`add`, `set`, `set-meta`, `rename`, `delete`), run
`make translations` to regenerate the Dart localizations — each changes either
the key set or a generated string. Run `fvm dart tools/arb.dart help` for the
full reference.

The store-vocabulary overrides live in
`packages/novlang/lib/l10n/novlang_<lang>.arb` and are validated by
`cd packages/novlang && fvm flutter test` (manifest keys, the 27 languages,
placeholders, no word the store forbids). `tools/novlang_bridge.dart` generates
the override classes from the manifest; `make translations` runs it, or run
`fvm dart tools/novlang_bridge.dart` after `gen-l10n` (use `dart <file>`, not
`dart run`, which would build the app's native hooks).

## Launcher icons

Run `make app-icons` from the repository root to regenerate the configured Android and iOS launcher icons. Configuration remains in the root `pubspec.yaml`, and asset and output paths remain relative to the app root. `make app-icons ICON_ARGS=--help` prints the upstream CLI help. `make app-icons-check` resolves the tool lockfile, analyzes the tool and checks CLI loading without regenerating assets.

The generator is isolated in `tools/app_icons` because its `cli_util ^0.4.1` conflicts with Melos 8. Its exact version and independent lockfile preserve reproducibility without overriding either tool's constraints; it is not a workspace member or an app dependency.

## Typography roles

`make typography-check` rejects Material typography slot reads and the legacy `font` / `bullText` accessors in production Dart sources under `lib/`, `features/` and `packages/`. It parses Dart syntax, so multiline accesses and aliases cannot bypass the slot check; comments and strings do not trigger it. This is a syntax policy, not type resolution: any property with a Material slot name is rejected, including a similarly named non-UI property. Whole-theme reads through `TextTheme.of` are also rejected. Theme construction and `BullTypography.toTextTheme()` remain the Material integration boundary. Tests and generated outputs are excluded.

The same tool contains the deterministic migration: `fvm dart tools/typography_roles.dart --write packages/bull_ui/lib` followed by `fvm dart tools/typography_roles.dart --write lib features packages/bull_ui_catalogue`. It derives all fifteen slot mappings from `BullTypography.toTextTheme()`, preserves weight overrides, adds the typography import and removes null-aware access on the non-null roles. It recognizes direct theme reads and local theme/style aliases; unknown receivers fail rather than guessing. Run `fvm dart fix --apply`, format changed files, and inspect the diff afterward. Normalize the theme first: the resolved projection test must pass before treating this migration as visually neutral.

## UI consistency ratchet

`make bull-ui-check` runs `tools/ui_consistency_gate.dart` over production Dart sources under `lib/`, `packages/*/lib/`, `features/*/lib/`, and `features/*/pages/lib/` (excluding generated files and `build/`, `.dart_tool/`, `generated/`, `vendor/`, `target/` relative directories). Visual feature members import the kit through its public `bull_ui.dart` barrel; feature pages have no source tree or barrel in the kit.

Rules enforced per `(rule, relativePath)`:

- `bull-ui-src-import`: importing or exporting `package:bull_ui/src/...` (including resolved relative and conditional URIs) outside `bull_ui` internals and barrels.
- `app-theme-import`: importing or exporting `package:bull_ui/app_theme.dart` outside root `lib/` and allowed `bull_ui` theme/transition files.
- `app-colors-access`: reading `.appColors` or `AppColors.<member>` outside allowed `bull_ui` theme/transition files (root `lib/` is not exempt).
- `raw-overlay`: calling `showDialog` or `showSnackBar` outside `bull_ui` overlays/feedback (prefix-aware; ignores unrelated method receivers like `controller.showDialog()` and local homonyms).
- `legacy-bull-button`: calling `BullButton.big` or `BullButton.small` (including prefixed calls) outside `bull_button.dart`.
- `raw-text-form-field`: constructing `TextFormField` (including prefixed calls) outside `bull_ui` inputs.

`tools/ui_consistency_baseline.tsv` acts as a **ceiling**: increases and unknown keys fail, while decreases print the exact TSV line to lower (or remove) without failing so parallel PRs do not conflict. Lowering the affected rows is still expected in the PR that reduces debt.

To lower the baseline after paying down debt, run `fvm dart tools/ui_consistency_gate.dart --print-actual` and update the affected rows in `tools/ui_consistency_baseline.tsv` (removing rows that reach 0). When moving or renaming a file that carries baseline debt, update its path in `tools/ui_consistency_baseline.tsv` in the same PR; `--compare-ref` accepts a renamed key when the old key disappears with an equal or larger allowance.

In CI on pull requests targeting `develop`, `make bull-ui-check UI_GATE_ARGS="--compare-ref <merge-base>"` compares `tools/ui_consistency_baseline.tsv` against the PR merge base via `git show` and fails on any new key or any increased allowance (skipping with a notice if the TSV does not exist at `<merge-base>`). On push and manual runs, `--compare-ref` is skipped with a log notice. Stacked PRs not targeting `develop` do not trigger the PR compare job and rely on the target PR's check once retargeted to `develop`.
