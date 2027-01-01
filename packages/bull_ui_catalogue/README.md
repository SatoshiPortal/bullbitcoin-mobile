# bull_ui_catalogue

Dev-only [Widgetbook](https://pub.dev/packages/widgetbook)-powered catalogue for
the `bull_ui` design system.

This package is **not** part of the production app. The app must never depend on
it, so it is never compiled into the APK and has zero reproducible-build impact
(it lives alongside the app like melos tooling). It exists purely to browse and
review every `Bull*` component in isolation, in light and dark themes at
different text scales.

The wallet-home use case renders the `bull_ui` wallet-home page with fixed balances and controls for the loading and hidden-amount states. The catalogue consumes that page; `bull_ui` does not depend on Widgetbook.

## Why use-cases live here

`bull_ui` stays codegen-free and Widgetbook-free. Declare previews in this package and register them in `lib/catalogue_components.dart` as Widgetbook 4 stories. A static preview takes just a builder; one with controls registers the same typed args that its builder reads.

The `bull_ui` pages let the catalogue show the real Receive QR composition with fixture data, without loading the wallet feature.

For Ark payment entry, open **Ark → Ark pay** in the Atlas. Its destination and amount states use the same `SendPaymentPage` as Send; the catalogue only previews the underlying kit controls and the Ark payment animation.

Widgetbook's chrome uses the public dark `AppTheme`. The catalogue-local use-case themes in `lib/catalogue_theme.dart` remain independent: the Theme addon starts on Dark and can show a Light preview inside the dark chrome.

The catalogue temporarily copies the app's Bebas Neue and Golos Text fonts into `assets/fonts/` and declares them in its own pubspec. Each Flutter host currently bundles its own fonts. Keep the copies in sync with the app until `bull_ui` can supply the fonts to its hosts.

## Animation workshop

`lib/use_cases/animations.dart` holds the `[Animations]` folders, which mirror
`packages/bull_ui/lib/src/animations/` (Payment, Ark, Onboarding, Exchange,
RecoverBull). Each family has two use cases:

- **Live**: with `auto replay` (on by default), the real widget plays a whole
  run from its start, every step confirmed in turn, to the chosen `outcome`
  (success or fail), then starts over after `pause between loops`. Turn
  `auto replay` off to freeze any state set by the knobs (phase, steps,
  failure, pose...) and scrub it with the time slider. `reduced motion` shows
  the still pose.
- **Storyboard**: a scrollable grid of frozen key frames with their time and
  step. The vault storyboard lists the instants of the chosen flow and failure,
  taken from the vault timeline.

Frames and storyboards paint with the production painters through
`package:bull_ui/preview.dart`; no backend, sensor or haptic is involved.

## Run locally

```bash
make deps
make catalogue
```

## Publishing

The [developer documentation site](../../tools/docs_site/README.md#flutter-surfaces) builds the catalogue with `make catalogue-web` and publishes it alongside the Atlas. Under the site's `catalogue` path, the welcome page links to the sibling Atlas using `url_launcher`'s browser link. The standalone catalogue serves only Widgetbook and omits that link.
