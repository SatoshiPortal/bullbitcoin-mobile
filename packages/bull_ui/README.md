# bull_ui

The Bull Bitcoin design system publishes reusable Flutter components through `package:bull_ui/bull_ui.dart`. Shared component names use the `Bull*` prefix. App features supply localized copy, assets and callbacks and compose the components into their own screens.

## Theme injection

`package:bull_ui/app_theme.dart` builds the app's light and dark `ThemeData` from `AppColors`. It registers the matching `BullTheme` and the other design tokens through `bullUiExtensions`. The components remain brightness-agnostic: they read the extensions on the active theme. `BullKeypadColors` supplies separate light and dark presets so each glyph-on-key and key-on-panel pair has the same contrast in both themes.
Components read colours through `context.bull` (e.g. `context.bull.primary`). `BullTheme` is a
**1:1 mirror of `AppColors`** — same field names — so `AppTheme` wires every field through
without translation. Derived fills use `tokenColor.withValues(alpha: …)` so they adapt to both
light and dark automatically.

## Foundation tokens

Brightness-invariant tokens are static consts, from the design system:

- **`BullShapes`** — corner radius per role (`context.bullShapes.card`); Bull's values live in `BullShapes.standard`, and an app passes others with `bullUiExtensions(shapes: …)`.
- **`BullSpacing`** — `zero·xxs·xs·sm·md·lg·xl·xxl·xxxl` = `0·4·8·12·16·24·32·48·64`.
- **`BullTypography`** — text style per role (`display·headline·title·subtitle·body·label·caption`), read with `context.bullType.body` or `BullText(role: .body)`; Bull's values live in `BullTypography.standard`, nothing below 12; an app passes another family with `bullUiExtensions(typography: BullTypography.standard.withFamily(…))`, keeping the scale. A caller may change a role's weight or colour, never its size. Older components still read the Material `TextTheme`.
- **`BullKeypadColors`** — keypad panel, key and glyph colours per role (`context.bullKeypad.key`), in `BullKeypadColors.light` and `.dark`.
- **Icons** via `BullIcon(BullIcons.…)`.

`BullPaymentAnimation` uses `sensors_plus` for decorative accelerometer roll on Android and iOS. It does not require motion data to render, and it does not open the sensor stream when motion is reduced or the route is inactive. Payment features own the actual status and supply localized text to `BullPaymentTransition`.

**Tokens are fixed — never scaled by screen size.** Responsiveness is a *layout* concern
(breakpoints, `LayoutBuilder`, max-width wrappers, adaptive columns), not a token concern; text
already honours the user's `MediaQuery.textScaler`. The catalogue (`packages/bull_ui_catalogue`)
has a `Foundation/` section showcasing colours, radius, spacing and the text scale.

Fonts (Golos Text, Bebas Neue) are declared at the app root and resolve by family name
across the workspace — `bull_ui` references them by name and does not re-ship the `.ttf`s.

## Action buttons

Use `BullButton.primary` for the single action that confirms or advances a screen (including deletion), and `BullButton.secondary` for alternatives, cancel actions and symmetric choices. Both resolve fill and foreground from the injected theme (`primary`/`onPrimary` and `secondary`/`onSecondary`); ordinary buttons never use fixed tokens or error colors. A screen may have no primary action.

Pass `onPressed: null` to disable a role button. `size: BullButtonSize.small` and `compact: true` affect layout, and retain a minimum 48 dp target when the parent permits it. Use `BullInlineIconButton` with a translated tooltip for icon-only actions. In a pair, use icons on both buttons or neither.

`BullAdvancedOptionsLink` is reserved for advanced options: an underlined primary-colored label with a minimum 48 dp target. Labels and tooltips come translated from the consumer.

The `onPressed` getter remains non-null for existing consumers; use `disabled` to inspect availability.

### Transaction details and status

Use `BullAmountHero` with an unsigned display magnitude and a `BullAmountSign`; the feature provides the unit, localized caption, and optional unit toggle. Use `BullTextLink` to open a value’s details and `BullCopyValue` for values whose only action is copy. `bullShortIdentifier` shortens the visible label without altering the copy or share payload.

Place `BullActionStack` in the page or sheet footer for one filled primary action followed by outlined alternatives. Open `BullIdentifierSheet`, `BullFeeSheet`, and `BullNoteSheet` through `BullBottomSheet.show`. Use `BullNoteRow` for a note that can be copied or deleted, but not edited.

