# bull_pages

Presentational app pages, shared by the wallet and its dev atlas.

A *page* is one screen as a pure widget: everything it draws is decided by its
constructor arguments. The owning feature keeps the bloc, the use cases, the
navigation and the localization, and builds the page from them. This is the same
split `bull_ui` already uses for its components, one level up: `bull_ui` owns
generic components, a feature owns its screen, and `bull_pages` owns the
arrangement of a whole screen that both the app and the atlas must render.

## Why it exists

The dev atlas (`packages/atlas`) wants to frame a screen in a phone on a
web build. An app feature package cannot compile to the browser: it reaches
drift, `sqlite3`, OS secure storage, the Rust bridge or a plugin with no web
implementation. A page that only knows `bull_ui`, the design tokens and the
copy strings it was handed compiles everywhere, so the atlas can render the
real widget instead of a drawing of it.

## Contract

1. **Bull UI, primitives and the SDK only.** The package may depend on
   `flutter`, `flutter_localizations`, `bull_ui`, `primitives`, `material_ui`
   and `cupertino_ui`; `test/dependencies_test.dart` fails on any other
   dependency and on any `dart:io`, `dart:ffi`, `dart:html` or `dart:mirrors`
   import, because those would break the web build the atlas publishes. Keep
   every page web-compilable.
2. **Resolved data in, never a feature entity or model.** A page receives plain
   values: `String`, `int`, `bool`, small records and page-owned `*Data` classes
   declared next to the page. It must not import a feature package, and it must
   not know a repository, a bloc, a `Result` or a failure type.
3. **Copy arrives as constructor parameters.** `bull_ui` owns only the generic
   words it needs (`Cancel`, `Retry`, …). Every product sentence — titles, step
   labels, warnings — is passed in already translated by the owning feature, so
   this package carries no `.arb` files and no `context.loc`.
4. **Callbacks go out, navigation stays outside.** A page exposes
   `VoidCallback`/`ValueChanged`/`Future`-returning callbacks; it never pushes a
   route, never opens a dialog it does not own and never reads a router.
5. **Caller-owned pieces arrive as Widget slots.** An amount, an address, a
   warning or an error is a `Widget` the caller builds from its own components.
   A page arranges them; it does not reimplement `bull_ui`.
6. **No visual or behavioural drift.** Moving a screen here is a pure move: the
   feature keeps building the same widget tree with the same copy. A change in
   appearance or behaviour is its own commit, reviewed as such.

## Accessibility — a hard rule for every page

Every page obeys the repository's `AGENTS.md` section *Accessibility — every
screen is drivable through its semantics tree*, and its widget test proves it:

- Every interactive element has a translated name (`tooltip:` on an icon
  button, visible text, or `Semantics(label:, button: true)`); never an
  icon-only tappable without a name.
- State is exposed, not only drawn: selected, checked, enabled, expanded come
  from the Material widget or from `Semantics(...)`. Screen and section titles
  carry `Semantics(header: true)`.
- Tap targets are at least 48×48 dp.
- No gesture-only action: a swipe, long press or drag has a named alternative.
- Sealed secret widgets exclude their content from the semantics tree.

The widget test for a page asserts the same things an agent driving the app
would rely on: `tester.ensureSemantics()`, then `find.byTooltip` /
`find.bySemanticsLabel` for each control, `matchesSemantics` for its state, and
`meetsGuideline(androidTapTargetGuideline)` +
`meetsGuideline(labeledTapTargetGuideline)` on the screen. A control that cannot
be found by name is a bug in the page, not in the test.

## Import surface

Consumers import a single barrel:

```dart
import 'package:bull_pages/bull_pages.dart';
```

Pages live under `lib/src/<area>/<noun>_view.dart`; the path carries the layer,
the file suffix carries the role. The barrel exports the pages only — no
internal helper, no token, no theme.

## Running the tests

```sh
fvm flutter test packages/bull_pages        # from the repository root
```

The package is a workspace member of the `melos` pub workspace, so it resolves
through the root `pubspec.lock` and is covered by `make unit-test`. The app
never lists it as a dependency of the business layers: only a feature's `ui/`
layer and the dev atlas render its pages.
