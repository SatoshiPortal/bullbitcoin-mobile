# Changelog

All notable changes to Bull Bitcoin Mobile will be documented in this file.

---

## [27.01.0] - Unreleased

> ⚠️ **Android installs that never migrated to the new secure storage, including 6.5.2-era and pre-v5 "BULL" 0.x installs.** Back up every recovery phrase and any passphrase before updating; on pre-v5 installs, the legacy recovery screen in 6.13.0–6.15.0 also shows the passphrases. Instead of opening your wallet or setup, 27.01.0 opens a read-only rescue: enter your old PIN, reveal every phrase, then uninstall, reinstall and restore. Nothing is migrated, and local data such as labels is lost with the reinstall. If a phrase or the storage cannot be read, or you no longer know the PIN, do not uninstall; contact support. The 27.01.0 rescue never displays a passphrase: if a wallet has one, you need to have written it down separately and to enter it in addition to its words. ([#2976](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2976), [#3570](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3570), [#3578](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3578))

> ⚠️ **Only proven mainnet wallets are imported into the new storage.** Testnet and Regtest wallets, and wallets whose network cannot be proven, stay preserved in the legacy database and keychain but do not appear after the update; an install with only those wallets opens Create or Recover. Labels belonging to an imported wallet move with it. Labels that do not belong to an imported wallet stay in the legacy database and stop appearing in the app, and an automatic swap whose destination wallet is not imported is turned off and loses its destination, with no message telling you. ([#3603](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3603))

> ⚠️ **APKs on GitHub are now 64-bit ARM only.** 32-bit ARM and x86_64 devices can no longer install or update from the APKs published on GitHub; the Play Store bundle still includes every architecture. ([#3174](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3174))

### Features

- **New swap engine**: Lightning sends and receives, transfers between Bitcoin and Liquid, and autoswap now run on the new Boltz swap engine announced in 6.14.0, and your existing swaps move over to it automatically. Swap settings add swap restore and rescue (the support-assisted rescue previously shipped only in the 6.13.2–6.13.4 internal builds) and a custom Boltz server per network, and with your own Electrum server the engine no longer queries a third-party explorer. Boltz remains the default provider. The optional fallback to a trusted provider, off by default and turned on in Swap settings, is used only when Boltz's creation request gets no response or a server error, not when the amount is outside its limits or the request is refused. Restore and rescue read swaps back from Boltz through their rescue key, so they recover swaps and not exchange orders, and a Lightning invoice without an amount can only be paid through the exchange, because a Boltz swap pays the amount written in the invoice. For wallets without saved autoswap settings, autoswap now triggers at 500,000 sats instead of 2,000,000 and keeps 250,000 sats instead of 1,000,000. ([#3141](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3141), [#3197](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3197), [#3198](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3198), [#3529](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3529), [#3571](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3571))
- **One destination field and a simpler Send**: Send, Swap, Buy, DCA, limit orders and default exchange wallets share one destination field with Paste, Scan and a full-screen scanner that keeps every detail of a scanned payment request. In Send, "My wallets" pays one of your own wallets at a fresh address, and the amount screen groups To, From, balance and MAX. A payment request with a fixed amount now lets you choose which wallet pays, hardware wallets included. ([#3210](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3210), [#3211](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3211), [#3224](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3224))
- **Multiple recipients in one Bitcoin send**: turn on multiple recipients in Send to pay several addresses in a single Bitcoin transaction, and one of them can receive the remaining balance after fees. The confirmation screen lists every recipient, amount and the network fee. Payjoin is not used for these transactions. ([#2756](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2756))
- **Coin control, a new way to send**: Manage coins becomes a starting point for payments: select one or more coins, then choose Send, which pays from those coins only and returns the rest as change, or Sweep, which sends their whole value minus the network fee to one address. It works in Bitcoin wallets and, for the first time, in Liquid wallets, where you can also freeze coins and pick coins from a send's advanced settings. Payjoin is not used for transactions built from selected coins. On Bitcoin, freezing a coin now also writes a native wallet lock and a BIP329 `spendable: false` label, so it survives restarts, wallet restores and metadata backups, and is excluded from Payjoin and RBF; deleting a text label no longer unfreezes the coin. ([#2745](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2745), [#2797](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2797), [#2809](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2809), [#3139](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3139), [#3612](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3612), closes [#329](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/329), part of [#1060](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1060))
- **Optional exchange and a Home you arrange**: on Android, setup asks whether to turn on the Bull Bitcoin exchange, a choice you can change later in Settings; public prices and swaps stay available either way. Wallet Home keeps its Settings gear and replaces the remaining top controls and bottom tabs with shortcuts you reorder by touch and hold. A More sheet offers additional actions such as hiding the balance, Restore defaults resets the layout, and the default actions are History, Swap (Transfer on iOS) and Support. Exchange Home gets the same top bar and customizable actions, with Buy, Sell and Pay by default. Setup fits language, currency, dark mode and the exchange on one page, and leaving exchange sign-in returns to your wallet instead of closing the app. ([#3156](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3156), [#3173](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3173), [#3180](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3180), [#3189](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3189), [#3223](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3223), [#3252](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3252), [#3553](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3553), [#3637](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3637))
- **Native merchant map**: the Map shortcut opens a native map of merchants that accept Bitcoin, in the app's style, with search, categories and a nearby list, instead of the btcmap.org web view that 6.13.0 added to Settings. Merchants are downloaded in bulk and searched on your device, so BTC Map no longer receives your searches or the areas you browse. Map styles, tiles, fonts and icons come from Bull Bitcoin's own Protomaps server, which sees the areas you view, and the map labels follow the app's language wherever Protomaps has them and stay in English otherwise. The map is centered roughly from your IP address through a request to btcmap.org, and map traffic does not go through Tor; the app never asks for location permission. ([#3187](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3187), [#3216](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3216), [#3516](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3516))
- **Recovery phrases in every BIP39 language**: you can import a recovery phrase in any of the ten BIP39 languages, not only English, and restore your default wallet from one. The language is kept through backups: the phrase is shown and verified in its own language, and encrypted vaults restore it as it was. Experimental Silent Payments (Superuser and Developer modes) now accept these phrases, and a passphrase, too. ([#3119](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3119), [#3120](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3120), [#3121](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3121), [#3122](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3122), [#3161](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3161), [#3188](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3188))
- **New recovery-phrase keyboard and PIN pad**: the in-app recovery-phrase keyboard introduced in 6.14.0 now fills the bottom of the screen with your language's own layout (QWERTY, AZERTY or QWERTZ, accents by long press), greys out letters that cannot continue a word and suggests three words like the system keyboard. The PIN pad matches it, and both can scramble their keys against someone watching your screen. Switches now show a check or a cross, so on and off are clear. ([#3188](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3188))
- **Protected passphrase entry**: the optional passphrase typed when importing a recovery phrase sits behind an on/off switch and is hidden by default, with a show/hide button; turning the switch off clears it. The field cannot be selected or copied, asks the keyboard not to autocorrect, suggest or learn it, and stays out of what screen readers read; the system keyboard still receives what you type. ([#3080](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3080), [#3173](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3173))
- **Default wallets with a passphrase**: recovering your default wallet from its recovery phrase now offers an "I have a passphrase" option. Such a wallet can also be backed up to an encrypted vault, which stores the words but never the passphrase, so restoring asks for it. ⚠️ Restore such a wallet only with 27.01.0 or later, from its words or from a vault: earlier versions have no passphrase field for the default wallet and, without any warning, open a different wallet in which your funds appear missing. ([#3163](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3163), refs [#1902](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1902))
- **Encrypted vault backups on networks that block Tor**: the encrypted vault screens now count down each Tor and key server attempt, and on a network that blocks Tor the app says so and switches to Snowflake by itself instead of reporting "no internet". A failed connection offers New route or Use Snowflake; Retry on the same Tor connection, added in 6.15.0, is gone because it never helped. Timings now come from device measurements: the key server gets 90 seconds directly and 200 seconds through Snowflake, and a direct connection no longer waits the extra 5 seconds added in 6.15.0. ([#3181](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3181), [#3192](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3192), [#3203](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3203))
- **Alerts on unexpected vault access attempts**: the app compares the attempts the key server reports for your encrypted vault with the ones made from this device, and warns you when there are more than expected or when the server temporarily limits access. The check runs when the app starts and when you test your backup. ([#3125](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3125), [#3181](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3181))
- **Payjoin Send on by default**: the Send Payjoin switch, off by default since 6.15.0, is now on for new installs, so the app attempts Payjoin whenever a recipient's payment request offers it; the recipient chose to offer it, and the original transaction already reveals the sender's inputs to them. When updating, your previous Send setting is preserved. Each send can still opt out on the confirmation screen, and Receive stays off by default. ([#3069](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3069), closes [#3067](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/3067))
- **Payjoin disclosure in explorer links is now a choice**: "Copy link" and "View in explorer" on a Payjoin transaction no longer reveal which inputs and outputs belong to you and which to the other party. Separate "(disclose Payjoin)" actions keep that option when you want it. ([#3086](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3086), closes [#3085](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/3085))
- **Faster Payjoin**: the app no longer waits 5 seconds between checks with the Payjoin directory, which already holds each request open until a reply arrives. A Payjoin completes about 5 seconds sooner, an expired session is noticed on time, and the fixed delay no longer makes Bull wallets recognizable to the Payjoin directory and relays. ([#3005](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3005))
- **Payjoin fees stay at the sender's chosen rate**: when you send a Payjoin, the app no longer subsidizes the extra input added by the receiver out of your change. The receiver pays for its own input from what it receives; if it refuses the proposal, the payment falls back to a standard Bitcoin transaction. ([#3639](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3639))
- **Find payments sent to addresses you have not shown yet**: pulling to refresh a Bitcoin wallet now also checks your wallet's addresses beyond those the app has displayed, so funds sent to one of them appear in your balance and history. ([#3115](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3115))
- **Switch between sats and BTC by tapping an amount**: on the home balance, transaction history and details, and the Send amount, tap an amount to switch it between sats and BTC, or long-press it to change your default unit everywhere, with an Undo option. ([#3150](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3150))
- **Larger text**: every screen follows one type scale in line with Android and iOS guidelines: body text grows from 14 to 16 points, titles from 16 to 18 and small labels from 10 to 12. ([#3190](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3190), [#3214](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3214))
- **Dark Mode switch**: in Settings and during setup, a Dark Mode switch replaces the Light/Dark/System theme screen; once you use it, the app no longer follows your phone's theme. ([#3173](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3173), [#3180](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3180))
- **Easier to use with a screen reader**: buttons across the app have names for TalkBack and VoiceOver, icon buttons, switches and checkboxes get 48 dp tap targets, screen titles are announced as headings, and History filters announce whether they are selected. Swap and Exchange toggles and the encrypted-vault Back controls now say what they do, and checkboxes can be reached and toggled with a keyboard. ([#3200](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3200), [#3466](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3466), [#3471](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3471), [#3472](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3472), [#3473](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3473))
- **Testnet and Regtest in developer mode**: with Superuser and Developer modes on, you can choose Mainnet, Testnet or Regtest. Features that a network does not support, such as the exchange, are refused up front, and leaving developer mode returns to Mainnet. On Regtest, Bitcoin and Liquid wallets, watch-only imports, Boltz swaps, Payjoin and encrypted vault recovery work against a local test stack. Regtest now needs an explicit build profile (`BULL_REGTEST_HOST` or its service URLs); there is no hosted default, and a saved Regtest wallet no longer falls back to another network. The repository provides the local stack with `make regtest-up`, Silent Payments derives its local servers from that profile, transaction details preserve swap and Payjoin information, and switching networks no longer asks for a restart. ([#3118](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3118), [#3186](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3186), [#3206](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3206), [#3207](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3207), [#3217](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3217), [#3550](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3550), [#3614](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3614), [#3629](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3629), [#3655](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3655))
- **Translations**: Italian is reviewed, with 160 new strings and more consistent wording; thanks to [@loop-btc](https://github.com/loop-btc). German is updated and now addresses you with the informal "du" throughout, with reviewed backup, seed phrase, Lightning invoice and hardware-wallet terminology; thanks to [@bsn21m](https://github.com/bsn21m) and [@maggo83](https://github.com/maggo83). Spanish is expanded across the app, encrypted vault backups and logs; thanks to [@PedroFlores199](https://github.com/PedroFlores199). ([#3062](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3062), [#3075](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3075), [#3221](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3221), [#3222](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3222), [#3635](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3635), [#3636](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3636))
- **Bitcoin and fiat amounts**: Choose whether Send, Receive, and Swap start in bitcoin or your default currency. The Send confirmation and Receive QR show the entered fiat amount and the rate used. ([#3245](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3245), [#1577](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1577))
- **Android background permissions**: Manage background tasks and notification permissions during setup or in Settings on supported devices. ([#3236](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3236))
- **Send settings on the Recipient step**: set the fee, opt into replace-by-fee or enable multiple recipients as soon as a Bitcoin recipient is recognized; Liquid keeps its fixed fee and hides those options. Entering a recipient no longer jumps to Amount before you press Continue. A fixed Lightning invoice amount appears in the normal amount field, locked with its fiat equivalent, and selecting specific Liquid coins starts from Coins rather than a picker inside Send. ([#3453](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3453), [#3579](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3579), [#3581](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3581), [#3585](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3585))
- **Payment progress in transaction details**: Send, Receive, Swap, Buy, Sell, Pay and Ark follow a payment through a shared Status | Details page, with a dark step-by-step scene and a dedicated Exchange story. The status marks only observed steps as complete and omits an unknown amount instead of showing `0 sats`. Confirming a send opens that page immediately instead of a separate broadcasting screen, and a payment a flow just made opens on Status; it opens on Details when animations are off, reduced motion is enabled, no animation is available or the transaction is still waiting for a recovery. A transaction opened from the history opens on Details, shown at once from what the list already holds while the rest loads, with Status one tap away. Headers keep the same 48 dp Close control across views. ([#3410](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3410), [#3447](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3447), [#3448](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3448), [#3565](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3565), [#3568](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3568), [#3608](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3608), [#3610](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3610), [#3641](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3641), [#3651](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3651), [#3661](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3661), [#3662](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3662))
- **Session privacy**: the app hides its contents in the app switcher and locks PIN-protected sessions after 60 seconds in the background. Choosing a developer network during setup turns Screen Privacy off unless you set it yourself. If capture protection is revoked while a recovery phrase, seed view, BIP85 derivation or vault key is visible, the secret is hidden again and copying is refused. ([#3481](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3481), [#3528](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3528), [#3552](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3552))
- **Wallet metadata backups only your wallet can open**: metadata backups now use a key derived from your effective wallet seed, including its passphrase, so a backup file can no longer be read with only a public descriptor or xpub. They contain public descriptors, transaction labels, freezes and the BIP85 derivation registry; Bitcoin accounts and labels use BIP139. Watch-only wallets are no longer included, and you still need your recovery phrase separately to recover funds. ([#3465](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3465), [#3566](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3566))
- **Metadata backup destinations and failure alerts**: on Android, choose Google Drive or a folder through the system picker, including local, SD-card, USB or synchronized storage; access survives restarts and can be repaired. Setup guides destination, wallets, first backup and verification, and turning backup off keeps existing files. A failed automatic save raises one generic local notification, without wallet or destination details, that a retry does not repeat; a later success re-arms the alert. ([#3566](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3566), [#3600](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3600))
- **Privacy and error-reporting choices**: setup offers separate, off-by-default switches for usage statistics and error reports, with save feedback and Retry. Permissions now groups those choices on every platform; existing choices are unchanged. A separate optional daily signal helps count active installations and remains independently controlled. The error-reporting consent explains that reports may include diagnostic logs, and changing that choice still requires closing and reopening the app. ([#3412](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3412), [#3454](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3454), [#3461](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3461), [#3552](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3552), [#3560](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3560))
- **Silent Payments scans**: interrupted manual scans can resume where they stopped. Changing servers keeps your wallet, and new wallets use a default threshold of 1,000 sats. ([#3375](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3375))
- **Line loaders and one Home notice**: screens now show a thin progress line in the app bar or inside a button instead of a spinning circle, a loading button keeps its size, and Home shows one notice at a time in priority order instead of stacking them. ([#3510](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3510))
- **Wallet setup shows its progress**: after setup, the app names the migration, storage and wallet-inventory steps; creating or recovering a wallet then shows the secret, chain and, during recovery, backup-check steps instead of an unexplained spinner, and identifies where a failure occurred. The first launch then goes straight from the setup scene to Create or Recover, and later launches go to your PIN or wallets without an intermediate loading splash or black frame. The new setup progress messages are available in English, French and Spanish; other languages fall back to English. ([#3587](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3587), [#3589](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3589), [#3590](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3590), [#3595](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3595), [#3624](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3624), [#3652](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3652))
- **Animated encrypted-vault backup and recovery**: the connection scene follows the real Tor route and key-server states, starts warming Tor when recovery opens and keeps retry evidence separate for each attempt. Creating, testing and recovering a vault then shows a step-by-step scene that waits for each real network answer, displays failures where they happen and finishes with Test Recovery or the recovery result. ([#3610](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3610), [#3632](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3632), [#3656](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3656))
- **New QR scanner viewfinder**: the scanner frames the area it decodes, shows a breathing reticle while searching and confirms a successful decode by turning its frame green; reduced-motion users get the result without the animated delay. ([#3381](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3381))
- **Faster refreshes, invoices and Payjoin Receive**: Home refreshes up to four wallets concurrently, Receive requests fee estimates and Payjoin server material in parallel, and shortening long invoices, addresses and transaction IDs no longer needs one layout per removed character. ([#3469](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3469), [#3561](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3561), [#3562](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3562))
- **Clearer notes and transaction details**: notes use one compact chip across lists, details, addresses and coin selection, with full text on long press and an accessible remove action. Transaction details use consistent typography, right-aligned amounts, a full transaction ID and rows at least 48 dp high. ([#3564](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3564), [#3572](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3572))
- **Refreshed screens across the app**: Home, notes, Addresses, Send, Receive, Add Wallet, Wallet Details, Activity, Ark and Silent Payments homes, Exchange, Support chat, Broadcast, and Settings (Servers, Fee estimate source, Silent Payments, Payjoin, and Backup) follow the updated visual layout with centered top-bar titles. ([#3776](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3776), [#3777](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3777), [#3778](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3778), [#3785](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3785), [#3790](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3790), [#3791](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3791), [#3792](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3792), [#3793](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3793), [#3799](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3799), [#3800](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3800), [#3801](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3801), [#3826](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3826), [#3827](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3827), [#3828](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3828), [#3830](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3830), [#3831](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3831), [#3832](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3832))
- **Reorganized Settings and updated cloud backups**: Swaps, Exchange, and experimental flags are grouped under a simpler Settings layout with unified app pickers. Wallet data is backed up and restored alongside the encrypted vault in one Google Drive folder, with updated Google Drive Sign-In. ([#3678](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3678), [#3698](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3698), [#3701](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3701), [#3756](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3756), [#3757](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3757), [#3768](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3768), [#3770](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3770), [#3773](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3773), [#3774](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3774), [#3775](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3775))

### Refactoring

- **One secure place for your recovery phrase**: every operation that needs your recovery phrase (creating wallets, signing, backups, swaps, BIP85, Silent Payments) now goes through a single, dedicated module, and the rest of the app only receives public keys and signed transactions. Encrypted vault backup and recovery were rebuilt on top of it. See the breaking-change note above. ([#2976](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/2976), [#3125](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3125), [#3129](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3129), [#3182](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3182), closes [#1974](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/1974))
- **New wallet sync engine**: a single component now owns syncing, reading and spending for every wallet, so two parts of the app can no longer update the same wallet at once. Balances come from consistent snapshots, an unreadable wallet reports an error instead of a zero balance, and every spend checks frozen coins and Payjoin reservations. Background sync and payment notifications run on Android and iOS: the app asks the system to sync about every hour by default until you choose another interval or turn background tasks off in Settings, and announces incoming payments when you allow notifications. The system decides when a check actually runs and may delay or skip one, so the schedule is approximate. A wallet that requires an onion server or an external proxy is skipped by background checks and keeps syncing in the foreground; Tor-only users therefore get no background payment notifications until an Orbot path is available. ([#3110](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3110), [#3111](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3111), [#3114](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3114), [#3115](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3115), [#3116](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3116), [#3164](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3164), [#3165](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3165), [#3170](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3170), [#3236](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3236), [#3648](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3648))
- **Cached Bitcoin price**: the home screen, Send, Receive and Swap share one cached price, kept for 60 seconds and across restarts, instead of each asking the server separately. This avoids being rate-limited by the price server. ([#3056](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3056), [#3070](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3070), [#3073](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3073))
- **Exchange sign-in handled in one place**: your exchange credentials are read and checked the same way for every request and live connection, and a session that ends can no longer be affected by a late request from the previous one. ([#3028](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3028))
- **More consistent look**: corner radii and fonts are set in one place, and buttons, cards, fields, dropdowns, loaders, toasts, confirmation dialogs, error and success screens each come from one shared component, so they look and behave the same on every screen. Main actions such as Swap's Continue stay pinned at the bottom like in Send, and long wallet names are shortened instead of overflowing their box. ([#3126](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3126), [#3133](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3133), [#3134](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3134), [#3189](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3189), [#3195](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3195), [#3196](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3196), [#3201](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3201), [#3202](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3202), [#3209](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3209), [#3486](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3486))
- **Platform upgrade**: the app is built with Flutter 3.50.3 and Dart 3.14.3, with its native Bitcoin, Liquid and hardware-wallet libraries and plugins updated accordingly. Embedded Tor uses Arti 2.9.0 and IPtProxy 5.10.0. ([#3167](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3167), [#3172](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3172), [#3174](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3174), [#3179](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3179), [#3584](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3584), [#3638](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3638), [#3694](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3694), [#3804](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3804), [#3805](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3805), [#3806](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3806), [#3807](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3807), [#3808](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3808), [#3809](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3809), [#3810](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3810), [#3812](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3812), [#3813](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3813), [#3816](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3816), [#3817](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3817), [#3818](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3818), [#3819](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3819), [#3820](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3820))
- Internal cleanup of app startup, legacy shared code and theme colors, with no change in behavior. ([#3057](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3057), [#3117](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3117), [#3152](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3152), [#3153](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3153), [#3154](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3154), [#3155](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3155), [#3177](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3177), [#3205](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3205))
- **The app is a complete set of modules**: every feature and package is its own workspace member, and the last of the old shared directories left the app shell, which now holds composition only (18 Dart files: 17 at the top level of `lib/` plus one localization helper). Behavior is unchanged; the extraction landed through [#3493](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3493) and [#3508](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3508).
- **Each module that reads your existing data keeps its own encrypted database**: at first launch after the update, admitted mainnet data is imported once from the previous single app database into the encrypted database owned by the module that reads it; the upgrade note above lists the exclusions. Each module proves its import before the app uses its data, the app and background tasks share one admission so they never import the same data at once, and the previous database and keychain entries are kept until the whole migration is verified. An interrupted initial preparation restarts safely, and a storage lock held by a background task no longer turns into a hard migration failure. Not every store is encrypted: the developer-mode Ark Regtest stores and the two background-task files (the notification outbox and the wallet sync queue) stay plain SQLite. Those two files hold no keys, addresses or amounts, but reveal when payments were observed and syncs ran, and link records for the same wallet and network through a stable wallet-key hash. The shared admission and import landed in [#3324](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3324), with follow-ups in [#3527](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3527), [#3596](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3596) and [#3603](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3603).
- **Faster startup, less waiting on storage**: background wallet stores open after the first screen instead of before it, the Mempool connection used by the upgrade check is reused instead of opened again, and modules that already have their database ready read at the same time instead of one after another. ([#3482](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3482))

### Bug Fixes

- **Transaction history**: Wallet activity appears while Exchange orders load, rather than waiting for the Exchange response. ([#3695](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3695))
- **Network preferences**: Reading network preferences no longer writes to settings. ([#3769](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3769))
- **Home price chart**: The price chart is restored in the Home header. ([#3829](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3829))
- **Swaps check the amount you approved, not only what the provider claims**: claims require an amount pinned before funding, while rescue reads the actual lockup through your own Electrum server and asks before accepting an amount more than 5% below what you expected, or when it cannot read your lockup at all. Duplicate provider IDs cannot overwrite an existing swap, reverse-swap invoices must match the requested amount, and autoswap refuses a provider fee above 1% before signing. Warnings flag a provider fee above 1% and a total fee above 5%; a high-fee Lightning receive invoice stays hidden until you accept it. These protections close provider-controlled amount paths, including automatic swaps; reported by [@tcp-raw](https://github.com/tcp-raw). ([#3586](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3586))
- **No double payment after an expired or failed Payjoin**: when a Payjoin send expired while the phone was offline, its coins could be released even though the receiver already had the original payment, so a retry could pay twice. Coins now stay reserved whenever the payment may have gone through, and recovery rebroadcasts the original payment instead of building a new one. Send, like Pay and Sell, now resumes a Payjoin whose start failed instead of letting you confirm again. ([#3132](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3132), [#3159](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3159), [#3169](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3169))
- **An uncertain Payjoin start cannot be confirmed twice**: a request written differently from its stored form could miss its own session and re-enable Confirm while the signed original could still settle. Sessions now use one canonical request identity; if publication is unknown and no session can be adopted, Send blocks Confirm and tells you to check Transactions before paying again for as long as that flow stays open. ([#3650](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3650))
- **Payjoin no longer pauses after the receiver answers**: a busy wallet is retried before giving up, and a targeted wallet check no longer marks unchecked payments as unseen, which could stop the next spend after an earlier unconfirmed payment. Only the pre-broadcast busy condition is retried; an unknown broadcast outcome is not sent again. ([#3597](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3597))
- **An aborted Payjoin no longer looks successful**: a payment that fell back to a standard transaction is labelled "Without Payjoin" instead of showing a completed Payjoin. Sender details open the sending session rather than a receiving session for the same transaction, and the reason no longer guesses from the current receive minimum. ([#3627](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3627))
- **Safer back-to-back payments and up-to-date balances after trades**: after a Bitcoin payment is accepted, the next Bitcoin spend from that wallet waits until the first one is seen on the network, and the wallet is refreshed after a Buy, Sell or Pay settles. Broadcast errors now tell apart a connection problem, a rejected transaction and one that is already confirmed. ([#3124](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3124))
- **Home keeps your balance while a wallet syncs**: Home shows the last committed total, history and known addresses during synchronization instead of replacing them with a loading error, including during the initial sync after creating or restoring a wallet. Non-mutating wallet operations no longer publish fake revisions that could make Send rebuild or cancel while you confirm an amount. ([#3559](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3559), [#3601](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3601), [#3609](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3609))
- **Wallet data is never deleted when it cannot be opened**: if the app could not open a wallet's local data, it could delete and recreate it. It now reports the problem and keeps the wallet and its addresses intact. ([#3113](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3113))
- **Frozen coins can no longer be broadcast from an external transaction**: a transaction signed elsewhere (for example by an air-gapped signer) and scanned back in could spend a frozen coin. Broadcasting now refuses any Bitcoin transaction that spends a frozen coin. ([#3145](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3145))
- **Pasted signed transactions broadcast correctly**: a signed PSBT pasted from a signer such as Jade or SeedSigner was broadcast without its signatures and rejected, and its fee rate was shown too high. It is now finalized like a scanned one, and the review warns when a transaction's outputs exceed its inputs. ([#3147](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3147))
- **Coin address no longer runs into its type label**: in Send's manual coin selection, a long address is now separated from the "Type" label. ([#3144](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3144))
- **Import scan failures no longer look like an empty wallet**: when the scan before importing a recovery phrase failed for an address type, it was shown as having no history. The failure is now shown for that address type, with a retry. ([#3122](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3122))
- **Physical backup no longer loads forever**: the recovery-phrase screen now displays the words instead of an endless loading bar, and failures show a translated error instead of hanging. ([#3556](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3556))
- **A wrong device clock can no longer lock you out for years**: after repeated wrong PINs, the waiting deadline is capped at the delay earned by those attempts, so moving the phone clock forward and back cannot create an effectively permanent lockout. The cap is applied when you enter your PIN, so a correct PIN can still be refused once after a manipulated countdown ends. ([#3569](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3569))
- **Mempool settings stay on their own network**: Bitcoin and Liquid server lists, errors and loading state no longer overwrite each other with a late answer after you switch chains. ([#3547](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3547))
- **Vault-key and recovery-phrase follow-ups**: revealing an encrypted vault key no longer navigates through a disposed page, and the last-word suggestion strip explains when no recovery word matches the letters you typed. ([#3574](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3574), [#3625](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3625))
- **Hardware wallets stay connected**: the screen now stays awake during Ledger and BitBox operations, so an auto-lock no longer interrupts pairing, signing or address verification. ([#3074](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3074))
- **Swap and Exchange wording restored**: the "Transfer" and "Account" wording required by the App Store had been applied on every platform. It now applies only to iOS; Android and superusers see "Swap" and "Exchange" again. ([#3158](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3158))
- **Encrypted-vault recovery no longer hangs after a background check**: Android's headless wallet task no longer initializes its own Tor engine, which could break later foreground Tor use. Wallets that require Tor are skipped there instead of leaking to cleartext, with the background-sync limitation described above. ([#3648](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3648))
- **Tor recovers from failed starts and filtered networks**: a lost startup answer no longer wedges Stop, Retry or the Snowflake fallback, and network settings and encrypted-vault screens explain no internet, a wrong clock, a timeout, a device-side failure or network blocking instead of one generic disconnect. Automatic mode preserves the diagnostic that triggers Snowflake, switches after 9 seconds without direct progress instead of 20, and does not permanently remember Snowflake when a direct attempt was merely slow during its consensus download. ([#3584](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3584), [#3626](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3626), [#3653](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3653), [#3654](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3654))
- **Mainnet uses Bull Bitcoin Electrum servers by default**: Bitcoin uses `fulcrum.bullbitcoin.com` and `wes.bullbitcoin.com`, and Liquid uses `les.bullbitcoin.com`. Imported Blockstream mainnet defaults are removed, custom servers are preserved, and Testnet keeps Blockstream's updated server addresses. ([#3137](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3137), [#3549](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3549))
- **Order times in local time**: exchange order "Created at" and "Completed at" times in transaction details were shown in UTC; they now use your device's time zone. ([#3093](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3093))
- **"Email Money Transfer" wording**: the Canadian payment method is now called "Email Money Transfer" in Sell, Pay, Withdraw and recipients, in every language. ([#3094](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3094))
- **Amounts starting with a decimal separator**: typing `.01` in an amount field now works; previously you had to type `0.01`. ([#3162](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3162))
- **No more pink tint**: menus, dialogs, date pickers, icons and other standard elements no longer take a pinkish tint and now use the app's own colors. ([#3143](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3143))
- **Dates and order labels in your language**: relative dates such as "5 minutes ago", date formats, exchange order types and statuses, wallet card subtitles and some Swap errors were always in English; dates now follow the app language, and the new labels are translated in English and French for now, with other languages to follow. ([#3199](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3199))
- **Light and dark mode polish**: in dark mode the network selector now shows clearly which network is selected, and wallet cards and the backup banner stand out from the page in both themes. Android no longer draws a grey band under the status bar, server badges and log lines are readable in light mode, and pulling Home down no longer shows a black strip. ([#3191](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3191), [#3223](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3223), [#3225](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3225))
- **Security PIN before a backup**: the Security PIN screen now explains in place that a backup is needed first, with a Start Backup button, instead of showing a Create PIN button that did nothing. ([#3225](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3225))
- **Label import accepts the app's own export**: a BIP329 label file containing the app's system labels (swaps, Payjoin, autoswap) was rejected as a whole; those records are now skipped and the rest is imported. ([#3158](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3158))
- **Back closes success screens**: on the Withdraw, DCA and Buy-accelerate success screens, Android back now closes the screen; it did nothing on Withdraw and returned to the confirmation on DCA. ([#3202](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3202))
- **Lightning payment requests**: LNURL-pay shows and enforces the recipient's amount limits, and mixed-case Lightning links are recognized. For a fixed-amount invoice, amount-limit and recipient errors now appear below the recipient as live screen-reader regions instead of staying hidden until a later step. ([#3384](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3384), [#3386](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3386), [#3659](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3659), [#3662](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3662))
- **Lightning swaps and swap hand-offs**: Lightning swaps now appear under History's Swap filter, and Send keeps its review in the sending state until the fallback destination is known instead of opening Status before a swap link exists. ([#3658](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3658), [#3660](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3660), [#3662](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3662))
- **Older Exchange orders**: Exchange history and transaction ID searches can load orders beyond the first page. ([#3383](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3383))
- **Navigation and accessibility**: The system Back button returns to the previous screen after you switch Receive tabs. Screen-reader labels and touch targets are clearer across Settings and transaction details. ([#3474](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3474), [#3475](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3475), [#3476](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3476), [#3477](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3477), [#3478](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3478))
- **Receive advanced settings**: the recipient note no longer accepts line breaks, and Payjoin settings open with a long press on the Payjoin row instead of a separate entry. ([#3558](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3558))
- **Merchant map on iOS**: Fixed a crash when the map displays a group of merchants. ([#3382](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3382))
- **Swap creation fallback**: If Boltz may already have created a swap but the app did not receive a confirmed refusal, the app reports the outcome as unconfirmed instead of creating an exchange order that could duplicate the payment. ([#3529](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3529))
- **Recovered wallets no longer drop back to setup**: Right after recovering a wallet, Home could still answer from the previous "no wallets" result and send you back to onboarding while the reload was still reading. That stale answer is cleared as soon as the reload starts. ([#3483](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3483))
- **Backup prompt no longer flashes**: the backup sheet could appear and disappear, or appear over a balance it could not read yet, as a sync finished and handed its balances over. Home keeps the last completed backup decision while refreshing, checks the physical backup only when the key server is unavailable, and waits for readable funds. ([#3511](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3511), [#3657](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3657), [#3662](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3662))
- **Ledger screen while it connects**: While a Ledger was scanning or connecting, the screen showed an empty square. It now shows the Bluetooth or USB icon for the connection it is using. ([#3512](https://github.com/SatoshiPortal/bullbitcoin-mobile/pull/3512))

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
