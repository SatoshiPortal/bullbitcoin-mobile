# Changelog

All notable changes to Bull Bitcoin Mobile will be documented in this file.

---

## [27.01.0] - Unreleased

This major release succeeds `6.16.1` and moves to calendar versioning (`27.01.0`, `YY.MM.patch`). It introduces a full interface redesign, rebuilt wallet sync, swap and secret-management engines, background sync with payment notifications, expanded coin control, and major security and privacy hardening.

### Before You Update

> ⚠️ **Android: installs still on the old secure storage must be restored by hand.** This applies only if your Android install still holds wallets in the legacy secure storage (pre-v5 "BULL" `0.1.0`–`0.4.4`; `5.0.0`–`6.5.x`; or `6.8`–`6.16.1` installs that never moved off the old storage).
>
> 1. **Before updating (every Android user, since the app cannot tell you in advance)**: write down every recovery phrase and any passphrase. For wallets created before v5, the legacy recovery screen in `6.13.0`–`6.16.1` is the last place that shows passphrases.
> 2. **If your installation uses legacy storage**, `27.01.0` opens a read-only rescue screen instead of your wallet: enter your PIN (if set) and reveal every recovery phrase. This rescue screen never displays passphrases.
> 3. **Before uninstalling, make sure you have every recovery phrase and required passphrase. If anything is missing or unreadable, or you forgot your PIN, do not uninstall — contact support.**
> 4. Uninstall, reinstall, and restore from your recovery phrases (and passphrases, if any). In this legacy-storage rescue flow, nothing is migrated; local data such as labels is lost with the reinstall. Reinstalling also counts as a fresh install, where Usage statistics and Crash/error reports start on during setup — turn them off there if you prefer. ([#2976](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2976), [#3570](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3570), [#3578](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3578))

> ⚠️ **Database migration: only wallets confirmed to be on mainnet are imported.** On first launch after updating, confirmed mainnet wallets are copied into new per-module encrypted databases. The previous (`6.x`) database and keychain are preserved on the device unchanged. Testnet, Regtest and wallets whose network could not be verified remain there and do not appear in the updated app (to use them again, restore them from their recovery phrase on the matching network; an install with only those wallets opens Create or Recover). Labels move with their imported wallet, while unattributed labels stay in the previous database. Any autoswap whose destination wallet is not imported is turned off and its destination cleared — check Swap settings after updating if you use autoswap. ([#3603](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3603))

> ⚠️ **Restoring a passphrase-protected default wallet requires 27.01.0 or later.** Earlier versions have no passphrase field for the default wallet and silently open a different wallet where your funds appear missing. Encrypted vaults store your recovery phrase but never your passphrase, so keep both backed up separately. ([#3163](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3163), refs [#1902](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1902))

> ⚠️ **GitHub APKs are now 64-bit ARM (`arm64`) only.** 32-bit ARM and `x86_64` devices can no longer install or update from APKs published on GitHub; the Google Play Store bundle still includes all architectures. ([#3174](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3174))

### Highlights

- **Redesigned interface & customizable Home**: true-black dark and paper-light themes across the app, larger readable text, reorganized Settings and reorderable Home shortcuts.
- **Background sync & payment notifications**: automatic background wallet checks on Android and iOS (enabled by default, including on updates) with local alerts for incoming payments.
- **Multiple recipients & Liquid coin control**: pay several Bitcoin addresses in one transaction, and send, sweep or freeze individual coins on both Bitcoin and Liquid (on Liquid, from **Coins** only).
- **New Boltz swap engine**: faster, more reliable Lightning and cross-chain swaps with swap restore, rescue and provider-amount verification.
- **Stronger backups & recovery**: all 10 BIP39 languages, passphrase support for default wallets, encrypted-vault backups with automatic Snowflake fallback when standard Tor is blocked, and seed-encrypted wallet metadata backups.
- **Hardened security & privacy**: Payjoin Send on by default on fresh installs, dedicated secrets isolation, per-module encrypted databases, and a native merchant map with on-device search.

### New Features

#### Send, Receive & Coin Control

- **Simpler Send with one destination field and a new QR scanner**: Send, Swap, Buy, DCA, limit orders and default exchange wallets share one destination field with Paste, Scan and a framed full-screen QR scanner that preserves full payment-request details. In Send, "My wallets" pays your own wallet at a fresh address, fees/RBF/multi-recipient options are available on the Recipient step for Bitcoin, a pasted or scanned recipient no longer advances automatically (you tap Continue), and fixed-amount payment requests or Lightning invoices let you pick any paying wallet (including hardware wallets). ([#3210](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3210), [#3211](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3211), [#3224](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3224), [#3381](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3381), [#3453](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3453), [#3579](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3579), [#3581](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3581), [#3585](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3585))
- **Multiple recipients in one Bitcoin send**: Enable multiple recipients in Send to pay several addresses in a single Bitcoin transaction, with optional remainder-after-fees for one recipient and a full breakdown on confirmation. Payjoin is not used for multi-recipient sends. ([#2756](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2756))
- **Coin control on Bitcoin and Liquid**: Start a payment directly from **Coins**: select one or more coins to **Send** (returning change), **Sweep** (full value minus fees to one address), **Label** (without modifying system labels), or freeze them, on both Bitcoin and Liquid; on Liquid, coin selection is only available from **Coins**, not inside Send. On Bitcoin, freezing writes a native wallet lock and a BIP329 `spendable: false` label so freezes survive restarts and can be restored from wallet metadata backups or BIP329 label imports (recovery words alone do not restore freezes) and are unaffected by deleting a text label; Payjoin is not used when spending selected coins. ([#2745](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2745), [#2797](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2797), [#2809](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2809), [#3139](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3139), [#3585](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3585), [#3612](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3612), [#3966](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3966), closes [#329](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/329), part of [#1060](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1060))
- **Amounts in sats, BTC or fiat**: Send, Receive and Swap start in your default fiat currency, or in bitcoin if you prefer, with the entered fiat amount and exchange rate preserved on Send confirmations and Receive QR codes. Tap an amount on Home, Activity, Details or Send to toggle between sats and BTC, or long-press to change your default unit everywhere with Undo. ([#3150](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3150), [#3245](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3245), [#3961](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3961), refs [#1577](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1577))
- **Multiple labels on Receive addresses and transactions**: Add and manage multiple private labels on a Receive address or transaction from one shared sheet (kept out of BIP21 payment links), with system labels named clearly in Activity and Coins. ([#3961](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3961), [#3962](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3962))

#### Lightning & Swaps

- **New Boltz swap engine with restore and rescue**: Lightning sends and receives, Bitcoin–Liquid transfers and autoswap now run on the new Boltz swap engine (`boltz-client` 1.0.0), with eligible existing swaps carried over automatically. Swap settings add swap restore, support-assisted rescue and a custom Boltz server per network; when you use a custom Electrum server, the engine no longer queries a third-party explorer. Lightning sends co-sign Boltz’s claim as soon as they complete, claims retry sooner when a lockup is not yet listed, and status clearly reports when waiting for Boltz’s lockup to confirm. ([#3141](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3141), [#3197](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3197), [#3198](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3198), [#3571](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3571), [#3928](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3928), [#3980](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3980), [#3985](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3985))
- **Optional Bull Bitcoin exchange fallback**: Boltz remains the default swap provider. The optional fallback to the Bull Bitcoin exchange (off by default in Swap settings) is used only when Boltz’s creation request fails cleanly with a confirmed outage before a swap could be created — never when an amount is outside limits, Boltz refuses the request, or creation outcome is unconfirmed (in which case the app reports the outcome as unconfirmed instead of creating a duplicate exchange order). Restore and rescue recover Boltz swaps rather than exchange orders; separately from this fallback, zero-amount Lightning invoices are paid through the Bull Bitcoin exchange (which requires the exchange to be enabled). ([#3529](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3529), [#3571](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3571))

#### Home, Shortcuts & Exchange

- **Customizable Home shortcuts & optional Exchange**: Touch and hold to reorder Home shortcuts, use **More** for extra actions (including hiding balances) or **Restore defaults** to reset; Wallet Home defaults to **Activity**, **Swap** (**Transfer** on non-superuser iOS builds) and **Support**, and Exchange Home defaults to **Buy**, **Sell** and **Pay**, pins **Deposit** and **Withdraw** in its footer, aligns its icons and filters with Wallet Home, and merges Exchange Settings and Account into one page. On Android, setup lets you choose whether to turn on the Bull Bitcoin exchange (changeable later in Settings while keeping public prices and swaps available), fits language, currency, dark mode and exchange on one page, and returns to your wallet instead of closing the app when leaving exchange sign-in. ([#3156](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3156), [#3173](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3173), [#3180](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3180), [#3189](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3189), [#3223](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3223), [#3252](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3252), [#3553](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3553), [#3637](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3637), [#3763](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3763), [#3799](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3799), [#3929](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3929), [#3940](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3940), [#3958](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3958), [#3994](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3994))
- **Unified Sell amount entry with MAX**: Exchange Sell now matches Buy’s amount entry and adds a **MAX** action. ([#3680](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3680))
- **Recurring Buy to app wallets & SPEI receipts**: Recurring Buy can pay directly to your app wallets (daily by default), and Mexican SPEI payout details show the tracking key and a link to the official CEP receipt. ([#3969](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3969), [#3988](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3988))
- **Refresh, confirm or cancel unpaid Exchange orders**: From an unpaid order’s page, refresh its rate, review and confirm or pay an existing order, or cancel it; orders that expire while paying from another wallet are requoted automatically, and expired orders stop cleanly at a clock icon. ([#3992](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3992))
- **Native Bitcoin merchant map**: The **Map** shortcut opens a native merchant map with on-device search, categories and a nearby list, so BTC Map no longer receives your searches or browsed areas. Privacy note: BTC Map still sees your IP address once for initial map centering (an IP geolocation request to `btcmap.org`), map styles, tiles, fonts and icons load from Bull Bitcoin’s Protomaps server (which sees the map areas you view), map traffic does not go through Tor, and the app never requests location permission. ([#3187](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3187), [#3216](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3216), [#3382](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3382), [#3516](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3516))

#### Activity, Payment Status & Details

- **Unified Confirmation, Status and Details screens**: Send, Receive, Swap, Buy, Sell, Pay, Ark and Silent Payments share one consistent layout for payment confirmations, step-by-step Status tracking (with completed steps ending on their own icon) and transaction Details, with plain-language amount labels, compact signed amounts, itemized fee breakdowns, identifier action sheets, compact editable notes and ongoing transfers shown as pending in wallet history. Confirming a Send, Buy, Sell or Pay order opens Status right away (falling back to Details when animations are off, reduced motion is enabled, or recovery is pending), while opening a transaction or known order from **Activity** opens Details immediately from cached data with Status one tap away. ([#3410](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3410), [#3447](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3447), [#3448](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3448), [#3564](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3564), [#3565](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3565), [#3568](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3568), [#3572](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3572), [#3608](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3608), [#3610](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3610), [#3641](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3641), [#3651](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3651), [#3661](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3661), [#3662](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3662), [#3677](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3677), [#3691](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3691), [#3736](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3736), [#3737](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3737), [#3741](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3741), [#3742](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3742), [#3954](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3954), [#3972](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3972), [#3977](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3977), [#3986](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3986), [#3991](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3991))

#### Backup, Recovery & Sync

- **Background sync and payment notifications**: On Android and iOS, the app schedules background wallet checks roughly every hour (which can be adjusted or disabled in Settings → Permissions, and configured during Android setup) and sends local notifications for incoming payments when allowed. Actual timing is governed by the OS; wallets that require an `.onion` server or external proxy are skipped in the background and continue syncing in the foreground. ([#3110](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3110), [#3111](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3111), [#3114](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3114), [#3115](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3115), [#3116](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3116), [#3164](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3164), [#3165](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3165), [#3170](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3170), [#3236](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3236), [#3648](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3648))
- **Discover payments to undisplayed addresses**: Pulling to refresh a Bitcoin wallet also scans ahead beyond addresses already shown in the app so incoming funds appear in your balance and Activity. ([#3115](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3115))
- **Recovery phrases in all 10 BIP39 languages & scrambled in-app keypads**: Import, back up, verify and restore default wallets using any of the 10 BIP39 wordlists (preserved across physical backups and encrypted vaults). The in-app recovery-phrase keyboard uses your language’s layout (QWERTY, AZERTY or QWERTZ with long-press accents), dims invalid next letters, suggests three matches and, like the matching PIN pad, can scramble its keys against shoulder surfing. ([#3119](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3119), [#3120](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3120), [#3121](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3121), [#3122](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3122), [#3161](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3161), [#3188](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3188))
- **Passphrase-protected default wallets**: Recovering your default wallet now supports an optional passphrase, and encrypted-vault recovery prompts for it. See **Before You Update** above before restoring on another device. ([#3163](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3163), refs [#1902](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1902))
- **Encrypted-vault backups on networks that block Tor**: Creating, testing and recovering an encrypted vault warms Tor early, displays real-time Tor and key-server progress on a dark step-by-step screen (including in light mode), automatically switches to Snowflake when standard Tor is blocked, and offers **New route** or **Use Snowflake** if a connection fails. ([#3181](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3181), [#3192](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3192), [#3203](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3203), [#3610](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3610), [#3632](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3632), [#3656](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3656), [#3667](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3667))
- **Seed-encrypted wallet metadata backups & unified Google Drive folder**: Wallet metadata backups (public descriptors, transaction labels, coin freezes and BIP85 derivation registry, using BIP139/BIP329 for Bitcoin accounts) are now encrypted with a key derived from your wallet’s recovery secrets (including passphrase), so they can no longer be decrypted with an xpub or public descriptor alone. On Android, choose Google Drive (stored alongside your encrypted vault in one folder with updated Google Drive Sign-In) or any system-picked folder (local, SD, USB or synced), with one generic local notification if an automatic save fails; watch-only wallets are excluded. To recover funds, you still need your recovery phrase or encrypted vault, plus your passphrase if you use one. ([#3465](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3465), [#3566](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3566), [#3600](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3600), [#3678](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3678), [#3698](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3698), [#3701](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3701), [#3773](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3773))
- **Clear setup and startup progress**: First launch and wallet creation/recovery name each active step instead of showing an unexplained spinner, skip intermediate splash/black frames on subsequent launches, and connect Tor first (failing closed if unavailable) when onion servers are configured during setup. ([#3587](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3587), [#3589](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3589), [#3590](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3590), [#3595](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3595), [#3624](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3624), [#3652](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3652), [#3699](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3699))

### Security & Privacy

- **Swap amount and fee verification**: Claims now verify an amount pinned before funding, swap rescue checks the actual lockup on your configured Electrum server and asks before accepting >5% less than expected (or an unreadable lockup), duplicate provider IDs cannot overwrite existing swaps, reverse-swap invoices must match the requested amount, autoswap refuses provider fees above 1% before signing, and warnings flag provider fees >1.5% or total fees >5% (including miner fees on Send), keeping high-fee Lightning receive invoices hidden until accepted; reported by [@tcp-raw](https://github.com/tcp-raw). ([#3586](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3586), [#3711](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3711), [#3928](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3928))
- **Payjoin duplicate-payment protections**: When a Payjoin send expires offline or fails after the receiver may have the original transaction, coins stay reserved and recovery rebroadcasts the original transaction instead of building a new one; interrupted Payjoin sessions now resume in Send, Pay and Sell. If Send cannot confirm whether a Payjoin was published or adopt its session, Confirm stays blocked while that payment screen remains open so you can check Activity before paying again. ([#3132](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3132), [#3159](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3159), [#3169](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3169), [#3650](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3650))
- **Payjoin fees, post-quantum sessions, timing and explorer privacy**: Payjoin Send is enabled by default on fresh installs for eligible payments (you can opt out before confirming; Receive stays off by default), the receiver now pays for the extra input it adds (falling back to a standard Bitcoin transaction if refused), Payjoin Send and Receive negotiate post-quantum encrypted sessions (falling back to classic Payjoin only when the receiver’s verified key record uses an unsupported suite), Payjoins complete ~5 seconds sooner now that the fixed 5-second directory polling delay — also a timing fingerprint — is removed, and standard "Copy link" / "View in explorer" actions omit explicit Payjoin ownership details unless you choose the separate "(disclose Payjoin)" actions. ([#3005](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3005), [#3069](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3069), [#3086](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3086), [#3639](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3639), [#3721](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3721), [#3984](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3984), closes [#3067](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/3067), closes [#3085](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/3085))
- **Isolated recovery-phrase handling & protected passphrase entry**: Signing, wallet creation, swaps, backups, BIP85 and Silent Payments access recovery phrases only through one dedicated secrets module (returning public keys and signed transactions to normal flows, while authorized reveal screens hide secrets immediately and block copying if capture protection is revoked). Passphrase entry sits behind an on/off switch, stays hidden by default, blocks selection/copy/autocorrect/screen-reader output, and clears when switched off (the system keyboard still receives typed characters). ([#2976](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2976), [#3080](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3080), [#3125](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3125), [#3129](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3129), [#3173](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3173), [#3182](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3182), [#3481](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3481), [#3528](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3528), [#3552](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3552), closes [#1974](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1974))
- **Session privacy & PIN lockout cap**: With Screen Privacy on (the default), the app hides its contents in the app switcher; PIN-protected sessions lock after 60 seconds in the background, and wrong-PIN lockout deadlines are capped so manipulating the device clock cannot cause a multi-year lockout (applied when a PIN is next entered). Choosing a developer network during fresh setup disables Screen Privacy unless you enable it yourself. ([#3481](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3481), [#3528](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3528), [#3552](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3552), [#3569](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3569))
- **Alerts on unexpected encrypted-vault access**: On startup and during backup tests, the app compares key-server access counts against attempts made from your device and warns you about unexpected attempts or rate limiting. ([#3125](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3125), [#3181](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3181))
- **Frozen coins blocked in external broadcasts**: Broadcasting an externally signed Bitcoin transaction (such as from an air-gapped signer) is refused if it spends a frozen coin. ([#3145](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3145))
- **Per-module encrypted databases & unencrypted exceptions**: Confirmed mainnet wallet data and cached Exchange orders are stored in per-module encrypted SQLite databases; the previous (`6.x`) database and keychain entries remain preserved on the device unchanged in `27.01.0`. Files kept in plain SQLite: the preserved previous (`6.x`) database on upgraded installs, developer-mode Ark Regtest stores, and two background-task files (the notification outbox and wallet sync queue), which hold no keys, addresses or amounts but record sync/payment timestamps linked by a stable wallet-key hash. ([#3324](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3324), [#3527](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3527), [#3596](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3596), [#3603](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3603), [#3964](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3964))
- **Redacted diagnostic logs**: Persisted logs and release output no longer record raw exception text, SQLite parameters, hardware-signer/PSBT payloads, or raw Send, Swap, Tor, Silent Payments and Exchange errors — logging fixed messages and error types (plus safe Ledger APDU status codes) instead, with screen-privacy logs routed through the shared logger and swap lifecycle/storage diagnostics hardened. ([#3865](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3865), [#3866](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3866), [#3867](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3867), [#3868](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3868), [#3869](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3869), [#3870](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3870), [#3871](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3871), [#3872](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3872), [#3873](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3873), [#3909](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3909), [#3927](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3927))
- **Usage statistics & crash report defaults**: On fresh installs, setup offers separate **Usage statistics** (which also controls a non-identifying once-per-UTC-day active-installation signal on release mainnet) and **Crash/error reports** (which may include diagnostic logs) switches starting **on by default**; on updates, saved choices are preserved and installs with no saved choice stay **off**, and error reporting fails closed until SQLite consent is confirmed. Both can be changed independently in Settings → Permissions (changing error reports still requires restarting the app). ([#3412](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3412), [#3454](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3454), [#3461](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3461), [#3552](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3552), [#3560](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3560), [#3699](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3699), [#3785](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3785), [#3949](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3949))

### Changed Defaults & Removed Options

- **Payjoin Send**: enabled by default on fresh installs (existing settings preserved on upgrade; Receive stays off). ([#3069](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3069), closes [#3067](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/3067))
- **Usage statistics & crash reports**: enabled by default on fresh installs during setup (on updates, saved choices are preserved and installs with no saved choice stay off). ([#3699](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3699), [#3785](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3785))
- **Mainnet Electrum servers**: default to Bull Bitcoin servers (`fulcrum.bullbitcoin.com`, `wes.bullbitcoin.com`, `les.bullbitcoin.com`); Blockstream’s default mainnet servers are removed on update, custom servers are kept, and Testnet keeps Blockstream servers at their updated addresses. ([#3137](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3137), [#3549](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3549))
- **Bitcoin fee estimates**: if no preference is saved, fee estimates default to Mempool when direct HTTP requests are allowed and the active Mempool server is not `.onion`; otherwise, the default is Electrum (preserving proxy/Tor privacy). Swap claim and refund transactions use Electrum. ([#3752](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3752))
- **Autoswap thresholds**: for wallets without saved autoswap settings, autoswap now triggers at `500,000` sats (previously `2,000,000`) and retains `250,000` sats (previously `1,000,000`). ([#3141](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3141), [#3197](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3197), [#3198](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3198))
- **Background sync & PIN auto-lock**: background sync is enabled by default at a ~hourly interval, including after updating (can be turned off in Settings → Permissions — [#3236](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3236)), and PIN-protected sessions lock after 60 seconds in the background ([#3481](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3481)).
- **Default amount entry**: Send, Receive and Swap start in your default fiat currency instead of bitcoin (changeable in Settings). ([#3961](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3961))
- **Removed options**: the Light/Dark/System theme picker is replaced by a **Dark Mode** switch (no longer follows system theme once toggled — [#3173](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3173), [#3180](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3180)); watch-only wallets are no longer included in wallet metadata backups ([#3465](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3465), [#3566](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3566)); same-circuit Retry on encrypted-vault failures is replaced by **New route** and **Use Snowflake** ([#3181](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3181), [#3192](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3192)); the `btcmap.org` web view is replaced by the native map ([#3187](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3187)); the embedded Bitcoin price chart and its shortcut are removed ([#3932](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3932)); and swap server basic-auth fields appear only in developer mode ([#3975](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3975)).

### Design, Accessibility & Performance

- **App-wide visual refresh & simpler Settings**: Screens across the app — including setup, onboarding, Home, Wallet Details, Addresses, Send, Receive, Swap, Activity, Exchange, Support, Broadcast and Settings — adopt true-black dark and paper-light themes, unified components, tappable wallet and announcement tiles marked with each wallet’s colour square, uppercase primary actions, tappable red links for copyable values, centered top-bar titles, and a cleaner Settings hierarchy grouping Swaps, Exchange and experimental options with unified pickers. ([#3126](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3126), [#3133](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3133), [#3134](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3134), [#3189](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3189), [#3195](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3195), [#3196](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3196), [#3201](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3201), [#3202](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3202), [#3209](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3209), [#3486](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3486), [#3699](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3699), [#3747](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3747), [#3756](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3756), [#3757](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3757), [#3768](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3768), [#3770](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3770), [#3774](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3774), [#3775](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3775), [#3776](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3776), [#3777](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3777), [#3778](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3778), [#3785](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3785), [#3790](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3790), [#3791](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3791), [#3792](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3792), [#3793](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3793), [#3799](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3799), [#3800](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3800), [#3801](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3801), [#3826](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3826), [#3827](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3827), [#3828](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3828), [#3829](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3829), [#3830](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3830), [#3831](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3831), [#3832](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3832), [#3843](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3843), [#3880](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3880), [#3963](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3963), [#3965](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3965), [#3969](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3969), [#3979](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3979), [#3993](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3993))
- **Larger text, clearer loading and single Home notices**: Text is larger and more consistent throughout the app, switches show clear check/cross state, in-screen loading uses one shared thin red progress bar (Map, Network settings, BIP85 with a matching skeleton, and Bitcoin wallet syncing, which now sits above Coins like Instant wallet) while pull-to-refresh shows the animated cubes loader and setup finishes with an arch pendulum animation, Home displays one prioritized notice at a time (keeping swap notices to one card height), and the Liquid gauge fills cleanly under device tilt. ([#3188](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3188), [#3190](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3190), [#3214](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3214), [#3510](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3510), [#3676](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3676), [#3733](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3733), [#3901](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3901), [#3907](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3907), [#3953](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3953), [#3978](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3978))
- **Screen-reader and keyboard accessibility**: Buttons, switches, filters and headers carry clear TalkBack and VoiceOver labels with larger touch targets (including 48 dp currency and mnemonic-length controls), the in-app mnemonic keyboard adds an accessible Close key, checkboxes are reachable by keyboard, payment errors are announced as they appear, and system Back behaves consistently after switching Receive tabs. ([#3200](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3200), [#3466](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3466), [#3471](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3471), [#3472](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3472), [#3473](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3473), [#3474](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3474), [#3475](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3475), [#3476](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3476), [#3477](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3477), [#3478](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3478), [#3935](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3935), [#3936](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3936))
- **Refreshed Ark, Backups, Access, Settings and Tools screens**: These screens adopt the new list rows, sheets and icons, with copyable values shown as red underlined links, Ark settings and consent in the new layout, VTXO filters in a top-bar sheet with counts, Ark exits with a status dot, and Silent Payments coins, vault rows and BIP85 actions with clearer tap labels and a shared seed-viewer confirmation sheet. ([#3889](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3889), [#3890](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3890), [#3891](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3891))
- **Consistent dialogs, snackbars, links, filters and sheets**: Dialogs and snackbars across the app share one look, and snackbars announce their message to screen readers. The Exchange testnet sign-in dialog has labelled fields and a localized password reveal toggle, and the developer-network warning and recovery-scan dialogs use the standard confirmation dialog. Receive and Send buttons look clearly disabled when unavailable. Identifier links copy on long-press and open their sheet on tap, Activity filters (Wallet and Exchange) are multi-select and apply instantly with Reset, the shortcuts editor and the encrypted-vault key server URL change open as bottom sheets, the recovery-phrase verification matches the physical-backup style, backup statuses are colored (Tested, Not tested, Unknown), and the watch-only import uses the same Paste/Scan destination field as Send. ([#3899](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3899), [#3900](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3900), [#3901](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3901))
- **BIP85 derivation details**: BIP85 derivations are simple list rows with a link that opens a detail sheet (path, type, index, status, alias edit, revoke/reactivate) behind the screen-privacy gate, with the entropy hidden by default and excluded from accessibility, and a long-press copying only the non-secret path. ([#3901](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3901))
- **Faster startup, refreshes and shared price cache**: Home, Send, Receive and Swap share a 60-second cached Bitcoin price to reduce rate limiting, startup defers background stores and reuses its initial Mempool connection, wallets refresh concurrently, Exchange orders load immediately from an encrypted local cache with incremental background sync, and Receive loads fees and Payjoin details in parallel with smoother formatting of long invoices and addresses. ([#3056](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3056), [#3070](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3070), [#3073](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3073), [#3469](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3469), [#3482](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3482), [#3561](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3561), [#3562](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3562), [#3964](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3964), [#3967](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3967))

### Bug Fixes

#### Wallets, Backups & Tor

- **Unreadable wallet data is never deleted**: If a wallet’s local storage cannot be opened, the app reports an error and keeps the wallet and addresses intact instead of recreating it. ([#3113](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3113))
- **Balances and backup prompts stay stable while syncing**: Home keeps your last known balance, Activity and backup decision visible during refreshes and after recovery instead of flashing errors, backup sheets or returning to onboarding; read-only operations no longer interrupt payment confirmations. ([#3483](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3483), [#3511](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3511), [#3559](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3559), [#3601](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3601), [#3609](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3609), [#3657](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3657), [#3662](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3662))
- **Import scan failures**: A failed scan during recovery-phrase import now shows an error with retry for that address type instead of looking like an empty wallet. ([#3122](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3122))
- **Backup required before creating a PIN**: The PIN screen now explains that a backup is required first, with a Start Backup button, instead of showing an inactive Create PIN button. ([#3225](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3225))
- **Physical backup, vault key and recovery-word hints**: The recovery-phrase screen displays words reliably instead of loading forever, revealing a vault key no longer fails on navigation, and the last-word strip explains when no BIP39 word matches. ([#3556](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3556), [#3574](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3574), [#3625](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3625))
- **Label import accepts the app’s own export**: Importing a BIP329 file that contains system labels (swaps, Payjoin, autoswap) skips system entries and imports the rest instead of rejecting the whole file. ([#3158](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3158))
- **Tor settings recovery and background isolation**: A lost startup reply no longer wedges Stop, Retry or Snowflake controls in Tor settings; network and vault screens show specific causes (no internet, wrong clock, timeout, device failure or blocking), automatic Snowflake switching triggers sooner without sticking after a slow direct bootstrap, and Android background checks no longer initialize a separate Tor engine that broke foreground encrypted-vault recovery. ([#3584](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3584), [#3626](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3626), [#3648](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3648), [#3653](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3653), [#3654](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3654))
- **Google Sign-In popups, Home warnings & unknown routes**: Android no longer triggers unsolicited Google Sign-In popups on app open or resume, Home shows sync and backup warnings only after repeated resolved failures, unknown routes redirect cleanly to Wallet Home, and backup quiz word numbers are padded cleanly. ([#3933](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3933), [#3956](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3956), [#3974](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3974), [#3976](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3976))

#### Payments, Swaps & Hardware Wallets

- **Safer back-to-back Bitcoin spends & post-trade refresh**: Sequential Bitcoin sends wait until the previous spend is seen on the network, wallets refresh after Buy/Sell/Pay settlement, and broadcast errors distinguish connection issues, rejections and already-confirmed transactions. ([#3124](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3124))
- **Origin-prefixed hardware signer imports**: Importing an origin-prefixed extended public key (such as Specter DIY’s single-key export) preserves its master fingerprint and derivation path as a hardware signer descriptor instead of downgrading it to a bare watch-only xpub, and accepts `ypub`/`zpub`-style (SLIP-132) keys. ([#3679](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3679), closes [#2902](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2902))
- **Pasted signed transactions**: Signed PSBTs pasted from external signers (such as Jade or SeedSigner) are finalized properly with accurate fee rates, and review warns if outputs exceed inputs. ([#3147](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3147))
- **Screen stays awake during Ledger & BitBox operations**: Prevents auto-lock from interrupting hardware-wallet pairing, signing or address verification, and shows the Bluetooth or USB icon while Ledger connects. ([#3074](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3074), [#3512](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3512))
- **Payjoin busy-wallet retry & aborted status**: Busy wallets retry before giving up during Payjoin negotiation (without resending an unknown broadcast), and Payjoins that fell back to a standard transaction are clearly labelled "Without Payjoin". ([#3597](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3597), [#3627](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3627))
- **Lightning payment requests & swap hand-offs**: LNURL-pay displays and enforces recipient limits, mixed-case Lightning links are recognized, Lightning swaps appear under Activity’s Swap filter, and Send waits until the fallback swap is linked to the payment before opening Status. ([#3384](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3384), [#3386](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3386), [#3658](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3658), [#3659](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3659), [#3660](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3660), [#3662](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3662))
- **Payment links in every form (BIP 321)**: Every screen that takes an address reads the same payment codes: `BITCOIN:` and `LIQUIDNETWORK:` links in capitals, `liquid:` links, field names in any case, and links that carry only a Lightning invoice or address. A link with an unknown required field, two different amounts, or an asset other than bitcoin is refused. ([#4015](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/4015), closes [#1791](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1791))
- **Amounts, Receive notes & Mempool chain isolation**: Leading decimals such as `.01` work in amount fields, Receive notes disallow line breaks (with Payjoin settings accessible via long-press on the Payjoin row), manual coin addresses no longer overlap their Type label, and Bitcoin/Liquid Mempool server lists no longer overwrite each other when switching chains. ([#3144](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3144), [#3162](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3162), [#3547](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3547), [#3558](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3558))
- **Dust-limit errors, busy Coins list & swap status**: Send distinguishes amounts below the Bitcoin dust limit, **Coins** keeps the coin list visible while the wallet is busy, Liquid Receive drops the misleading conversion notice, refunded swaps say "Refunded" only once the refund transaction exists, and Swap settings keep hidden server credentials unless the server changes. ([#3934](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3934), [#3971](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3971), [#3982](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3982), [#3987](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3987), [#3995](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3995))

#### Exchange, Wording & Display

- **Activity loads without waiting for Exchange, with full order pagination**: Wallet activity displays immediately while Exchange orders load from an encrypted local cache with incremental sync, and Exchange history and transaction ID searches paginate past the first page (local order timestamps shipped in `6.16.0`). ([#3383](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3383), [#3695](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3695), [#3964](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3964), [#3967](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3967))
- **Restored wording & localized dates**: "Swap" and "Exchange" are restored on Android and for superusers ("Transfer" and "Account" apply only to non-superuser iOS builds), and relative dates and order labels follow the app language ("Email Money Transfer" wording shipped in `6.16.0`). ([#3158](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3158), [#3199](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3199))
- **Theme contrast, tint & Android Back navigation**: Removed the pinkish Material tint on standard controls, fixed light/dark contrast and Android status-bar/pull-down artifacts (including dark-mode contrast of the success icon, animated QR error, physical backup tiles, stacked page and dialog surfaces, Receive progress track and RBF radios), and made Android Back close Withdraw, DCA and Buy-accelerate success screens cleanly. ([#3143](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3143), [#3191](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3191), [#3202](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3202), [#3223](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3223), [#3225](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3225), [#3895](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3895))
- **Exchange, COP, support chat and form fixes**: Exchange logout now explains logging out instead of reusing the access-disable text, the COP daily limit shows as a warning and the "verifying" status as muted live text instead of errors, support chat no longer crashes on long attachment names without an extension, the address grid scales with your text size, sort and filter chips reach the 48 dp tap target with accessible names, the watch-only derivation picker and the details "copied" message are translated, and duplicate sheet grab handles in the log filter and translation sheets are gone. ([#3894](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3894))
- **Exporting zero labels**: Exporting when there are no labels now shows a message before the file picker instead of producing an empty export. ([#3901](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3901))
- **Exchange payout verification, limit orders & Sell/Pay fixes**: Payout addresses can be inspected in full, limit order details, review and placed screens as well as Sell, Pay and Interac feedback flows are fixed, recipient search stays in its field when returning from details, and payment and swap screens use clearer plain-language wording. ([#3930](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3930), [#3931](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3931), [#3955](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3955), [#3958](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3958), [#3969](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3969), [#3973](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3973), [#3989](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3989), [#3990](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3990))

### Translations

- **Italian, German & Spanish updates**: Italian was reviewed and missing entries filled in (thanks to [@loop-btc](https://github.com/loop-btc)); German was updated with consistent informal "du" phrasing and refined backup/hardware terminology (thanks to [@bsn21m](https://github.com/bsn21m) and [@maggo83](https://github.com/maggo83)); Spanish was expanded across the app, encrypted vault backups and logs (thanks to [@PedroFlores199](https://github.com/PedroFlores199)). ([#3062](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3062), [#3075](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3075), [#3221](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3221), [#3222](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3222), [#3635](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3635), [#3636](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3636), [#3748](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3748))
- **Corrupted translations cleaned up**: Removed corrupted strings in Arabic, Czech, Korean, Thai, Turkish, Ukrainian and Chinese (and repaired Thai wording for transaction notes, backups and swap warnings) so affected labels read properly or fall back cleanly to English. ([#3844](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3844), [#3860](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3860), [#3876](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3876))
- **Coverage of new strings**: New setup progress and some newly added labels are available in English and French (some also in Spanish) and fall back to English elsewhere.

### Experimental & Developer Mode

- **Testnet and Regtest switching**: With Superuser and Developer modes enabled (or during fresh-install setup), switch between Mainnet, Testnet and (in builds with a Regtest profile) Regtest without restarting; unsupported features (such as the exchange) are refused up front, and leaving developer mode returns to Mainnet. ([#3118](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3118), [#3186](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3186), [#3206](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3206), [#3207](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3207), [#3217](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3217))
- **Experimental Silent Payments**: Interrupted manual scans resume where they stopped, changing servers preserves your wallet, new wallets default to a `1,000`-sat minimum-amount (dust) threshold, BIP39 languages and passphrases are supported, and the experimental switch now defaults to off until a Silent Payments wallet exists, opens setup directly when turned on, and always asks for confirmation before turning off. ([#3161](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3161), [#3375](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3375), [#3901](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3901))
- **Experimental Ark**: Developer-mode Ark wallets integrate with the refreshed wallet home, Swap/transfer flow, Activity, Status and Details views. ([#3737](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3737), [#3741](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3741), [#3742](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3742), [#3792](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3792), [#3843](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3843))

### Under the Hood (Maintainer & Build Notes)

- **Modular workspace & unified engines**: Every feature and package is now a workspace member with the app shell holding composition only ([#3493](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3493), [#3508](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3508)); wallet syncing publishes coherent `WalletSnapshot` state with native unconfirmed spend persistence and hardened Electrum caching ([#3685](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3685), [#3693](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3693)); Exchange authentication is centralized so ended sessions ignore late responses ([#3028](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3028)); reading network preferences no longer writes to settings ([#3769](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3769)); secret lookups use a shorter read budget ([#3879](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3879)); and legacy startup/theme code was cleaned up ([#3057](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3057), [#3117](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3117), [#3152](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3152), [#3153](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3153), [#3154](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3154), [#3155](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3155), [#3177](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3177), [#3205](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3205)).
- **Storage cutover & network details**: Foreground and background tasks share one exclusive admission gate during SQLite cutover so migrations restart safely after interruptions without deleting legacy files ([#3324](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3324), [#3527](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3527), [#3596](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3596), [#3603](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3603)); mainnet Boltz swaps default to `api.boltz.exchange/v2` ([#3668](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3668)); and RecoverBull key-server timeouts are calibrated from device measurements (90s over standard Tor, 200s over Tor with Snowflake, without the extra 5s post-bootstrap wait — [#3181](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3181), [#3192](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3192), [#3203](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3203)).
- **Regtest developer stack**: Regtest requires an explicit build profile (`BULL_REGTEST_HOST` or service URLs) and runs against the local `make regtest-up` stack (Bitcoin, Liquid, watch-only, Boltz swaps, Payjoin, Silent Payments and encrypted-vault recovery), with no hosted fallback for saved Regtest wallets. ([#3550](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3550), [#3614](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3614), [#3629](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3629), [#3655](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3655))
- **Platform, toolchain & launcher icons**: Built with Flutter `3.50.4` and Dart `3.14.4`, embedded Tor on `arti-client` `0.49.0` and IPtProxy `5.10.0`, updated workspace, native Bitcoin, Liquid, Rust, iOS and hardware-wallet dependencies, and aligned Android and iOS launcher icons with distinct variants for beta and debug builds. ([#3167](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3167), [#3172](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3172), [#3174](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3174), [#3179](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3179), [#3584](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3584), [#3638](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3638), [#3666](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3666), [#3694](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3694), [#3804](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3804), [#3805](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3805), [#3806](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3806), [#3807](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3807), [#3808](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3808), [#3809](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3809), [#3810](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3810), [#3812](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3812), [#3813](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3813), [#3816](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3816), [#3817](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3817), [#3818](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3818), [#3819](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3819), [#3820](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3820), [#3923](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3923), [#3925](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3925), [#3948](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3948), [#3950](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3950), [#3959](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3959))
- **UI kit consolidation, Field Manual atlas & workspace guards**: Feature pages moved into feature-owned `*_pages` workspace members with full Field Manual atlas route coverage and `bull_ui` registered as a novlang catalogue ([#3884](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3884), [#3892](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3892), [#3912](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3912), [#3937](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3937), [#3938](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3938), [#3939](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3939), [#3942](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3942)); unused `bull_ui` widgets and localization keys were removed ([#3896](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3896)); a UI consistency ratchet in `make bull-ui-check` and workspace architecture guards enforce layer boundaries, cycle checks and lints ([#3897](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3897), [#3941](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3941), [#3944](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3944), [#3946](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3946), [#3947](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3947)); `BullTextFormField` replaces `BBTextFormField` while the legacy `BullButton.big` and `.small` constructors are removed ([#3899](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3899)); the no-op `BullConfirmDialog.destructive` flag is removed ([#3894](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3894)); and `BullTheme` gains banner, home-header and on-state roles ([#3895](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3895)).

### Contributors

Thanks to everyone who contributed to `27.01.0`: [@ethicnology](https://github.com/ethicnology), [@ngueng](https://github.com/ngueng), [@i5hi](https://github.com/i5hi), [@wired-pasteque](https://github.com/wired-pasteque), [@BullishNode](https://github.com/BullishNode), [@FrancisPouliot](https://github.com/FrancisPouliot), [@ben-kaufman](https://github.com/ben-kaufman), [@basantagoswami](https://github.com/basantagoswami), [@maggo83](https://github.com/maggo83), [@bsn21m](https://github.com/bsn21m), [@benalleng](https://github.com/benalleng), [@loop-btc](https://github.com/loop-btc), [@leesalminen](https://github.com/leesalminen) and [@PedroFlores199](https://github.com/PedroFlores199).

Security reports acknowledged in this release: [@tcp-raw](https://github.com/tcp-raw) (Boltz swap amount and fee verification, [#3586](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3586), [#3711](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3711)), MrHodl (accessibility, expired Payjoin, same-chain transfer and swap recovery findings, refs [#3442](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/3442)) and anonymous reporters.

---

## [6.16.1] - 2026-12-16

- Build `6.16.1+237`: version bump on `main` with no user-facing changes (the iOS 27 scene-based app life cycle hotfix listed under `6.16.0` shipped in `6.16.0+236`). ([#3745](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3745), [#3649](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3649))

---

## [6.16.0] - 2026-12-07

### Performance

- **Faster repeat Bitcoin syncs**: the app reuses Bitcoin transactions and confirmation proofs already on the device. The first sync after updating also fills a local cache of parent transactions for later syncs; no wallet reimport is needed. The app still checks the Electrum server for new activity and chain changes. Liquid sync is unchanged.

### Bug Fixes

- **Expired quotes when the device clock is ahead**: Sell, Pay, and Buy no longer refuse to confirm a fresh quote with “This price has expired” when the phone's clock runs ahead of the exchange's. The app measures the gap between the two clocks from exchange responses and judges price-lock deadlines against the exchange's time. Gaps of 10 seconds or less are ignored, so devices with a correct clock behave as before. ([#3098](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3098))
- **Sell and Pay stuck waiting with Payjoin**: while the device clock is off from the exchange's, Sell and Pay orders are paid with a normal transaction instead of Payjoin, because the Payjoin request would be refused after the session starts and the payment screen would wait forever. Buy is unaffected. ([#3098](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3098))
- **Confidential SEPA sales for already-active users**: users with Confidential SEPA already active no longer get “Recipient not activated” or “Activating recipient” followed by an error when they sell. Saved SEPA recipients with only one name are kept instead of hidden, the virtual IBAN is found without requiring an owner flag, activation is requested only once rather than at each status check, and the activation screen keeps checking after a failed request instead of ending with an error. ([#3101](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3101))
- **Payjoin sends when a request cannot be posted**: if posting fails after the send has been saved, the app attempts to broadcast the original Bitcoin transaction immediately and continues tracking the payment if another attempt is needed. The send screen follows the saved session rather than asking you to confirm the same payment again. ([#3277](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3277))
- **Payjoin receives with a different final transaction ID**: payments no longer stay pending just because the final transaction ID differs from the proposal. The wallet recognizes the confirmed or unconfirmed transaction by the inputs it spends and keeps the Payjoin transaction details. ([#3276](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3276))
- **Order times in local time**: transaction details show exchange order creation and completion times in the device's time zone instead of UTC. ([#3093](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3093), included through [#3098](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3098))
- **Email Money Transfer wording**: the Canadian email transfer option in Sell, Pay, Withdraw, and recipients is now called “Email Money Transfer” in every language. ([#3094](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3094), included through [#3098](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3098))
- **Missing singular counts in translations**: affected labels now show the number when the count is one, including in languages that use non-Latin digits. ([#3278](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3278))
- **Frozen and reserved coins in Payjoin and fee bumps**: a Payjoin receiver no longer offers, and a replacement transaction built to speed up a payment no longer selects, coins the user froze or that an active Payjoin session reserved.
- **iOS 27 launch**: iOS builds use the scene-based app life cycle that apps built with the iOS 27 SDK require; without it the app closed immediately on iOS 27.

### Diagnostics

- Exported logs record when the device clock drifts from the exchange's and when it matches again, and why a Sell, Pay, or Buy confirmation was refused, using fixed labels and seconds only, with no amounts, addresses, or personal data. ([#3098](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3098))

### Known Limitations

- Transfer and Lightning-receive order swaps still compare their deadline with the device clock; a device whose clock runs ahead can still see them as expired.

---

## [6.15.0] - 2026-10-22

### New Features

- **Confidential SEPA**: added recipient creation, virtual IBAN onboarding and activation, and a choice between Regular and Confidential SEPA for recipients and withdrawals. Eligible non-corporate EU accounts can also activate a virtual IBAN and view deposit details to fund their exchange account, subject to account permissions. ([#2982](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2982))
- **EUR Sell to a bank account**: EUR sales can be paid out to the account balance, by Instant and Regular SEPA, or by Confidential SEPA. Bank payouts open recipient selection and any required activation steps. ([#3032](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3032))
- **Payjoin controls per action**: Payjoin is on by default with the Bull Bitcoin exchange (Buy, Sell, and pay bills) and off by default with other users (Send and Receive), with separate switches for each action. When updating, your previous setting is preserved for Send and Receive. Each exchange order can still opt out individually. Advanced settings use compact digit-only fields, with minimum amounts in sats and session expiry in minutes. ([#2978](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2978))

### Security And Privacy

- **Protection against malicious Electrum servers when accelerating a transaction**: before offering to speed up an unconfirmed transaction (Replace-By-Fee), the app now checks that the transaction in your history carries valid signatures from your own wallet. This blocks an attack seen in the wild, where a malicious Electrum server hides your broadcast and shows a look-alike transaction that pays the attacker, so that accelerating it would send your funds to them ([GHSA-6jp4-8v48-cc5v](https://github.com/spesmilo/electrum/security/advisories/GHSA-6jp4-8v48-cc5v)). If the check fails, acceleration is refused and the screen offers to report the transaction to support. If the transaction cannot be checked yet, for example while the wallet is still syncing, acceleration stays disabled until it can. The risk applied mainly to users connected to a custom Electrum server. ([#3048](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3048), [bull_sdk#36](https://github.com/SatoshiPortal/bull_sdk/pull/36))

### Reliability And UX

- Payjoin outcomes are detected through targeted transaction lookups instead of waiting for a full wallet sync; balances and history then catch up in the background. Servers without a usable transaction lookup fall back to wallet synchronization. ([#2977](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2977), included through [#3002](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3002))
- After a Payjoin proposal is sent, the receiver waits 60 seconds before being offered “Receive payment normally”, giving the sender time to broadcast. The wait is shared across Receive and transaction details; fallback checks settle sessions when a payment is already visible and retry transient verification failures. ([#2977](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2977), included through [#3002](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3002))
- Payjoin sessions reserve time for fallback before exchange order deadlines. If the exchange reports a Sell or Pay order expired after payment, the confirmation screen shows the transaction ID and lets the user leave. ([#3016](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3016))
- After a Buy with Payjoin, the success screen stops showing “Payjoin in progress” and stops checking the order once the payout Payjoin window has passed. A confirmed order is no longer re-quoted when it is read. ([#3030](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3030))
- Improved exported Payjoin diagnostics with clearer session milestones, start failures, fallback outcomes, and exchange order status. ([#3013](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3013))
- Buy, Sell, and Pay quotes refresh when their price lock expires, with bounded retries and an error if a new quote cannot be loaded. Expired quotes cannot be confirmed or paid. ([#3016](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3016))
- Sell and Pay orders show and verify the deposit address for the order's own network, so a Liquid payment never uses the Bitcoin address or vice versa. ([#3032](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3032))
- Reduced duplicate fiat-price requests and fixed currency changes that could display a rate for the wrong currency. ([#3022](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3022))
- When a price is unavailable, Send and Receive offer bitcoin units without a fiat equivalent; Buy, Sell, and Pay show an unavailable estimate instead of using missing or outdated rates. ([#3022](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3022))
- Confidential SEPA availability failures in withdrawals and funding now show an error and a retry action instead of silently hiding the option. Choosing Confidential SEPA for a saved recipient now requires the same virtual IBAN setup as a new recipient. Activation screens update when the exchange reports the activation, say you will be notified when ready, and offer a button to return home. Recipient and funding screens clarify the self-transfer behavior and distinguish bank-account and virtual-IBAN labels. ([#3023](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3023), [#3024](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3024), [#3025](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3025), [#3026](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3026), [#3032](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3032))
- Encrypted-vault backup and recovery reuse the verified Tor key-server connection throughout the flow, avoiding repeated connections when saving or decrypting a vault and preserving the connected flow across screens. ([#2985](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2985), included through [#3002](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3002))
- Encrypted-vault backup and recovery wait until Tor can actually carry traffic, then 5 more seconds, before contacting the key server, which avoids connection failures right after Tor starts. The connecting screen shows the Tor network as Initializing, then Ready, rather than Connected, because no connection to the server exists yet at that point. ([#3036](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3036), [#3041](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3041))
- Encrypted-vault backup and recovery make a single attempt to reach the key server instead of up to three, giving Tor 40 seconds to connect. A failed attempt shows its cause, such as a Tor timeout, an unreachable onion service, a closed Tor connection or a server error, with a short technical label for support. From the first failure, Retry tries again on the same Tor connection and New route opens a fresh one, which takes a different path through the Tor network without restarting Tor. Both buttons are disabled while an attempt runs. On first use, accepting the key-server notice no longer starts a second connection in parallel. ([#3041](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3041))
- Buy confirmations open while quotes load, display loading feedback above the form, and accommodate larger text. Buy orders appear in transaction details before wallet synchronization completes; recipient pickers and payment confirmations show loading placeholders. ([#2978](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2978))
- Bill-payment amount-limit messages preserve the precision of exchange limits. ([#2978](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2978))
- Exchange sign-in and identity-verification screens now offer an exit when their web view fails. ([#2972](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2972))
- Fixed button labels that were invisible on the dark theme, including Confirm express on the Buy acceleration screen, and made the indeterminate loading bar visible. ([#3030](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3030), [#3032](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3032))
- Payjoin now uses four servers, `pj.bullbitcoin.com`, `pj.bobspacebkk.com`, `payjoin.lab.vinteum.org` and `pj.pow.plan-b.foundation`, as payjoin directories and OHTTP relays, replacing `payjo.in`, which is shutting down. Each request goes through a relay on a different domain than its directory, trying the others if one is unreachable. HTTP redirects from relays are rejected to prevent a direct connection that would expose your IP address to the directory.
- Payjoin receiver discovery has a 30-second total budget so unavailable servers do not hold up the Bitcoin QR for several minutes.
- Expired Payjoin requests no longer produce false server outage warnings.

### Bug Fixes

- Fixed a permanent startup error ("App Init Error") that could affect users updating to 6.14.0 from 6.12.x or earlier when the first launch after the update overlapped a background task: both upgraded the wallet database at the same time and left it in a state that failed on every later launch. Affected devices recover on their first launch of 6.15.0, with no data loss. ([#3045](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3045))

### Translations

- Improved Italian translations, correcting misleading terms for funding, withdrawals, balances, fees and PIN, and keeping product names such as Lightning and Liquid untranslated. Thanks to [@loop-btc](https://github.com/loop-btc). ([#3031](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3031))
- Updated German translations. Special shout-out to [@bsn21m](https://github.com/bsn21m), who keeps the German translation up to date with every release. ([#2979](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2979), [#3017](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3017))

### Privacy Trade-off

- **Faster Payjoin status updates, with a temporary privacy trade-off**: users of the default Electrum servers already reveal their wallet's addresses to those servers during synchronization. To detect Payjoin outcomes faster, the app now also queries the original and proposed transaction IDs before broadcast. A shared server observing both participants can therefore link their Payjoin sessions, even if negotiation fails and no transaction is broadcast. Tor hides IP addresses but does not prevent this correlation. The transaction ID alone does not reveal the original transaction's inputs or outputs unless it is later broadcast as a fallback. Users running their own Electrum server keep these lookups on their own infrastructure. ([#2977](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2977#issuecomment-6279805624), included through [#3002](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3002))

### Internal Improvements

- **Payjoin 1.2.0**: updated the Payjoin library from 1.0.0-rc.8 to 1.2.0 through the published Dart bindings 0.25.1, which harden how each side validates what the other sends. ([#3033](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3033))
- **Payjoin 1.2.0, sending**: proposals that drop or reorder the sender's original inputs are now rejected before any other check. Paying a receiver that only supports BIP 78 returns an error instead of crashing in native code. ([#3033](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3033))
- **Payjoin 1.2.0, sending and receiving**: fee rates, fee arithmetic, and PSBT amounts are checked so that a crafted message can no longer overflow or crash the Payjoin engine. Endpoint URLs carrying credentials or malformed ports are rejected, and oversized or truncated directory responses return an error. ([#3033](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3033))
- **Payjoin 1.2.0, builds**: the native library is compiled from the dependency versions locked by its release and no longer records its build paths, which helps reproducible builds. The non-blocking receiver interface added in 1.2.0 is not used by the app yet. ([#3033](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3033))
- Support logs record each Tor readiness change once instead of repeating identical lines, and a missing wallet before onboarding is logged as a warning instead of an error report on every automatic sync. ([#3036](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3036))
- Embedded Tor reports readiness 5 seconds after it first says it can carry traffic, for every feature that uses it, including `.onion` Electrum and mempool servers. Every embedded Tor connection now gets a 40-second connect budget instead of the SDK's 30 seconds, and features waiting on an onion server allow 44 seconds: `.onion` Electrum servers instead of 30, and `.onion` mempool server validation instead of 5. Support logs record when Tor reported readiness and the duration and cause of each key-server attempt, with failed attempts as warnings. ([#3041](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3041))
- Every database upgrade step must now be safe to run twice, and the upgrade path is tested with two connections upgrading the same database at once. ([#3046](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3046), [#3047](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3047))
- Aligned iOS CocoaPods dependency checksums with release CI to prevent dependency-installation failures. ([#3008](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3008))
- Consolidated shared interface components in `bull_ui` across wallet setup and history, sending, exchange, network settings, backup, and PIN flows. Restored component behavior during the migration, including fee-rate precision limits, disabled PIN input during lockout or verification, bottom-sheet layout, and selection controls. Notifications now use a frosted top toast, and pending operations use shared loading feedback. ([#2845](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2845), [#2851](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2851), [#2859](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2859), [#2860](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2860), [#2861](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2861), [#2865](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2865), [#2866](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2866), [#2867](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2867), [#2870](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2870), [#2871](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2871), [#2874](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2874), [#2875](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2875), [#2883](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2883), [#2884](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2884), [#2972](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2972), [#2973](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2973), [#2975](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2975), [#2978](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2978))

---

## [6.14.0] - 2026-10-04

### Updates In Build 224

- Fixed order details staying stuck on a loading screen after successful Buy, Sell, and Pay orders. ([#2954](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2954))
- Activating a Recurring Buy no longer turns off an active Auto Buy; stopping a recurring buy, saving exchange preferences, and changing the app currency now preserve the other account preferences. The app currency is also mirrored to the exchange account when signed in and the currency is offered there. ([#2954](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2954))
- Live exchange updates now recover on their own after silent connection drops: the connection is monitored, reconnected when the app returns to the foreground, and the account state is refreshed. Limit orders also refresh with pull-to-refresh on the Exchange home screen. ([#2954](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2954))
- Limit orders: the create screen loads faster, prompts to fund the account when no balance is available, and the number pad can be dismissed on iOS. ([#2954](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2954))
- Exchange settings and default wallets now show an error when saving fails instead of a success message. ([#2954](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2954))
- Exchange account notifications and app state are no longer written to the on-device log, which can be exported for support. ([#2954](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2954))
- Fixed a long press on an input field's trailing icon opening the text magnifier. ([#2956](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2956))

### Updates In Build 223

- Fixed fiat-price loading after starting offline, retrying after connectivity returns and when refreshing wallet screens. Wallet sync errors and server warnings are now separately accessible in a swipeable carousel. ([#2933](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2933))
- Fixed back navigation through encrypted-vault flows: returning from the key flow reaches Settings, and system back follows nested flow pages. ([#2937](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2937))
- Fixed label-file import on iOS, moved file reading behind a use case while retaining the size bound, and removed the temporary picked-file copy after import. ([#2945](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2945))
- Restored French Settings search strings and updated German translations. ([#2942](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2942), [#2921](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2921))
- Pinned the merged SatoshiPortal SDK, upgrading BDK Dart from 1.0.0-rc.3 to 1.0.0 and using the SDK's locked BWK revision. Adapted Boltz restore result envelopes and Silent Payments notifications for Electrum disconnect/reconnect, chain reorganizations and invalid header checkpoints. The iOS Tor plugin now requires IPtProxy 5.6.0 instead of 5.5.1. ([#2948](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2948))
- Extracted the announcement carousel into the shared UI kit and added its catalogue preview and regression tests. ([#2933](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2933))

### New Features

- **Experimental Silent Payments**: added a Silent Payments wallet, receive and send flows, wallet scanning, and controls in Settings, gated behind Superuser and Developer modes. ([#2408](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2408), [#2879](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2879))
- **Rebuilt Tor integration**: Tor now runs as an isolated infrastructure package. Key-server connections for encrypted vault backups use isolated Tor sessions, custom onion Electrum servers route through it, transport preferences persist across restarts, and vault screens explain Tor connection progress. External SOCKS proxy routing was hardened. ([#2579](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2579), [#2580](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2580), [#2582](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2582), [#2583](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2583), [#2584](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2584), [#2585](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2585), [#2586](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2586), [#2587](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2587), [#2719](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2719))
- **AutoBuy**: automatic recurring buys can be activated from the Exchange home screen, paying out to the default Bitcoin, Lightning, or Liquid wallet, with eligibility checks before activation. ([#2855](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2855), [#2876](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2876))
- **Limit orders**: Exchange orders can be placed at a target price and tracked or cancelled from the order list. ([#2857](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2857))
- **In-app keyboard for recovery phrases**: seed entry replaces the OS keyboard with an in-app keyboard (including an enter key), keeping recovery words away from third-party keyboards; smart punctuation is disabled on the passphrase field. ([#2564](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2564), [#2699](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2699), [#2729](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2729))
- **Screen Privacy toggle**: screen-capture and app-switcher privacy protections can be controlled from Settings. ([#2693](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2693))
- **Settings search**: Settings are searchable. ([#2698](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2698))

### Security And Privacy

- Enabled asynchronous Memory Tagging Extension (MTE) on supported Android devices to detect certain native heap memory errors. A detected violation can terminate the app; devices without MTE retain their existing behavior. ([#2894](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2894))

- Kept Interac security answers out of recipient rejection logs. ([#2812](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2812))
- Kept the recovery phrase out of presentation state during the backup test. ([#2562](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2562))
- Added server domain validation, disabled for custom servers by design. ([#2427](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2427))

### Reliability And UX

- Completed the release-wide error-message sanitization with translated wallet failures across wallet creation, loading, deletion and synchronization, and updated consumers in backup/recovery, BIP85, swaps and background tasks. ([#2836](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2836))

- Added translated, sanitized error messages for transaction history and details, notes and labels, CSV export, and Payjoin original-transaction broadcast. ([#2828](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2828))

- Added translated, sanitized failure messages to startup, Receive, backup verification, recipients, labels, Exchange funding, Exchange settings, Exchange, and Settings. ([#2813](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2813), [#2806](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2806), [#2807](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2807), [#2812](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2812), [#2817](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2817), [#2820](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2820), [#2822](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2822), [#2825](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2825), [#2827](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2827))
- Moved recovery-phrase derivation off the UI isolate and reduced onboarding completion delays. ([#2815](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2815), [#2808](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2808))
- Refined the corner radius of the Settings search bar and toast messages. ([#2864](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2864))
- Replaced raw developer errors with clear, translated messages across the status check, onboarding, recurring buy, hardware-wallet signing (PSBT and Ledger), Exchange support chat, Send, Sell, Buy, Pay, and Withdraw flows. ([#2501](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2501), [#2507](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2507), [#2537](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2537), [#2514](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2514), [#2420](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2420), [#2425](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2425), [#2781](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2781), [#2784](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2784), [#2792](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2792), [#2795](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2795), [#2799](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2799))
- Withdrawal limit errors name the exact bound in the app locale, and a failed withdrawal summary can be retried in place. ([#2799](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2799))
- Reduced idle rendering work and added mobile performance benchmarks. ([#2694](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2694))
- Transaction details gained a copy button for swap order numbers, label edits now show immediately after leaving details, and the order list falls back to the Payjoin txid when needed. ([#2702](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2702), [#2706](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2706), [#2696](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2696))
- The Buy success screen can open the order details. ([#2695](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2695))
- Restyled wallet deletion prompts as bottom sheets, and kept numeric input fields to a single line. ([#2691](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2691), [#2689](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2689))
- Improved log diagnostics and the in-app log viewer. ([#2753](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2753))
- Reviewed English source strings and German translations, standardized ellipses, and restored translated Tor settings search keywords across locales. ([#2854](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2854), [#2853](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2853), [#2904](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2904))
- Updated German translations. ([#2727](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2727), [#2810](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2810))

### Bug Fixes

- Fixed the physical backup verification screen getting stuck on a spinner while the selected wallet loads or when no wallet is available. ([#2909](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2909))
- Made the Exchange scam-warning sheet scrollable on small screens and with longer translations, keeping the consent checkbox and continue button accessible above the bottom safe area. ([#2915](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2915))
- Restored access to Tor settings from Settings and search. ([#2904](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2904))
- Fixed bottom-sheet content overflowing rounded corners and aligned legacy toast corners with the design system. ([#2907](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2907), [#2903](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2903))
- Limit orders preserve the latest payout destination when asynchronous wallet or address lookups complete. ([#2886](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2886))
- Verified encrypted secure-storage writes before selecting the fresh-install storage backend, preserving the fallback when Android cipher initialization fails. ([fc135cfc3](https://github.com/SatoshiPortal/bullbitcoin-mobile/commit/fc135cfc36f4f0797f784d9b772a3286ae7abd30))
- Retained Payjoin ownership fragments in the 6.14.0 release. ([#2889](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2889), [#2890](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2890))
- Prevented duplicate Exchange funding link launches on repeated taps. ([#2820](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2820))
- Improved SeedSigner compatibility: older exports without network info are classified correctly, combined PSBTs are finalized before broadcast and incomplete ones rejected, watch-only imports report network mismatches and duplicates with clear messages, and the import instructions were updated. ([#2872](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2872))
- Fixed Interac e-transfer withdrawals overriding the security question and answer. ([#2829](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2829))
- Send reports insufficient funds when the fee does not fit, and rejects coins that became unavailable before broadcast. ([#2741](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2741), [#2782](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2782))
- Fixed manual coin selection and the RBF toggle, and corrected RBF fee handling with better Electrum connectivity checks in Settings. ([#2473](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2473), [#2736](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2736))
- Fixed Lightning address validation in Send. ([#2125](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2125))
- QR imports accept fountain parts with a sequence number above the sequence count. ([#2700](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2700))
- The transfer screen pops back instead of closing the app. ([#2730](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2730))
- Recipients tolerate missing SINPE owner names. ([#2541](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2541))
- Kept keyboard focus on the recovery phrase entry on desktop. ([#2750](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2750))

### Under The Hood

- Extracted public feature boundaries for recipients and default wallets, and moved the bitcoin price into its own core module. ([#2831](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2831), [#2835](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2835), [#2846](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2846))
- Added contribution gates and PR lifecycle automation, CI fixes for readiness checks and formatting, versioned iOS store artifacts, and translation-tooling improvements. ([#2740](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2740), [#2742](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2742), [#2744](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2744), [#2798](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2798), [#2728](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2728), [#2442](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2442))

### Important Upgrade Note

- The support-assisted swap-rescue changes that shipped only in the 6.13.2–6.13.4 internal builds are not part of this release; they ship with the upcoming swap engine release. If you were given an internal build by the Bull Bitcoin team, check with support before updating.

---

## 6.13.1 - 2026-08-27

### Fixed

- Fixed coin control so regular sends, MAX/drain, and transfers spend only the selected coins, reject stale or unavailable selections before broadcast, and show actionable frozen-balance and insufficient-selection errors. ([#2766](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2766))
- Fixed fee shortfalls in swaps and enabled Payjoin retries.
- Fixed Passport UR fountain decoding.
- Fixed Receive QR codes retaining Payjoin after the toggle is turned off.
- Fixed RBF fee prefill.
- Fixed Back navigation and transaction details for swaps.
- Fixed Payjoin and order lookup/listing, including copying the order number.
- Fixed stale Send payment-request parsing.
- Kept mnemonics out of state and preserved exact passphrase punctuation.

---

## [6.13.0] - 2026-08-13

### New Features

- **Temporary replacement for unavailable Boltz swaps**: Lightning sends, Lightning receives, Bitcoin ↔ Liquid transfers, and automatic Liquid-to-Bitcoin transfers now use a temporary replacement service so these flows remain available while Boltz is unavailable. Orders are persisted before funds move, interrupted broadcasts can resume safely, duplicate creations are prevented, and completed swaps appear in transaction history with their labels. ([#2563](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2563))
- **Payjoin across wallet and Exchange flows**: Payjoin can be enabled for Bitcoin sends and receives, with configurable minimum amounts and session lifetimes. Supported Buy payouts and Sell/Pay payins can negotiate Payjoin, while recovery and fallback handling keep interrupted sessions safe. ([#2499](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2499), [#2509](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2509), [#2545](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2545))
- **Liquid UTXO consolidation**: Liquid wallets approaching the confidential-transaction input limit now show a warning and offer a guided self-transfer that consolidates UTXOs before a normal send can fail. ([#2465](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2465))
- **Checksum-aware recovery phrase entry**: The final BIP39 word now offers checksum-valid suggestions while preserving safe auto-completion behavior. Recovery entry also received better inline validation, lower rebuild cost, secret-safe errors, and screen-capture protection. ([#2551](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2551))
- **BTC Map**: A themed BTC Map is available from Settings without requesting device location. Navigation is restricted to BTC Map hosts. ([#1461](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1461), [#2411](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2411), [#2423](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2423))
- **Home update warning**: The wallet now shows a dismissible warning on the home screen when the swap API reports that the app must be updated. ([#2563](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2563))
- **Liquid risk information**: Liquid wallet and Liquid-backed Lightning receive screens now link to a clear disclosure covering custody, privacy, fees, and automatic transfers. ([#2253](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2253))

### Security And Privacy

- Hardened transaction review and broadcast so cached payloads are invalidated when payment details change, hardware-signed transactions are checked against the reviewed transaction, and replacement-service payins are verified against their pinned address and amount. ([#2578](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2578), [#2669](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2669))
- Enforced PIN retry cooldowns across restarts and added PIN re-authentication before revealing all recovery phrases. ([#2578](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2578))
- Added a warning before sending to an unconfidential Liquid address. ([#2578](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2578))
- Strengthened wallet and label imports with private-key rejection, network and descriptor checks, duplicate detection, ownership validation, and orphan-seed cleanup. ([#2324](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2324), [#2325](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2325), [#2669](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2669))
- Hardened Electrum, fee, and mempool connections with stricter certificate, URL, timeout, redirect, and Tor handling. ([#2557](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2557), [#2669](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2669))
- Hardened QR, UR, BBQR, BIP21, PSBT, transaction-parent, and label parsing against malformed or mismatched input. ([#2669](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2669))
- Reduced sensitive information in logs and error reporting, protected additional secret screens from capture, and sanitized Exchange support attachment filenames. ([#2578](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2578), [#2669](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2669))
- Bounded unattended swap refund and Payjoin receiver fees. ([#2561](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2561))

### Reliability And UX

- Payjoin sessions now recover after restarts, serialize competing operations, expire cleanly, and avoid duplicate or conflicting broadcasts. Exchange-linked Payjoins retain accurate transaction amounts and labels.
- Replacement-service swap records preserve their original payment contract through refreshes, funded failures remain visible and reconcilable, and transaction details update atomically.
- Buy, Sell, and Pay flows received lifecycle, fee-selection, price-lock, and duplicate-settlement fixes.
- Wallet deletion no longer leaves an orphaned seed that blocks importing the same recovery phrase again. ([#2324](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2324), [#2325](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2325))
- Startup failures can share or export logs as a file. ([#2565](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2565))
- Shorter Liquid and Lightning wallet labels reduce card overflow for large fiat values. ([#2292](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2292), [#2467](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2467))
- Removed unsafe or broken external links from watch-only and Coldcard import screens. ([#2554](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2554))
- Filled the translation backlog present at the time of the localization audit across all 26 non-English locales and repaired missing placeholders and untranslated copies. Newer strings may still use the normal English fallback until translated. ([#2463](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2463))

### Important Upgrade Note

- Android installations from the pre-v5 Hive-storage era no longer attempt the removed legacy migration. Before startup, the app shows a protected backup screen with every recoverable phrase and passphrase, then instructs the user to reinstall and recover. Current installations are unaffected. Do not uninstall before completing the displayed backup. ([#2559](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2559))

### Under The Hood

- Upgraded to Flutter 3.44.9 and Dart 3.12.2. ([#2670](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2670))
- Extracted the Payjoin engine, persistence, and public contract into the `bull_payjoin` workspace package and added a shared `primitives` package. ([#2545](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2545))
- Added database schema 14 for announcement dismissals and replacement-service swap orders. Payjoin sessions and policy use their own `payjoin.sqlite` database.
- Removed the unreleased experimental Ark implementation and its dependency. No user migration is required. ([#2561](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2561))
- Strengthened reproducible Android builds, dependency pinning, format enforcement, and CI verification. ([#2418](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2418), [#2419](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2419), [#2436](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2436))
- Added a protected App Store Connect build/upload pipeline and aligned Android and iOS on version `6.13.0+213`. ([#2591](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2591), [#2674](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2674))

---

## [6.12.6] - 2026-08-13

_Internal prerelease for users explicitly assisted by the Bull Bitcoin team._

### Bug Fixes

- Hardened Boltz restore handling so skipped swaps are reported for support-assisted rescue. This build was not intended as a general update. ([release](https://github.com/SatoshiPortal/bullbitcoin-mobile/releases/tag/v6.12.6))

---

## [6.12.5] - 2026-08-05

_Internal prerelease for users explicitly assisted by the Bull Bitcoin team._

### Bug Fixes

- Added swap-pipeline diagnostics for support-assisted investigation of unclaimed swaps. This build was not intended as a general update. ([release](https://github.com/SatoshiPortal/bullbitcoin-mobile/releases/tag/v6.12.5))

---

## [6.12.4] - 2026-07-24

### Bug Fixes

- Fixed an iOS startup failure when the app was opened before the device had been unlocked after a restart. The app now waits and retries after unlock instead of remaining on the startup error screen. ([#2503](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2503))
- Startup failures are now recorded in app logs for easier diagnosis. ([#2503](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2503))

---

## [6.12.3] - 2026-07-21

_Internal diagnostic prerelease._

### Bug Fixes

- Added file export to the startup error screen so support logs can be recovered when normal app startup is unavailable. ([release](https://github.com/SatoshiPortal/bullbitcoin-mobile/releases/tag/v6.12.3))

---

## [6.12.2] - 2026-07-08

### Bug Fixes

- Fixed Liquid wallet cache cleanup treating the wallet cache directory as a file, which could leave stale LWK state behind. ([#2444](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2444))
- Added the iOS location usage description required when a website opened in the in-app browser requests geolocation; the app itself does not collect location. ([#2415](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2415))

---

## [6.12.0] - 2026-07-05

_This release corresponds to the internal "Rolling Elephant" development cycle._

### New Features

- **Coins (UTXO) view**: See every unspent output in a Bitcoin wallet — amount, label, keychain, and confirmation status — from a new "Coins" entry on the wallet screen. Sort and filter your coins, then freeze any you don't want to spend; frozen coins are excluded from every transaction until you unfreeze them, and the freeze survives app restarts. Built on the new `bull_ui` design system. And when a payment can't be covered by your spendable balance but you hold frozen coins, the "not enough balance" error now names the frozen amount and points you to Manage coins to unfreeze, instead of a dead end. ([#760](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/760), [#2304](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2304), [#2337](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2337))
- **Coldcard NFC**: Import a Coldcard Q or Mk4 wallet and sign transactions over NFC — a tap instead of finicky QR scanning. ([#1544](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1544), [#2224](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2224))
- **BitBox02 Nova over Bluetooth**: The BitBox02 Nova now works on iOS via BLE, lifting the previous Android-only restriction. Pairing, import, signing, and address verification are shared across USB (Android) and Bluetooth (iOS), with clear handling of Bluetooth permission and availability errors. The BitBox02 is also no longer feature-gated — it's available to all users. ([#2323](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2323), [#2388](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2388))
- **Sub-1 sat/vByte fees**: You can now set fee rates below 1 sat/vByte (e.g. 0.5) to take advantage of low-mempool conditions. Fractional rates are stored losslessly in BDK's native unit, Bitcoin fee presets are sourced from mempool's precise endpoint (with a fallback for self-hosted servers), and the fee shown in the preview is now the exact fee of the transaction that gets broadcast. A live relay-minimum floor prevents building a transaction the network won't accept. ([#2133](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2133), [#2199](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2199))
- **Swap recovery via mnemonic**: Swap secrets (including the preimage) are now derived deterministically from a standardized path, so stuck or orphaned swaps can be restored through Boltz's `restore` endpoint by sharing the master xpub. This aligns Bull with the new Boltz swap-mnemonic standard and lays the groundwork for reliable swap recovery. ([#2282](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2282), [#2138](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2138), [#2316](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2316))
- **Export logs as a file**: Share app logs as a file attachment instead of copy-pasting, making it practical to send large logs to support. ([#2194](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2194), [#2317](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2317))

### Exchange & Payouts

- **Funding blocked for restricted users**: Users in the `RESTRICTED_FULL` or `RISK_PROHIBITED_COUNTRY` groups can no longer proceed through the funding flow in the app, matching the gating already enforced by the web exchange (BBX). Part of the wider effort to align mobile KYC gating with BBX across all jurisdictions. ([#2385](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2385), [#2393](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2393), see [#2262](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2262))
- **Staging exchange access restored (dev/testnet)**: The staging exchange basic-auth credentials are now stored and read from the database, so testnet mode can reach the exchange again under dev mode. ([#2291](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2291), [#2310](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2310))
- **Clearer funding option label**: Updated a funding option label for clarity. ([#2298](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2298))

### Bug Fixes

#### Sending & Receiving
- Lightning invoice memos are now displayed on the send confirmation screen instead of being parsed and dropped. ([#2189](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2189), [#2309](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2309))
- Sending a BOLT11 invoice below the Boltz swap minimum now shows a specific, actionable error on the address screen instead of the generic "Something went wrong". ([#2321](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2321), [#2322](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2322))
- Fixed the recipients page getting stuck on an infinite loading spinner. ([#2305](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2305), [#2336](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2336))
- The QR scanner now handles non-standard BIP21 and donation URIs: `%40`-encoded Lightning addresses are decoded, LNURLs are extracted from non-standard URIs, and unrecognized QR codes now show a clear "unsupported format" error and dismiss the scanner instead of hanging. ([#2202](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2202), [#2300](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2300))

#### Swaps
- Reverse-swap claim fees are now pinned, and stored claim fees are always used for send-exact-amount, so preview and broadcast stay consistent. ([#2388](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2388), [#2400](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2400))
- Swap-review pass: the send flow's swap status watcher now uses a live database watch, Lightning receive shows a loading shimmer during load, and the confirmation screen aligns the invoice with a copy button and a copyable swap ID. Also floors the claim fee at the relay minimum, adds proper watcher teardown, and fixes several send-flow fee edge cases (preserving lockup fee, tx-fee fallback, confirm-amount flash). ([#2290](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2290))

#### Wallet Sync
- The pull-to-refresh spinner now stays visible until every chain (Bitcoin, Liquid, swaps) has finished syncing, instead of releasing after Bitcoin alone. ([#2386](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2386))
- The wallet-card sync bar is now visible in light theme. ([#2387](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2387))

#### UI & Layout
- Added missing back arrows to the RecoverBull "connecting" and vault-selection screens. ([#2335](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2335))
- Fixed invisible snackbar text in dark mode. ([#2329](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2329), [#2343](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2343))
- Fixed unreadable colors in the encrypted-vault (Google Drive) delete confirmation dialog in dark theme. ([#2257](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2257), [#2260](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2260))

#### Stability
- Fixed a startup crash — `Bad state: Content hash on Dart side ... is different from Rust side` — caused by a stale prebuilt native library. `bull_sdk` now pins Boltz and LWK to their reproducible v0.5.0 tags instead of moving branches to prevent recurrence. ([#2401](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2401))
- Fixed a QR scanner crash on iOS caused by symbol stripping (`STRIP_STYLE = non-global`), and added the iOS location-permission description required when a website opened in the in-app browser requests geolocation — the app itself never collects location. ([#2402](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2402))

#### Error Messages
- **User-facing error sanitization**: Established a repo-wide pattern that keeps raw exception text, node rejection reasons, and BDK/Electrum/NFC internals out of the UI — replacing them with clear, localized messages. Rolled out across backup settings, RecoverBull, Bitcoin price, seed view, Electrum settings, mempool settings, BIP85 entropy, replace-by-fee, and mnemonic import. ([#1895](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1895), [#2293](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2293), [#2328](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2328), [#2330](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2330), [#2331](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2331), [#2332](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2332), [#2334](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2334), [#2339](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2339), [#2342](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2342), [#2344](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2344), [#2346](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2346))

#### Translations
- Simplified Chinese: word fixes. ([#2308](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2308))
- German: translation updates. ([#2263](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2263), [#2345](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2345))
- Spanish: shortened the auto-transfer settings label so it fits. ([#2278](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2278), [#2284](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2284))

### Under the Hood

_Developer-facing changes with no direct user impact._

- **Back to official bdk-dart**: Switched the `bdk_dart` dependency from the `i5hi/bdk-dart` fork back to the official `bitcoindevkit/bdk-dart` (`1.0.0-rc.2`), updated call sites to the upstream `NetworkKind` API, and removed the now-obsolete `dependency_overrides`. ([#2389](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2389))
- **Migrations collapsed**: Folded the accumulated database migrations into a single 12→13 step. ([#2338](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2338), [#2383](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2383))
- **`bull_ui` design-system package**: Introduced a standalone `bull_ui` package with official-theme foundation tokens and duplicated core widgets, plus a Widgetbook v3 component catalogue in CI. This is the foundation the new Coins view is built on. ([#2302](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2302))
- **Flutter 3.44 migration**: Migrated to Flutter 3.44.1 / Dart 3.12.1 (FVM 4.1.0, Android Kotlin/DSL compat flags, `font_awesome_flutter` 11.0.0), then bumped to Flutter 3.44.2 with FVM versions aligned across CI and images and more robust devcontainer/reproducible-build tooling. ([#2271](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2271), [#2318](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2318))
- **Architecture docs & Melos skeleton**: Consolidated architecture documentation (datasource→repository→usecase→bloc layering, contributor onboarding) and a Melos monorepo skeleton, routing analysis through a single `make analyze` entry point. ([#2276](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2276))
- **Localization cleanup**: Removed dead localization keys from non-English ARB files. ([#2285](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2285))
- **Devcontainer Wayland forwarding**: Fixed Wayland socket forwarding via the host `XDG_RUNTIME_DIR`. ([#2303](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2303))
- **GitHub Actions modernization**: Version bumps, supply-chain and least-privilege hardening, SHA-pinned third-party actions, faster pre-commit hook (runs analysis only on staged Dart files), and commit-SHA-tagged build artifacts. ([#2395](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2395), [#2392](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2392))
- **Per-OS devcontainers**: Split `.devcontainer` into self-contained `linux/` and `macos/` configs so it can start on Apple Silicon (via Rosetta) as well as Linux. ([#2307](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2307))
- **Crash-cache → issues sync**: New manually-dispatched workflow that turns the latest app version's reported crashes into GitHub issues, deduplicated by fingerprint. ([#2347](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2347))
- **CI reliability**: Free disk space before analyze/test to avoid "No space left on device" ([#2311](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2311)), and fixed intermittent libgit2 SSL failures during container cargo fetches ([#2320](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2320)).
- Version bumps to 6.12.0. ([#2382](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2382), [#2390](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2390))

---

## [6.11.1] - 2026-06-09

### Exchange & Payouts

- **Funding flow aligned with the web exchange**: Reworked funding methods and error handling to match bb-exchange — the titles, error codes, and backend messages shown during funding now mirror what the web exchange returns, so failures are consistent and understandable across platforms. ([#2272](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2272), [#2258](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2258))

---

## [6.11.0] - 2026-06-08

### New Features

- **Export transaction history to CSV**: Download your full transaction history (on-chain, Liquid, Lightning, swaps, payjoin) as a CSV file filtered by date range. ([#1363](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1363))
- **Payment descriptions**: Add a note to any payment so you remember what it was for. ([#1453](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1453))
- **Clearer broadcast screen**: Before broadcasting, the confirmation screen now shows receiving address, change address, amounts, and fees — even for hardware wallet transactions. Addresses and txids are expandable and copyable with links to a block explorer. ([#1247](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1247))
- **Automatic swap claim retries**: The "Retry Swap Claim" button is gone. The app now retries automatically in the background. ([#2134](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2134), [#1912](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1912))
- **Swap expiry reminder**: A warning now reminds you to complete swaps within 24 hours to avoid automatic refunds. ([#2119](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2119))
- **Smarter wallet sync**: The wallet syncs automatically when you open the app or return to the home screen, with a visible loading indicator instead of misleading zeros. ([#2132](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2132), [#2222](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2222), [#1409](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1409))
- **Electrum server reliability**: Your custom Electrum server is always used when configured. Health checks now test actual operations, not just ping. If your primary server fails, the app falls back to alternatives and tells you clearly. ([#1992](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1992), [#2000](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2000))
- **Done button on iOS keyboards**: Number keypads now include a Done button across send, receive, buy, sell, swap, fee, and settings screens. ([#2188](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2188))
- **Top-aligned dismissible notifications**: In-app notifications now appear at the top and can be swiped away in any direction.
- **Linux desktop (experimental)**: Bull Bitcoin Wallet can now run on Linux. Early preview for testers. ([#2171](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2171))
- **Android beta channel**: Install a separate "Bull Beta" app with distinct branding to test upcoming features without affecting your main wallet.
- **Reproducible builds progress**: Continued work toward fully reproducible builds for WalletScrutiny verification. ([#1390](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1390))

### Exchange & Payouts

- **Light/limited KYC users unblocked**: Users with light or limited verification can now use the exchange in Canada, Costa Rica, Argentina, and Europe. Previously only CAD accounts worked with limited KYC. ([#2195](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2195))
- **Funding methods fixed**: Resolved broken funding flows for Argentina bank transfer ([#2181](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2181)), Canada online bill payment ([#2182](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2182)), Costa Rica SINPE MOVIL ([#2184](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2184)), and corrected European SEPA subtitles and limits ([#2183](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2183)).
- **SINPE validation improved**: Phone numbers are validated immediately with clearer errors instead of waiting until you tap Next. ([#2104](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2104))
- **Recipient ID labels clarified**: ID fields in the payout flow now specify they refer to the recipient, not the sender. ([#2052](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2052))
- **Sell flow null error fixed**: Resolved a crash in the sell flow caused by a null reference. ([#2113](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2113))
- **Order API reliability**: Added timeout and null safety to order API calls to prevent hangs. ([#2099](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2099))

### Bug Fixes

#### Sending & Receiving
- Cold wallet selection no longer silently reverts to the hot wallet when entering an amount. ([#1918](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1918))
- Fixed "Build failed (amount mismatch)" error when sending max balance via on-chain swap (L-BTC to BTC). ([#1735](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1735))
- On-chain receive now correctly uses the exact amount you requested. ([#1832](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1832))
- Expired Lightning invoices are detected and rejected before you attempt to pay.
- Failed broadcasts now show clear error messages with pinned action buttons.
- Importing an already-existing mnemonic now warns you instead of silently replacing the default wallet. ([#1783](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1783))
- Removed "adjustment" from transaction filters. ([#1960](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1960))

#### Swaps
- Changing the source wallet in a swap now correctly switches the destination wallet. ([#1939](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1939))
- Autoswap active indicator now appears correctly on the home screen. ([#2196](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2196))

#### QR Codes & Hardware Wallets
- PSBT QR codes are now readable by Jade hardware wallets in dark mode. ([#1917](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1917))
- Lightning invoice QR codes are now uppercase for better scanner compatibility. ([#2049](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2049))

#### UI & Layout
- Send and Receive buttons stay visible at the bottom of home and wallet screens. ([#2143](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2143), [#2191](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2191))
- Fixed dark text on dark background across multiple screens. ([#1931](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1931), [#2053](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2053), [#1965](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1965))
- Payjoin status in the list now matches the detail view. ([#2135](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2135))
- Fixed startup screen button error and grammar. ([#2116](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2116))

#### Translations
- Spanish: filled missing translations across multiple screens. ([#2051](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2051))
- Simplified Chinese: improved wallet, payment, onboarding, backup, and deletion screens.
- German: updated throughout.
- Hinglish: now correctly resolves to hi_Latn.

---

## [6.10.6] - 2026-05-18

### Bug Fixes

- **iOS background tasks now actually execute**: Registered Flutter plugins in the workmanager background isolate via `WorkmanagerPlugin.setPluginRegistrantCallback`. Without this, every iOS background fire (`bitcoin-sync`, `liquid-sync`, `swaps-sync`, `logs-prune`) crashed at plugin init with `Unable to establish connection on channel: dev.flutter.pigeon.shared_preferences_foundation.LegacyUserDefaultsApi.getAll` because the background `FlutterEngine` started with an empty plugin registry. Periodic syncs now run for the first time.
- **No more "App Init Error -25308" on iOS**: Closed every pre-first-unlock keychain-read surface on iOS startup. The legacy Hive box opens lazily — the keychain read for its encryption key now fires only when a v4/v5 migration path actually needs old data, instead of eagerly during DI bootstrap; previously, every iOS pre-warmed app spawn (which runs `application:didFinishLaunchingWithOptions:` before the user has unlocked the device since boot) crashed app init with `errSecInteractionNotAllowed`. The Future cache self-clears on failure so a later post-unlock attempt succeeds. iOS additionally short-circuits three legacy paths entirely on platforms that never shipped them: the Hive datasource, the fss9/fss10 hybrid probe in `StorageLocator` (Android-only — ESP is `androidx.security.crypto`), and the legacy version-marker check in `RequiresMigrationUsecase`. Android is the only platform that ever shipped a v0.1–v0.4 BULL build, so no install on iOS/macOS/web/Linux/Windows can hold a legacy version marker or Hive data and the eager keychain reads were dead work.
- **Keychain-locked state no longer conflated with "seed missing"**: The iOS keychain error `-25308 / errSecInteractionNotAllowed` is now mapped to a typed `KeychainLockedException` at the secure-storage datasource layer (both fss10 and the legacy fss9 paths). The seed datasource explicitly rethrows it before its `SeedNotFoundException` fallback, preventing a transient pre-unlock failure from being mistaken for a missing wallet seed and triggering destructive recovery flows downstream.
- **No more "App Startup Error" / "Contact support" screen on iOS pre-warm**: `AppStartupBloc` now catches `KeychainLockedException` specifically and stays in the loading state (splash screen) instead of emitting `AppStartupState.failure`. The bloc registers as a `WidgetsBindingObserver` and re-dispatches `AppStartupStarted` on `AppLifecycleState.resumed` — which only fires after the user has unlocked the device since boot. Result: a pre-warmed app that hit the locked keychain at boot transitions cleanly to the success state the first time the user opens the app, instead of leaving them stuck on the error screen.
- **Logs no longer interleave between foreground and background isolates**: Main and workmanager isolates now write to separate files (`bull_logs.tsv` and `bull_background_logs.tsv`). When iOS spawns the app process to fire a periodic task, both engines can be alive simultaneously inside the same process; previously their concurrent writes to a single TSV file tore log lines mid-string. The log viewer and share/export paths merge both files by timestamp on read, so the user-visible behavior is unchanged. Additional flush points were added around the foreground crash zone-guard, the BG isolate's task return path, and `inactive`/`hidden`/`paused` lifecycle transitions so log lines reach disk before any abrupt teardown. Each isolate prunes its own file (cross-isolate prune was rejected to avoid `writeAsString`-vs-`IOSink.flush` races that would destroy the most recently buffered BG lines).
- **`Unknown Background Task` on iOS BG fire**: `BackgroundTask.fromName` now accepts both the Android short name (e.g. `logs-prune`) and the iOS BGTaskScheduler identifier (e.g. `com.bullbitcoin.mobile.logs-prune-id`). `workmanager_apple` forwards the full reverse-DNS identifier while `workmanager_android` forwards the short task name, an asymmetry that previously aborted iOS BG dispatch on the first fire.
- **SQLite "database is locked (code 261)" on BG isolate startup**: Set `PRAGMA busy_timeout` BEFORE `PRAGMA journal_mode = WAL` in both the main-isolate and BG-spawned drift connection setups. The busy handler is connection-scoped (see `sqlite3_busy_timeout`); installing it second meant the WAL-mode flip itself had no retry window and returned `SQLITE_BUSY_RECOVERY` (extended errno 261) when the other isolate held the file at open time. The 2000ms timeout itself is unchanged — only the ordering was wrong.

---

## [6.10.1] - 2026-05-17

### New Features

#### Wallet & Storage
- **FSS hybrid storage strategy** — Flutter secure storage hybrid strategy without migration; better handling of FSS10 migration failure on Android with fallback to legacy storage. Switched to a fork of `flutter_secure_storage` (10.0.0) that improves Android migration reliability by creating backups before migrating secure storage, and improves iOS background task access.
- **New onboarding/startup wizard**
- **Ledger hardware wallet support** — now accessible without requiring superuser privileges
- **Electrum timeout and retry** via bdk-dart
- **Increased Electrum stopGap** — now allows values up to 5000

#### Exchange
- **Colombia (COP) deposits** — new COP payment link deposit flow
- **SINPE receipt on tx details** — reusable card on success + details screens
- **Enhanced exchange settings menu** — new functional screens: Recipients, Transactions, Default Bitcoin Wallets, App Settings, Secure File Upload, Statistics
- **Transaction filters** — added missing order type filters (Withdraw, Pay, Funding, Reward, Refund, Balance Adjustment) to exchange transactions page
- **Email notifications toggle** — enable/disable email notifications in App Settings
- **Secure file upload** — KYC document upload screen with status indicators (Upload, In Review, Accepted)
- **Trading statistics dashboard** — buy/sell ratio, trade volumes, trade counts, average prices, and biller statistics
- **Preferred currency improvements** — exchange home handles empty balance currency; deposit/withdraw/pay screens default to preferred currency
- **Announcement banner improvements** — truncated descriptions with ellipsis; tap to open full details in a bottom sheet
- **Scam consent warning** — explicit consent required before funding exchange account

#### Real-time & Notifications
- **Real-time WebSocket notifications** — balance, KYC status, and group membership updates arrive instantly instead of polling every 5 seconds
- **Real-time support chat** — support messages appear immediately via WebSocket push

#### UX
- **Pull-to-refresh on wallet home** — can be triggered from anywhere on the screen
- **Backup warning overlay** — bottom sheet hard escalation warning for backup when wallet has funds and no backup is detected
- **Close button on broadcasting screen** — added since the app no longer auto-progresses when autosync is disabled

#### Privacy & Payjoin
- **Randomized OHTTP relay selection** — relay randomly selected per payjoin call via `Random.secure()` to prevent network fingerprinting
- **Payjoin self-transfer detection** — detects self-spent transactions and shows a "Self-transfer" row on confirmation; self-spends bypass payjoin

#### Internationalization
- **11 new languages** — Arabic, Bulgarian, Bengali, Czech, Greek, Persian, Hindi, Korean, Brazilian Portuguese, Thai, Turkish
- **Detailed German translations** — community contributions from @bsn21m
- **Updated translations** for new warning and wizard pages

#### Observability
- **Opt-in error reporting** — optional, self-hosted Sentry (disabled by default) — only collects error reports and stack traces, no telemetry, no IP.
- **Detailed Sentry configuration** to ensure user privacy
- **No app restart required** after providing Sentry consent

#### Removed / Changed
- Removed Boltz testnet support
- Removed Recoverbull sync page
- Server status page now makes more realistic calls

### Bug Fixes

#### Wallet Core
- **Address index issue** — fixed via update to bdk-dart (bdk 2.0)
- **Crash for unknown script transactions**
- **Prevent duplicate mnemonic import**
- **Mnemonic import freeze/crash**
- **Capital letters in mnemonic** — no longer accepted (was causing errors)
- **Correct Testnet electrum URLs**
- **LWK database initialization** — fixed Liquid wallet database init issues
- **Spam create wallet on startup**
- **Startup lag** — fixed lag during wallet and seed loading on startup
- **Startup error screen** — gracefully handles and displays startup failures instead of freezing
- **Always ensure both instant and secure wallet are created** — should be atomic
- **Seed fetch retry logic** — added retry mechanism with exponential backoff (up to 5 attempts) when fetching seeds from secure storage to prevent false "Seed Not Found" errors during app startup

#### Swaps
- **Swap status recovery** — added automatic outspend checks for swaps stuck with 'missing-or-unspent' errors during claim/refund broadcast to correctly update swap status
- **Swap watcher race condition** that could cause status update issues
- **MRH swap** — uses transaction ID to fully resolve as a swap transaction
- **Swap flow wallet autoselect** — prevents self-spends or same-network sends in the transfer flow
- **Amountless invoice handling** — throws a more descriptive error for amountless invoices on swaps
- **Background tasks cleanup** — removed unnecessary background tasks causing unexpected swap states and LWK db corruption
- **Autoswap update fix** — fixed issues from previous autoswap implementation
- **Autoswap notice/warning fixes**
- **Testnet fix for recoverbull**

#### Send / Receive
- **LN receive success screen crash** fixed
- **Insufficient balance navigation** — Continue on send amount page with insufficient funds no longer navigates to confirm page
- **Sell/Pay flow** — fixed "Could not fetch fees" bug
- **Route unauthenticated users to login** via buy/sell/withdraw

#### Backup & Security
- **Physical backup verification** — fixed backup test status not updating after completing verification
- **Backup-before-PIN safety gate**
- **Backup completion flow via FSS Warning** — after completing a backup, the warning lands directly on the "Reinstall" title instead of flashing "Backup and Reinstall"
- **Backup wallet warning on home** now updates correctly after a backup is complete
- **"Vault created successfully" snackbar** no longer covers the "Test Recovery" button

#### Exchange
- **Exchange statistics** — linear progress indicators, integer trade counts, currency conversion, thousands separators
- **CA KYC sell limit** — enforced $999 CAD buy/sell limit for Canadian users with limited KYC
- **Argentina recipients**
- **Routing to support via "Get Help"**
- **Support chat attachments** — improved image picker with better permission handling and clearer errors
- **WebSocket reconnect loop** — fixed infinite reconnect loop for unauthenticated users
- **Exchange login screen** — minor UI enhancements to exchange login screen and bottom navigation bar

#### Pricing & DCA
- **Price graph refresh** — users can now manually reload Bitcoin prices if automatic loading fails
- **DCA confirmation text color** in dark mode
- **DCA UI fixes**

#### Labels & Persistence
- **Labels feature refactor** — complete architecture refactor with database migration v11→v12; fixed upsert constraint failures, SQLite concurrency, and multiple related issues
- **Transaction note persistence**
- **SQLite migration safety** — catch blocks around label migration to prevent crash on failure

#### Network / Connectivity
- **Custom mempool server** — SSL toggle (auto-detected from URL), improved URL parsing/normalization, server status indicators, dark mode fixes, and hidden service support via Orbot
- **Recoverbull Orbot detection** — checks if Orbot is actually running on port 9050 instead of relying on user settings, preventing Tor-over-Tor errors

#### Input & Keyboard
- **iOS price input keyboard** — fixed to show correct number pad with decimal settings
- **Keyboard lag** — fixed lag when importing mnemonic passphrase or typing in label input fields

#### Theming
- **Dark theme fixes** — QR code backgrounds, PSBT flow, exchange logout sheet, Recoverbull button, custom Electrum server widget, exchange home KYC status card
- **PIN light theme readability**
- **Custom fee dark mode**
- **Light mode exchange banner**
- **Delete logs** dark mode fix
- **Swap fees** dark/light mode and text color fixes
- **Storage warning screens** dark mode background now matches the wizard
- **Fade-to-background gradient** no longer covers the title/description above the button
- **Pull to sync** loader no longer lands behind the Bull logo

#### Wizard / Onboarding Polish
- Removed translation bottom warning sheet in wizard
- Replaced next button with inline YES / NO continue button in the wizard (reporting program)
- Transparent chrome so small screens can see there is more to scroll

#### iOS
- **iOS Sentry fix** — fixed missing Sentry CocoaPod dependency that prevented error reports from being captured on iOS

### Dependencies
- **Updated dependencies** — boltz-dart and satoshifier-dart updated to latest versions

---

## Previous Releases

For release history prior to v6.10.1, please refer to the [GitHub Releases](https://github.com/SatoshiPortal/bullbitcoin-mobile/releases) page.
