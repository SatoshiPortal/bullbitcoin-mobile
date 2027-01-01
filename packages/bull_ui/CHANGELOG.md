# Changelog

## Unreleased

- Give every boxed input one geometry through a shared frame: the label sits inside the box in muted small capitals above the value, the box is at least 64 dp high, and icon actions (`BullInputAction`: scan, show / hide, search clear) take a separate 48 dp compartment behind a hairline divider. `BullInputText`, `BullTextFormField`, `BullSecretTextInput`, `BullDropdown`, `BullCopyField`, the payment destination input and the transfer pair card follow it; the unit follows the number at the same size in muted ink.
- Add `BullValueLink` for public values that are displayed rather than typed: one line truncated in the middle, a tap opens a sheet with the full value and its actions, a long press copies it. `BullCopyValue` builds on it, so a tap no longer copies directly.
- Replace a recognised payment destination by choosing Clear from its value sheet, then entering or scanning a new destination.
- Add `BullSelectorField`, a boxed field that opens a caller-owned picker.
- Add `BullSwitchField`, a named switch for forms among boxed fields; settings lists keep their existing rows.
- Remove `BullPasteInput`, `BullLabeledTextInput`, `LabeledInputFrame`, `BullIdentifierSheet` and `BullNoteSheet`: text editors no longer carry paste, copy, pencil or clear controls (search keeps clear), identifiers open through `BullValueLink` or `BullValueSheet.show`, and notes are edited inline.
- Remove `BullAddressText` and `BullCopyAction`: a copyable value is `BullCopyValue`, red and underlined, copied by a tap; `small` draws it at caption size.
- Remove unused widgets: `BullActionBar`, `BullActionBarItem`, `BullActionButtons`, `BullConfirmationHeader`, `BullLanguagePicker`, `BullOnchainSendInfoSection`, `BullOnchainSendLabels`, `BullPaymentPreparationView`, `BullPaymentViewSwitch`, `BullPaymentViews`, `BullPriceCard`, `BullReferenceNotice`, `BullStepBar`, `BullSwipeAction`, `BullSyncButton`, `BullTabMenuVerticalButton`, `BullToolButton`, `BullTransactionDetailsPage`, `BullTransactionDirectionBadge`, `BullTransactionListItem`, `BullTransactionListItemData` and `BullTransactionStatusRow`, none of them referenced outside the kit. `BullActionBarSurface`, taken from the deleted `bull_action_bar.dart`, stays exported.
- `BullScreenPrivacyGate` takes `protectionGranted`, the capture permission as it stands when the gate is built, and `protectionChanges`, its live updates, so a secret is hidden when the OS protection is revoked after the gate allowed it — even when the revocation settles before the gate is first built — and a later confirmed permission draws it again. `protectionGranted` is required: the feed is a broadcast stream, so it cannot supply what settled before the gate listened.
- Add `BullKeyboardActions.onDone`, run when Done on the iOS accessory bar is tapped, so a form can apply its value there: the iOS number pad has no check key.
- Add `BullInputText.suffixStyle`, so a large amount can show its unit smaller and muted.
- Add `BullDropdown.trailing`, a detail such as a wallet balance drawn between the label and the chevron of the closed field, and `BullAmountInput.showUnit`: false hides the unit after a compact amount and aligns the number to the end, for a list that shows the unit once in its header.
- Outline the `BullDropdown` field in `border`, so it stays readable on a `surface` card; the error outline is unchanged.
- Restyle `BullPinPad` as medium-weight digits in rounded keys outlined in `text` across the full width, with no fill or keypad panel; scramble and backspace are bare icons in the bottom corners. A held digit key fills like a phone's passcode keys, scrambled or not; a reshuffle rebuilds the keys so the fill vanishes at once instead of fading over another digit. Every tap gives a light selection-click vibration. `BullKeyCap` gains `borderColor`, `pressedColor` and `BullKeyGlyph` a `weight`; the mnemonic keyboard is unchanged.
- Add `BullPinDots`, the typed PIN as one small dot per digit in a box outlined in `text`, with a show/hide eye and an optional hint under it; it never suggests a PIN length, and the digits never reach the semantics tree.
- Size `BullShortcutBar` from `BullShortcutBar.minHeight` (72). `BullShortcutBar.heightOf(context)` keeps the icon and label centred in it and grows the bar when a large text scale needs more room, so the label is never clipped. Replaces the `BullShortcutBar.height` constant.
- Drop the background tint behind the selected row of the Bull menu (`BullDropdown`, `BullPickerMenu`, `BullPickerChip`): the selection now reads from its bold `primary` text alone.
- Rebuild `BullDropdown` on one Bull menu and open every inline picker (`BullPickerMenu`, `BullPickerChip`) on the same one: a flat `surface` panel with a hairline `primary` outline and the `input` corner, anchored right under its trigger, the selected row tinted and in bold, read from the palette so light and dark mode both fit. `BullDropdown` now takes `BullPickerItem`s (with an optional `leading`) and a `String` hint, fires `onChanged` only on a pick (a null-valued item is a pick), and is disabled by a null `onChanged`; `BullPickerChip` reads in `primary` with a chevron. `DropdownMenuItem` is no longer re-exported.
- Rework the shortcuts: `BullShortcut` is a round icon disc over a bold label with no box, and `BullShortcutBar` draws a strip of them as one card, hairline dividers between cells, icon over label with no disc, white on the light palette and black on the dark one, to straddle the bottom edge of a hero. `BullShortcutGrid` wraps free discs four to a row for the More sheet and the editor.
- Size the text of `BullShortcut`, `BullBadge`, `BullLabelChip`, `BullStatTile`, `BullBitcoinAmountInput` and `LabeledInputFrame` from `BullTypography` roles instead of typed-in sizes; the former 600 weight, which Golos Text does not ship, becomes 700. These components now need `BullTypography` in `ThemeData.extensions`.
- Add `BullTypography.brandFamily` (Bebas Neue) for the brand wordmark headings, replacing the app's `AppFonts.textTitleTheme`.
- Add `BullTypography.toTextTheme()`, which projects the type scale onto the 15 Material `TextTheme` slots so widgets reading `Theme.of(context).textTheme` follow the same roles, and expose the family as `BullTypography.fontFamily`.
- Restyle `BullSwitch` so its state reads at a glance: off is a hollow track ringed in `outline` around a grey thumb with a cross, on a `primary` track around a white thumb with a check. `BullSwitch.themeData` is the app's `switchTheme` too, so every Material `Switch` matches.
- Redesign `BullMnemonicKeyboard` as a full panel taking 35% of the screen or window height, suggestions and bottom inset included: a suggestion strip (best word in the middle, in bold), national letter rows given by the owner with backspace closing the third row, and a bottom row of language, accent page, scramble and enter keys sharing one function-key look. A disabled letter keeps its fill and shows a muted glyph. Accented letters come from a second page or a long press on their base letter; the language key opens a list of wordlists above it. Other scripts keep a scrolling grid with backspace in a column of their own. `BullKeyCap` takes an optional fill; the PIN pad keeps its look.
- Remove `BullDialPad`: the PIN screens, its only users, now use `BullPinPad`.
- Add `BullPinPad`, a digit keypad for PIN entry with the mnemonic keyboard's keys and sizing. Its bottom-left key toggles a scrambled layout, off by default and never persisted, reshuffled after every tap with `BullKeyScramble` (`Random.secure()`, at most two digits left in place). Keys never splash nor fade.
- Size the keys of `BullMnemonicKeyboard` from the space it is given (`BullKeypadGrid`): they grow with the width up to a desktop cap, follow a height budget in a short landscape window, and never shrink below a usable tap target.
- Move the recovery-phrase keyboard from the mnemonic import feature into the kit as `BullMnemonicKeyboard`, unchanged: the letters stay off the platform IME and the semantics tree, and while shuffled a key neither splashes nor fades.
- Add `BullSecretTextInput`, a labelled field for a secret typed on the system keyboard (a BIP39 passphrase): requests no IME suggestions, personalised learning or smart punctuation and disables Flutter platform autofill. The value is obscured behind a show/hide toggle, with no selection or copy, and excluded from the Flutter semantics tree. The system keyboard still receives typed text; native iOS autofill and VoiceOver behaviour require device verification.
- **Foundation tokens now follow the design system / official theme.** `BullTheme`
  is the full 1:1 `AppColors` mirror (all ~40 fields, official names); `BullRadius`
  adopts the design scale (`0/4/8/12/16/28/32/999`) and `BullSpacing` the design
  scale (`0/4/8/12/16/24/32/48/64`); `BullTextStyles` is **removed** — type comes
  from the Material `TextTheme` (`AppFonts`). All `Bull*` components were remapped
  (`context.bull.red→primary`, `btc→onTertiary`, `muted→textMuted`,
  `card→cardBackground`, radius/spacing → new scales). Tokens are fixed (not
  screen-scaled); responsiveness is a layout concern.

