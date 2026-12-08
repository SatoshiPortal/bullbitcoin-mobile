# Bitcoin Jungle Wallet

Bitcoin Jungle Wallet is the mobile wallet of [Bitcoin Jungle](https://bitcoinjungle.app), the Bitcoin circular economy in Costa Rica. Version 2 is a ground-up rewrite: a self-custodial Bitcoin, Lightning and Liquid wallet built on the open-source [BULL Wallet](https://github.com/SatoshiPortal/bullbitcoin-mobile) by Bull Bitcoin.

The v1 wallet lives at [Bitcoin-Jungle/bitcoin-jungle-mobile](https://github.com/Bitcoin-Jungle/bitcoin-jungle-mobile). v2 ships as an update to the same App Store and Google Play listings, so existing users upgrade in place rather than installing a new app.

## Wallet basics

On setup the wallet creates two default wallets that share one mnemonic:

- **Secure Bitcoin Wallet**: a Bitcoin wallet using native SegWit addresses.
- **Instant Payments Wallet**: a Liquid wallet using confidential SegWit addresses.

Lightning invoices can be paid from either wallet; incoming Lightning payments land in the Instant Payments Wallet. Lightning payments and Bitcoin/Liquid transfers use the [configured swap service](packages/swaps/lib/setup.dart).

- Create, import and switch between multiple Bitcoin and Liquid wallets, including BIP39 passphrase wallets.
- Pay Lightning invoices, LNURL-pay requests and Lightning addresses.
- Display amounts in BTC, sats or a fiat currency.
- Optional 4-to-8-digit PIN; keys and passphrases are held in the device's secure storage.
- Back up the recovery phrase manually or as an encrypted vault in Google Drive or a file.
- Watch-only wallets, hardware wallets (Ledger, BitBox, Coldcard, Jade, Passport, Keystone, SeedSigner, Specter, Krux) and PSBT flows.
- Coin control, BIP-329 labels, RBF, Payjoin v2 and custom Electrum servers, including `.onion` servers over embedded Tor.

## App identity and the v1 upgrade path

Both stores only treat a build as an update when it matches the existing listing's identity. These values are inherited from v1 and must not change:

| | Android | iOS |
| --- | --- | --- |
| App identifier | `app.bitcoinjungle.mobile` | `app.bitcoinjungle.ios` |
| Signing | v1 Play upload key (`android/key.properties`) | Apple team `QU8N6UZ5LD` |
| Launcher component | `app.bitcoinjungle.mobile.MainActivity` | — |

Versioning lives in `pubspec.yaml` (`version: <name>+<build>`), which Flutter maps to `versionName`/`versionCode` and `CFBundleShortVersionString`/`CFBundleVersion`. v1's last release was `1.4.8` build `449`; v2 starts at `2.0.0+500`, leaving room for v1 hotfixes in builds `450`–`499`. Build numbers only ever go up and are shared by both platforms.

- The Android launcher activity keeps v1's class name so home-screen shortcuts pinned by v1 users survive the update.
- Android `minSdk` is 26 (v1 was 24). Devices on Android 7.x stay on the last v1 release.
- Debug builds install as `app.bitcoinjungle.mobile.debug`; the beta channel (`make android beta`) as `app.bitcoinjungle.mobile.beta`, alongside the store app.

## Development

The toolchain is pinned with [FVM](https://fvm.app) (see [`.fvmrc`](.fvmrc)); always use `fvm flutter` / `fvm dart`.

```sh
make setup      # first-time setup: deps, codegen, translations, git hooks
make checks     # analyze, format, custody and unit-test checks (what CI runs)
fvm flutter run  # Android; defaults to the production flavor
make android    # reproducible Android release build
```

- [AGENTS.md](AGENTS.md): toolchain, conventions, commit and test rules.
- [ARCHITECTURE.md](ARCHITECTURE.md): layer model and design rules.
- [WORKSPACE.md](WORKSPACE.md) and [DEPENDENCIES.md](DEPENDENCIES.md): workspace graph and external dependencies.
- Translations live in [`localization/`](localization/); see the [translation tooling guide](tools/README.md).
- Default [Electrum](packages/electrum/lib/setup.dart), [Mempool](packages/mempool/lib/migration.dart) and [swap](packages/swaps/lib/setup.dart) endpoints.

## Tracking upstream

This repository follows [SatoshiPortal/bullbitcoin-mobile](https://github.com/SatoshiPortal/bullbitcoin-mobile). Add it as `upstream` and merge `upstream/develop` regularly:

```sh
git remote add upstream https://github.com/SatoshiPortal/bullbitcoin-mobile.git
git fetch upstream && git merge upstream/develop
```

To keep those merges cheap, only store-facing identity is rebranded. Internal identifiers stay as upstream ships them: the Dart package name `bb_mobile`, `com.bullbitcoin.*` plugin channels, the secure-storage key namespace and background-task IDs.

## License and credits

MIT, see [LICENSE](LICENSE). Bitcoin Jungle Wallet is built on BULL Wallet, created by Francis Pouliot and Vishal Menon and funded by [Bull Bitcoin](https://bullbitcoin.com), with thanks to its [contributors](https://github.com/SatoshiPortal/bullbitcoin-mobile/graphs/contributors) and to the Boltz, BDK and LWK teams.

## Regtest profile

Regtest is offered only in developer mode and only when the build configures a valid profile. There is no default target. Use `BULL_REGTEST_HOST` for a local fixture or supply all seven service URLs without a host. If both are set, each non-empty URL overrides its service on the fixture.

Start the local Bitcoin, Liquid and Boltz core with `make regtest-up`. See the [local regtest guide](tools/regtest/README.md) for setup, ports, and which services the extras overlay adds.

```sh
fvm flutter run --dart-define=BULL_REGTEST_HOST=stack.example
```

Use `BULL_REGTEST_HOST=127.0.0.1` explicitly when the fixture is forwarded to loopback. Use a bare host (a bracketed IPv6 address is also accepted), without a scheme, port, path or credentials. Fixture defaults are TCP Electrum on 50000/50001, HTTP Esplora on 3000/3001, Boltz HTTP on 9001 (`/v2`) and WebSocket on 9004, and the RecoverBull fixture onion through the host's SOCKS proxy on 59051. The Silent Payments profile expects Blindbit at port 8000 of the same host; the core stack does not serve it yet. Configure access and forwarding separately.

The old keys are silently ignored on rebuild. To migrate, replace each old key (`BULL_REGTEST` + `_HOSTED_` + the suffix shown below) with its new name:

| Old suffix | New define | Explicit URL |
| --- | --- | --- |
| `ELECTRUM_BITCOIN` | `BULL_REGTEST_ELECTRUM_BITCOIN` | `tcp` or `ssl`, with port and no path |
| `ELECTRUM_LIQUID` | `BULL_REGTEST_ELECTRUM_LIQUID` | `tcp` or `ssl`, with port and no path |
| `ESPLORA_BITCOIN` | `BULL_REGTEST_ESPLORA_BITCOIN` | `http` or `https` |
| `ESPLORA_LIQUID` | `BULL_REGTEST_ESPLORA_LIQUID` | `http` or `https` |
| `BOLTZ_API` | `BULL_REGTEST_BOLTZ_API` | `http` or `https`, with optional `/v2` |
| `BOLTZ_WS` | `BULL_REGTEST_BOLTZ_WS` | `ws` or `wss`, ending in `/ws` |
| `RECOVERBULL` | `BULL_REGTEST_RECOVERBULL` | `https`, or `http` to an onion service; always uses embedded Tor, regardless of the loopback proxy preference |

Service URLs must include a host and must not contain credentials, whitespace, a query or a fragment.

[`tools/regtest/hosted.json`](tools/regtest/hosted.json) is an opt-in example (`--dart-define-from-file=tools/regtest/hosted.json`). `make regtest-hosted-check` checks that deployment's reachability; it checks the RecoverBull onion only when `TOR_SOCKS=host:port` is set.

Payjoin on Regtest requires a local host for its logical HTTPS endpoints `localhost:8040` and `127.0.0.1:8041`. Pass `BULL_PAYJOIN_CERT_DER_BASE64` and `BULL_PAYJOIN_CERT_SHA256` as build defines for the approved fixture certificate. Missing or mismatched trust disables Regtest Payjoin without weakening TLS.

Ark is configured independently with `BULL_ARK_REGTEST_URL` and `BULL_ARK_REGTEST_ESPLORA_URL`. Both must be set; one alone silently leaves Ark unavailable. `BULL_ARK_REGTEST_INITIALIZE_NEW` defaults to `false`; opt in only to initialize a fresh, controlled Ark profile.

A saved Regtest installation fails to start without a valid profile. To recover it, rebuild with `BULL_REGTEST_HOST` or all seven explicit service URLs. It does not fall back to mainnet, testnet, or loopback. Liquid regtest receive QR codes and links contain the bare address: the displayed requested amount and note are not encoded until an interoperable regtest URI/asset contract is supported.
