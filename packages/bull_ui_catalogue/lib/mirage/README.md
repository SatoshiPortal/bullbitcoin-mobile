# Mirage views storybook

Dev-only prototype of the Mirage multi-view creation flow, approved as the reference for the activation of `features/views`. It is built only from `bull_ui` components and `AppTheme.themeData`, with fixed sample data and no product code. It is never compiled into the app.

## Run it

```sh
cd packages/bull_ui_catalogue
fvm flutter run -d chrome -t lib/mirage/main.dart
```

The left panel switches between three fixtures: no PIN and no view yet, one view protected by PIN `1111`, and two PINs in use (`1111` opens All wallets and Cold storage, `2222` opens Everyday). It also toggles dark mode.

## Product decisions

1. Entry: Settings › Wallet › Mirage, developer mode only, behind `BULL_MULTI_VIEW`.
2. With no view yet, Mirage lists every wallet; the default view holds them all.
3. Selection works per secret: every wallet of a seed is selected together (Bitcoin and Liquid); a different BIP39 passphrase is a different seed; a watch-only wallet is its own unit.
4. "Create view" appears once one unit is selected and asks a name and, optionally, a PIN.
5. A PIN on one view means a PIN on every view. Several views behind one PIN is the normal case, and turning the PIN on sets one PIN for every view, the default one included.
6. A different PIN per view is a secondary action. It allows a decoy, which is optional and never pushed.
7. Mirage lists the views the entered PIN opens, or every view without a PIN. A single opened view is always listed and manageable, so a session opened by one PIN looks like a one-view installation.
8. A wallet created or imported later goes to the view in use.
9. A PIN already used by another view is accepted silently and the views share it from then on; nothing is refused or revealed.
10. The failed-attempt counter keeps its current rule: it resets only when the entered PIN matches every credential. A PIN that opens only some views never refills the guessing budget, otherwise its holder could interleave guesses at another PIN without cooldown. With the build gate open, the unlock screen shows no count.
11. Once any PIN exists, every PIN proposed in a session (new view with a PIN, "Use a different PIN", PIN change) spends one attempt of the same budget and is refused during a cooldown, whether or not it matches. Otherwise setting a view's PIN, locking and unlocking would test PINs for free.
12. In Mirage-enabled builds a PIN cannot be removed, so protection stays all or none.
13. With more than one view, background notifications are off while the app is locked.

## Acceptance criteria

1. Mirage is reachable only in developer mode and behind `BULL_MULTI_VIEW`, for the Settings entry and the route.
2. Selecting a wallet selects every wallet of its seed; passphrase seeds and watch-only wallets are separate units; the summary counts wallets and seeds.
3. Turning on the first PIN protects every view in one atomic operation; cancelling at any step leaves everything unchanged.
4. A new view inherits the PIN of the view in use by default; "Use a different PIN" asks one PIN for it, and the PIN of the existing views first when none exists yet.
5. A PIN cannot be set while a seed it would protect lacks a tested backup; the screen lists only those seeds.
6. After unlocking, home, the switcher, Mirage and Settings show only the views that PIN opened; with one opened view they are identical to a one-view installation holding the same wallets.
7. The switcher appears only when the PIN opened two or more views.
8. Every control has a translated name, a 48 dp target and exposed checked or selected state; each wallet row is one actionable control.

## Work required in `packages/secrets` before the gate opens

- Create a view with its wallets and its PIN (the source's, an existing one or a new one) in one transaction; today `ViewAdministration.create` makes an unprotected view and `setCredential` protects only the view in use.
- Set the first PIN on every view in one transaction, with the tested-backup check over every seed it protects.
- Make a reused PIN join the existing credential row, so a later rotation cannot split the views silently, and retire `dissociateView`, which clones a verifier.
- Charge every proposed PIN to the shared attempt budget under the write lock (decision 11), and refuse PIN removal in Mirage-enabled builds (decision 12).
- Keep the counter rule (decision 10) and drop the count from the unlock screen when the build gate is open.
- Pass the selected wallets through `features/views` (`secrets_views_port.dart` sends only the name).
- Suppress background notifications while locked when more than one view exists (decision 13), including Ark's background path, before the activation.

Before a release, beyond developer mode: split by view, or disable, the Exchange account, BIP-329 label export, swaps, Payjoin, RecoverBull and Silent Payments, which are installation-wide today.

## Inputs

Reviewed by GPT-6.2 Astra, Claude Fable 5.2 and Kimi K3.1 Pro (read-only reviews of the prototype and of `packages/secrets` at `3374859a8`), and compared with the decoy and multi-PIN flows of Coldcard, Ledger, OneKey, Trezor, BitBox02, Jade, Keystone, BlueWallet, Nunchuk, Edge, Cake Wallet and the Blockstream app (vendor documentation read on 2026-11-30).