- Expand `BullTheme` with `secondary`, `onSecondary`, `secondaryFixedDim`,
  `border`, `onSurface`, `onSurfaceVariant` and `scrim` (plus `copyWith`/`lerp`
  and the app-side `_bullThemeFrom` builder), sourced from `AppColors`.
- Duplicate the dependency-clean set of `lib/core/widgets/**` as `Bull*`
  copies: `BullInputText`, `BullPasteInput`, `BullDropdown`,
  `BullSelectableList`, `BullDialPad`, `BullAmountInputFormatter`,
  `BullLowerCaseTextFormatter`, `BullCountdown`, `BullFadingLinearProgress`,
  `BullScrollableColumn`, `BullStackedPage`, `BullPullableBody`,
  `BullOptionsTag`, `BullInfoCard`, `BullBackupOptionCard`,
  `BullBorderedTile`, `BullSettingsEntryItem`,
  `BullViewerActionButton`. See the README
  "Components" / "Not yet migrated" tables.
- Duplicate the remaining dependency-clean widgets: `BullDetailsTable` +
  `BullDetailsTableItem` (`DetailsTable` / `DetailsTableItem`),
  `BullPickerSheet` (`BBPickerSheet`) and `BullInstructionsSheet`
  (`InstructionsBottomSheet`). No new `BullTheme` fields were required — they
  reuse the existing `surface`, `border`, `onSurface`, `red` and `text` colours.
- Widget tests for `BullDropdown`, `BullCountdown` and `BullDialPad`.

## 0.0.1

- Seed the `bull_ui` design-system package: `BullTheme` (`ThemeExtension`),
  `BullRadius`/`BullSpacing`/`BullTextStyles`/`BullIcon` tokens, and the first
  set of `Bull*` components for the Coins view (issue #760).