`BullIdentifierShare` anchors the native SharePlus sheet to the initiating view and returns a recoverable failure without logging or retaining the identifier. `BullIdentifierSheet` itself still takes callbacks so atlas scenes can render without invoking platform actions.

`BullDetailsSkeleton` and `BullStatusSkeleton` own their scrolling content and pin inert button placeholders. Give them a bounded body, such as `BullPageShell(scrollable: false)`, with the same horizontal padding and safe area as the resolved page.

## Import surface

Consumers import a single barrel:

```dart
import 'package:bull_ui/bull_ui.dart';
```

It re-exports a curated `show` list of `package:flutter/widgets.dart` layout/foundation
symbols plus every `Bull*` component and the theme. Internals live under `lib/src/`.

The screens the app and the dev atlas share are a second library, `package:bull_ui/pages.dart`; see [Pages](#pages).

## Pages

`package:bull_ui/pages.dart` publishes the presentational `*Page` widgets that the app and the dev atlas (`packages/atlas`) render from the same source.

### `Page` vs `View`

The UI is split into two layers across the package boundary:

- **`*Page` (`packages/bull_ui/lib/pages/`)** — the pure visual screen. Shared pages own their localized copy through `bull_ui` localizations and format raw presentation values through `primitives`, with no bloc, business state, use case, storage or navigation. Ephemeral local widget state (focus, scroll, reveal toggles — see `ReceiveQrPage`, `SettingsSearchPage`) remains allowed inside a `StatefulWidget` per `AGENTS.md` rule #5. Embedded sub-components exported by `pages.dart` keep their role suffix (`*Card`, `*Sheet`, `*Dialog`, `*Section`, `*Rows`, `*Editor`, `*Content`) rather than `*Page`.
- **`*View` (`features/<feature>/lib/src/`, grouped in `views/` once two or more exist)** — the routed feature view (the MVVM *View* observing the bloc/cubit *ViewModel*): it maps feature state and classified failures to presentation data and states, owns `PopScope` and navigation, builds sealed or platform-specific widget slots, and mounts a `*Page`. Routers (`*_router.dart` / `*_routes.dart`) and flow shells sit alongside them in `lib/src/` with no `ui/` wrapper folder (`AGENTS.md` rule #14). Several `*View`s can mount the same `*Page` with different data and events (for example, `ChoosePinCodeView` and `ConfirmPinCodeView` both mount `PinEntryPage`).

Note the SDK overlap: Flutter also defines `abstract class Page<T>` (used by GoRouter's `NoTransitionPage`) and `class View extends StatefulWidget` (`package:flutter/widgets.dart`), so this rule applies to compound suffixes (`*Page` in `bull_ui/pages.dart`, `*View` in `features/`) while keeping `View` aligned with Flutter's MVVM vocabulary.

Callers supply typed data, presentation states, callbacks and sealed or platform-specific widget slots. Generic components continue to accept localized labels from their callers. Business decisions, failure classification, services and navigation remain with the owning feature. A page never reads a locator, stream or repository.

Shared pages draw their fixed brand artwork from `BullBrandAssets`, so the app and atlas use the same package assets. Callers supply actions, not alternative images or copy for fixed marks.

Everything under `lib/pages/` must compile for the browser, because the atlas renders these pages in a web build. `test/pages/dependencies_test.dart` restricts the packages a page may import, and CI runs `make atlas-web`, which compiles the atlas and therefore this whole directory for the web: that build is the check that proves portability, and the import guard is the fast local approximation. Add a page here only when the atlas has a frame for it; otherwise keep the view with its feature.

## Components

The public barrel groups components by role.

**Buttons** — `BullButton`, `BullViewerActionButton`.

**Inputs** — `BullCheckbox`, `BullFilterChip`, `BullInputText`,
`BullTextFormField` (inside a `Form`, with a validator and a caption that names
the field), `BullLabeledTextInput`, `BullSecretTextInput`, `BullPasteInput`, `BullDropdown`,
`BullSelectableList` + `BullSelectableListItem`, `BullMnemonicKeyboard`, `BullPinPad`,
`BullAmountInputFormatter`, `BullLowerCaseTextFormatter`, `BullKeyboardActions`.

**Controls** — `BullSegmented`, `BullSwitch`.

**Feedback** — `BullRefreshIndicator`, `BullShimmerBox`/`BullShimmerLine`,
`BullSnackBar`, `BullCountdown`, `BullFadingLinearProgress`,
`BullErrorState`, `BullGuidanceBlock` (decorative icon, heading and explanation).

**Layout** — `BullScrollableColumn`, `BullStackedPage`, `BullPullableBody`.

**Data display** — `BullAddressText`, `BullBadge`, `BullInfoBar`,
`BullLabelChip`, `BullStatTile`, `BullText`, `BullOptionsTag`,
`BullInfoCard`, `BullAlertCard`, `BullBackupOptionCard`, `BullBorderedTile`,
`BullSettingsEntryItem`, `BullDetailsTable` + `BullDetailsTableItem`, `BullQrCode`, `BullInvoiceViewer`, `BullTransactionViewer`, and `BullConfirmationRow`.

**Overlays** — `BullBottomSheet`, `BullDialog`, `BullConfirmDialog`,
`BullPickerSheet`, `BullInstructionsSheet`, `BullDisclosureLink`, and `BullDisclosureSheet`. Use `BullSheetContent` inside `BullBottomSheet.show` for a close action, non-scrollable body content the kit can scroll, and an optional pinned footer. `BullSheetContent` already handles the keyboard inset, so leave `avoidKeyboard` off on the route.

**Chrome** — `BullScaffold`, `BullTopBar`, `BullSelectionActionBar`, `BullPageShell`. For a shell-owned scroll body, `collapsingTitle` starts as a page heading and moves into the bar when fully scrolled out; do not combine it with a separate title or bar.

**Support** — `BullSupportButton` (`.big`, `.icon`, `.text`, `.tile`) and `BullSupportScope`, which the app places above its screens to supply the contact-support action. Without a scope the button renders disabled.

### Setup scenes

Use `BullPaymentTransition` with `appSetup` or `walletSetup` and matching typed details in `BullPaymentProgress.setup`. The caller owns the observations, localized labels, rail steps and navigation. Setup displays a localized “Set up” heading and DATABASE or WALLET chip instead of the payment descriptor and technical status tag.

`BullAppSetupScene` takes ordered owner IDs, labels, phases and owner states `pending`, `inFlight`, `admitted` or `failed`; `BullSetupArchFailure` identifies a centre or crown failure. `BullWalletSetupScene` takes ordered account IDs, labels, accents and states `absent`, `creating`, `ready` or `failed`; its secret and backup states also represent failure. Admission origin and whether an account already existed remain caller-owned facts.

Use stable, unique, nonempty IDs. Duplicate or empty IDs trigger programmer assertions in debug and a degraded fault pose in release. Labels and the wallet setup success badge are positioned against scene geometry and frame brackets. Dense account lists remain within the frame.

The canvas is excluded from semantics. Supply a localized, actionable announcement through `status`; the rail announces its own step summary. Failure actions remain owned by the caller and can use the `bottom` slot.

On app setup success, the arch fills outward from the keystone, both pillars fill together and the pendulum settles, glows and stays white. If storage was already ready and no owner events arrived, the painter draws a decorative arch on success without changing the observed progress. Wallet setup retains its success badge. Each scene stops its ticker and calls `onDone` once. Reduced motion shows the final pose immediately. The caller controls any additional hold.

The animation palette is the same in light and dark themes.

### Animation sources

The animations live in `lib/src/animations/`, one file per scene:

| Folder | Scenes |
|---|---|
| `payment/` | Bitcoin, Lightning, Liquid, Boltz, Payjoin |
| `ark/` | Ark, Ark exit |
| `onboarding/` | App setup, wallet setup, and the label placement both share |
| `exchange/` | Exchange order and its mark |
| `recoverbull/` | Tor connection and vault: widgets, vault timeline and scenes |

The scenes are parts of `payment_scenes.dart`, which chooses the scene for a network and keeps the drawing helpers several scenes use. To redraw a scene with the same states, change only its file and keep its function name and signature. A new network, new steps or a longer finale also touch the dispatch, the step labels, `payment_node_layout.dart` geometry or the timing in `bull_payment_animation.dart`. The library shares one reduced-motion flag and the setup caches, so a scene is not a pure function.

To see every state of a scene without a backend, open the `[Animations]` folders of `bull_ui_catalogue`: they play the real widgets, freeze any instant and lay out key frames. They paint through `package:bull_ui/preview.dart`, a library for catalogues and tests only that is not exported by `bull_ui.dart`.

When changing a setup finale, keep the ticker and frozen frames on the shared `setupSettled` rule. Check the live and scrubbed poses in `test/preview_test.dart` and include the relevant instants in the catalogue storyboard.
