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

Use `BullAmountHero` with an unsigned display magnitude and a `BullAmountSign`; the feature provides the unit, localized caption, and optional unit toggle. Use `BullAmountText` for read-only standalone amount values paired with the shared display-styled unit (`SATS`, `BTC`, `USD`). Use `BullTextLink` to open a value’s details and `BullCopyValue` for values whose only action is copy. `bullShortIdentifier` shortens the visible label without altering the copy or share payload.

Place `BullActionStack` in the page or sheet footer for one filled primary action followed by outlined alternatives. A payment status sets `primaryLast`, so its Details action stays at the very bottom while other actions come and go above it. Open `BullFeeSheet` through `BullBottomSheet.show`. For public identifiers, use `BullValueLink`, or `BullValueSheet.show` from a separate control such as a QR card. Use `BullNoteRow` for a note that can be copied or deleted, but not edited.

`BullIdentifierShare` anchors the native SharePlus sheet to the initiating view and returns a recoverable failure without logging or retaining the identifier. The value sheet takes callbacks so atlas scenes can render without invoking platform actions.

Use `BullPageShell.footer` or `footerActions` for a page and `BullSheetContent.footer` for a sheet. In a bounded embedded body, use `BullPinnedActions(child: scrollable, actions: …)`; use `BullPinnedActions.bar(actions: …)` in `BullScaffold.bottomNavigationBar` when the host already owns the body. Both share the page gutters and bottom spacing and keep actions above the keyboard and the system inset. Set `applyHorizontalPadding: false` when the host already provides the gutter.

`BullDetailsSkeleton` and `BullStatusSkeleton` own their scrolling content and pin inert button placeholders. Give them a bounded body, such as `BullPageShell(scrollable: false)`, with the same horizontal padding and safe area as the resolved page.

## Import surface

Consumers import a single barrel:

```dart
import 'package:bull_ui/bull_ui.dart';
```

It re-exports a curated `show` list of `package:flutter/widgets.dart` layout/foundation
symbols plus every `Bull*` component and the theme. Internals live under `lib/src/`.

Feature screens shared by the app and dev viewers live with their feature, not in the kit.

## Pages

Each feature publishes new shared screens in `features/<dir>/pages/` through `package:<owner>_pages/<owner>_pages.dart`. The root shell and runtime features can use that library. Within `packages/`, only the dev-only Atlas and Widgetbook may use it; `bull_ui` must not import it even in tests.

### `Page` vs `View`

The UI is split into two layers across the package boundary:

- **`*Page` (`features/<dir>/pages/lib/src/`)** — the pure visual screen, without bloc, business state, use case, storage or navigation. Ephemeral widget state such as focus, scroll or reveal remains allowed. Keep one feature catalogue in `pages/` when it has `l10n.yaml`; `BullUiLocalizations` is for generic kit copy, not store-constrained feature vocabulary. Embedded sub-components keep their role suffix (`*Card`, `*Sheet`, `*Dialog`, `*Section`, `*Rows`, `*Editor`, `*Content`).
- **`*View` (`features/<feature>/lib/src/`, flat or in `views/`)** — the routed feature view (the MVVM *View* observing the bloc/cubit *ViewModel*): it maps feature state and classified failures to presentation data and states, owns `PopScope` and navigation, builds sealed or platform-specific widget slots, and mounts a `*Page`. Routers (`*_router.dart` / `*_routes.dart`) and flow shells sit alongside them in `lib/src/` with no `ui/` wrapper folder (`AGENTS.md` rule #14). Several `*View`s can mount the same `*Page` with different data and events (for example, `ChoosePinCodeView` and `ConfirmPinCodeView` both mount `PinEntryPage`).

The names are compound suffixes: Flutter's own `Page<T>` and `View` are unrelated.

Callers supply typed data, presentation states, callbacks and sealed or platform-specific widget slots. Generic components continue to accept localized labels from their callers. Business decisions, failure classification, services and navigation remain with the owning feature. A page never reads a locator, stream or repository.

Shared pages draw their fixed brand artwork from `BullBrandAssets`, so the app and atlas use the same package assets. Callers supply actions, not alternative images or copy for fixed marks.

The [visual-member boundary](../../test/architecture/feature_pages_boundary_test.dart) guards page members and prevents the former kit page tree and barrel from returning. Visual members import the kit through `bull_ui.dart`, never `app_theme.dart` or kit internals. `make atlas-web` verifies browser compilation of the atlas and the pages it mounts.

## Components

The public barrel groups components by role.

**Buttons** — `BullButton`, `BullViewerActionButton`.

**Inputs** — `BullCheckbox`, `BullSwitchField`, `BullFilterChip`, `BullInputText`, `BullTextFormField` (inside a `Form`, with a validator), `BullInputAction`, `BullSecretTextInput`, `BullDropdown`, `BullSelectorField`, `BullSelectableList` + `BullSelectableListItem`, `BullMnemonicKeyboard`, `BullPinPad`, `BullAmountInputFormatter`, `BullLowerCaseTextFormatter`, `BullKeyboardActions`.

Placeholders use italic muted ink, even when the field is disabled; hero amounts keep an upright muted placeholder aligned like entered digits. Entered and selected values keep their normal type. An explicitly supplied `hintStyle.fontStyle` can override italic, but not the muted ink. Choice fields show a down chevron in empty, filled and disabled states (muted when disabled). Amount-request and private-label fields open editors, not choices, and show no chevron. Boxed numeric suffixes use the uppercase muted hero unit face with capitals around 84% of the digits' height, never smaller than the caption role. The percent sign keeps the number's face. Units share the number's baseline and text scaling without changing the spoken value.

In a boxed text editor, the in-box label matches the active outline while editing, including errors, and returns to muted ink on blur. Disabled and read-only editors do not highlight their label; selectors and dropdowns retain their existing presentation.

**Controls** — `BullSegmented`, `BullSwitch`.

`BullFieldGroup` places related fields and tiles on one attached surface with 64 dp minimum rows and hairline dividers, without combining their semantics or hiding field focus and errors.

**Filters** — `BullFilterButton`, `BullFilterSheet`, `BullFilterGroup`: every list filter opens the same sheet, which applies live.

**Feedback** — `BullRefreshIndicator`, `BullShimmerBox`/`BullShimmerLine`,
`BullSnackBar`, `BullCountdown`, `BullFadingLinearProgress`,
`BullErrorState`, `BullGuidanceBlock` (decorative icon, heading and explanation).

Informational notes (`BullInfoCard` and `BullNotice`) start their text at the content edge without a decorative info icon. Keep glyphs that convey severity or belong to a named action.

**Layout** — `BullScrollableColumn`, `BullStackedPage`, `BullPullableBody`.

**Data display** — `BullValueLink`, `BullCopyValue`, `BullCopyField`, `BullBadge`, `BullInfoBar`,
`BullLabelChip`, `BullStatTile`, `BullText`, `BullOptionsTag`,
`BullInfoCard`, `BullAlertCard`, `BullBackupOptionCard`, `BullBorderedTile`,
`BullSettingsEntryItem`, `BullDetailsTable` + `BullDetailsTableItem`, `BullQrCode`, `BullInvoiceViewer`, `BullTransactionViewer`, and `BullConfirmationRow`.

**Overlays** — `BullBottomSheet`, `BullDialog`, `BullConfirmDialog`,
`BullPickerSheet`, `BullInstructionsSheet`, `BullDisclosureLink`, and `BullDisclosureSheet`. Use `BullSheetContent` inside `BullBottomSheet.show` for a close action, non-scrollable body content the kit can scroll, and an optional pinned footer. `BullSheetContent` already handles the keyboard inset, so leave `avoidKeyboard` off on the route.

**Chrome** — `BullScaffold`, `BullTopBar`, `BullPageShell`. For a shell-owned scroll body, `collapsingTitle` starts as a page heading and moves into the bar when fully scrolled out; do not combine it with a separate title or bar.

**Support** — `BullSupportButton` (`.big`, `.icon`, `.text`, `.tile`) and `BullSupportScope`, which the app places above its screens to supply the contact-support action. Without a scope the button renders disabled.

### Input fields

- Boxed fields share one geometry: a small, tracked uppercase label inside the box above the value when one is needed, at least 64 dp high, growing for multiline content, long labels and larger text. Focus uses a 2 dp text-coloured outline; errors use a 2 dp error outline and a message below. Disabled and read-only fields use a grey fill with at least 4.5:1 text contrast.
- Use `BullInputAction` for named icon actions such as Scan, visibility and search clear: a 24 dp glyph in a separate 48 × 48 dp target with a hairline divider. Use `BullFieldAction` for secondary text actions such as MAX and ADD, with a 48 dp target. A muted 20 dp chevron is an indicator, not a second button: the whole box opens the choices. Use `BullSelectorField` to open a caller-owned picker.
- Do not add Paste, Copy, pencil or clear controls to a text editor; Search’s clear action is the exception. Tap editable text to edit and use the system selection menu to paste. Place units just after the number at the same size and in muted ink; keep the number’s grouping separators.
- Use `BullValueLink` for public recognised or read-only values: one line, middle-truncated, with the full value in accessibility. Tap opens a sheet with the full value and Copy; a recognised payment destination is read-only and is replaced using Clear from that sheet. Long press copies the full value with localized feedback. Use `BullCopyField` for a read-only box, and never put a secret in a value link.
- Use a body-sized `BullAmountInput` for amount entry, or `BullAmountInput.quoted` when the caller owns the pricing and exact typed text. PIN, mnemonic grids and row-integrated selectors retain their own layouts.
- Dedicated amount steps keep the unboxed `BullAmountInput(hero: true)` layout.
- Use `BullSwitchField` for a named toggle among boxed form fields; retain switch rows in settings lists.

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
| `payment/` | Bitcoin, Lightning, Liquid, chain swaps |
| `ark/` | Ark, Ark exit |
| `onboarding/` | App setup, wallet setup, and the label placement both share |
| `exchange/` | Exchange order and its mark |
| `recoverbull/` | Tor connection and vault: widgets, vault timeline and scenes |

The scenes are parts of `payment_scenes.dart`, which chooses the scene for a network and keeps the drawing helpers several scenes use. To redraw a scene with the same states, change only its file and keep its function name and signature. A new network, new steps or a longer finale also touch the dispatch, the step labels, `payment_node_layout.dart` geometry or the timing in `bull_payment_animation.dart`. The library shares one reduced-motion flag and the setup caches, so a scene is not a pure function.

To see every state of a scene without a backend, open the `[Animations]` folders of `bull_ui_catalogue`: they play the real widgets, freeze any instant and lay out key frames. They paint through `package:bull_ui/preview.dart`, a library for catalogues and tests only that is not exported by `bull_ui.dart`.

When changing a setup finale, keep the ticker and frozen frames on the shared `setupSettled` rule. Check the live and scrubbed poses in `test/preview_test.dart` and include the relevant instants in the catalogue storyboard.
