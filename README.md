# About BULL Wallet

BULL Wallet is a self-custodial Bitcoin and Liquid Network wallet which offers non-custodial atomic swaps across Bitcoin, Lightning and Liquid. The wallet philosophy is to provide advanced features that give users the maximum control, while still being easy to use for beginners. Our goal is to make sure that anyone can take self-custody of their Bitcoin, even in a high fee environment. Our driving principle is to create a user experience which nudges the user into implementing best practices.

Following the cypherpunk ethos, the BULL Wallet is fully open-source and trustless.

## Wallet basics

During setup, BULL creates two default wallets that share the same mnemonic:

- **Secure Bitcoin Wallet**: a Bitcoin wallet using native SegWit addresses.
- **Instant Payments Wallet**: a Liquid wallet using confidential SegWit addresses.

Lightning invoices can be paid from either wallet; incoming Lightning payments are received into the Instant Payments Wallet. These payments and Bitcoin/Liquid transfers use the [configured swap service](packages/swaps/lib/setup.dart).

## Features

- Create, import and switch between multiple Bitcoin and Liquid wallets, including wallets with BIP39 passphrases.
- View amounts in BTC, sats or your preferred fiat currency.
- Send and receive Lightning payments through swap services, including payments to LNURL-pay requests and Lightning addresses.
- Transfer between Bitcoin and Liquid, including external wallet destinations.
- Configure automatic transfers of excess funds from the default Liquid wallet to a Bitcoin wallet, with balance and fee limits.
- Export wallet transaction history as CSV.

### Transaction fees

Bitcoin fee estimates come from the source chosen under Settings → Wallet → Bitcoin fee source: your configured Electrum server, which is the default, or your configured Mempool server. Either gives three presets (Fast, Economy and Slow) and a custom fee; when the selected source cannot answer, the estimate is reported as unavailable instead of being taken from the other source. Liquid transactions use the network's 0.1 sat/vB minimum relay rate. Use replace-by-fee (RBF) to increase fees on eligible unconfirmed Bitcoin transactions. Warnings highlight high fees and potentially slow Bitcoin-funded Lightning payments.

## Wallet security

- Protect access to the app with an optional 4-to-8-digit PIN.
- Private keys and BIP39 passphrases are stored in secure storage on the device.
- Back up recovery phrases manually, or save an encrypted RecoverBull vault of the default mnemonic to Google Drive or a file.
- Sensitive mnemonic screens have screen-capture protection enabled by default; phrase entry uses an in-app keyboard.

RecoverBull stores the encrypted vault separately from its password-encrypted vault key, which is kept on a key server accessed over Tor.

### Hardware wallets and watch-only wallets

- Import watch-only wallets using QR codes or extended public keys (xpub/ypub/zpub).
- Connect supported Ledger and BitBox devices directly via USB or Bluetooth, depending on the device and platform.
- Create partially signed Bitcoin transactions (PSBTs) for external signing, then import and broadcast signed transactions. QR-based workflows support Coldcard, Jade, Passport, Keystone, SeedSigner, Specter and Krux; supported Coldcard models also offer NFC.

### Privacy and UTXO management (coin selection)

- Label addresses and transactions, and import or export labels using BIP-329.
- Select the UTXOs to spend or freeze coins to exclude them from automatic selection.
- Send the full wallet balance or sweep selected UTXOs, deducting fees from the amount sent.
- Use Payjoin v2 for Bitcoin payments and supported exchange interactions.
- Connect to custom Electrum servers, including `.onion` servers through embedded Tor or a local SOCKS5 proxy. RecoverBull key-server connections also use Tor.

## Integration with the Bull Bitcoin exchange

Our mission is to facilitate and encourage the self-custody of Bitcoin by providing an integrated experience that combines a Bitcoin Wallet, Bitcoin Payments service and a Bitcoin Exchange (on-ramp, off-ramp). For this reason, the wallet will be fully integrated with the Bull Bitcoin API. Users will be able to manage their Bull Bitcoin accounts, buy Bitcoin and sell Bitcoin. This integration will be fully open-source. Use of the Bull Bitcoin exchange is fully optional. Users do not need to register for a Bull Bitcoin account to use all wallet features.

Non-custodial Bitcoin exchanges and payment processors such as Bull Bitcoin have existed for over a decade. When a user purchases Bitcoin, the user must first provide a Bitcoin address to the exchange. The exchange will send the Bitcoin directly to the user’s own Bitcoin wallet as soon as the Bitcoin purchase is confirmed.

The primary issue with non-custodial exchanges is that they require users to set up a Bitcoin Wallet using a separate mobile, desktop or web app before being able to purchase Bitcoin. This creates a sub-optimal and confusing user experience, forcing the end-user to use two separate applications, sharing data (bitcoin addresses) back-and-forth between the two.  Custodial exchanges provide a cleaner and more friendly user experience by providing a Bitcoin balance, a fiat balance, and a mechanism to move funds from a fiat balance to a Bitcoin balance within the same user interface. BULL Wallet solves the problem of having a single, integrated experience within a single mobile application without requiring the user to give up self-custody.

When installing the BULL Wallet app, a self-custodial wallet will be created, regardless of whether the user is a Bull Bitcoin user or not. The user will access the Bull Bitcoin exchange from the same application. When purchasing Bitcoin, the mobile app will automatically create a Bitcoin receiving address and provide it to Bull Bitcoin’s servers as a new payout address and Bull Bitcoin will send the Bitcoin directly to the mobile wallet. There is no need to share the xpub of the wallet to Bull Bitcoin’s servers. Users of BULL Wallet can also specify an external Bitcoin address, they do not need to use the Bull Bitcoin wallet. 

When spending or selling Bitcoin, the exchange will create a payment invoice (BIP21) that will automatically be opened by the same application. All the user has to do is to confirm or reject that transaction. The experience will be functionally the same as that of a custodial exchange, with the exception that the user will have to do a backup of the Bitcoin wallet.

## Roadmap

Development is tracked in [GitHub issues](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues). To suggest a feature or report a bug, see the [contribution guidelines](CONTRIBUTING.md).

## Technical resources

- [Architecture](ARCHITECTURE.md), [workspace dependency graphs](WORKSPACE.md), and [direct external dependencies](DEPENDENCIES.md).
- [Toolchain, setup and development conventions](AGENTS.md). Start with an issue before implementation work; see [CONTRIBUTING.md](CONTRIBUTING.md).
- Translations are AI-generated and community-reviewed. See the [translation tooling guide](tools/README.md) for changes to [`localization/`](localization/).
- [Dependencies](pubspec.yaml) and default [Electrum](packages/electrum/lib/setup.dart), [Mempool](packages/mempool/lib/migration.dart) and [swap](packages/swaps/lib/setup.dart) endpoints.
- [Android reproducible build and verification instructions](reproducibility/) and [BULL Wallet on WalletScrutiny](https://walletscrutiny.com/mobile/com.bullbitcoin.mobile/).
- Releases are signed with the GPG key in [`keys/i5hi.asc`](keys/i5hi.asc), signing subkey fingerprint `7247 8AF1 8BD0 F955 3A16  B9F1 9F4E 17C3 203E 0D49`. See [verifying the release signature](reproducibility/README.md#verifying-the-release-signature).
- Report vulnerabilities privately using the [security policy](SECURITY.md).
- Licensed under [MIT](LICENSE).
- [AI-generated code documentation on DeepWiki](https://deepwiki.com/SatoshiPortal/bullbitcoin-mobile).

## Acknowledgements

- Fully funded by [Bull Bitcoin](https://bullbitcoin.com)
- Created by Francis Pouliot and Vishal Menon
- Maintainers: [i5hi](https://github.com/i5hi), [ethicnology](https://github.com/ethicnology)
- Collaborators: [mocodesmo](https://github.com/mocodesmo), [kiranmetri](https://github.com/kiranmetri), [thibistaken](https://github.com/thibistaken), [basantagoswami](https://github.com/basantagoswami), [wired-pasteque](https://github.com/wired-pasteque)
- Thanks to all [contributors](https://github.com/SatoshiPortal/bullbitcoin-mobile/graphs/contributors)
- Thanks to Raj for his work on Boltz-rust
- Thanks to the BDK team: BitcoinZavior and ThunderBiscuit
- Eternal gratitude to the Boltz team Michael and Killian
- Thanks to Riccardo and the LWK team
- Thanks to Blockstream for developing the Liquid Network 

![image](https://github.com/BullishNode/bullbitcoin-mobile/assets/75800272/a61e4ccc-897d-410f-b97b-37a7c2b240cb)

## Regtest profile

Regtest is offered only in developer mode. A build without regtest defines uses Bull Bitcoin's regtest, listed in [`tools/regtest/hosted.json`](tools/regtest/hosted.json). To use another one, set `BULL_REGTEST_HOST` for a local fixture, or supply the service URLs without a host. If both are set, each non-empty URL overrides its service on the fixture. Setting any define turns the built-in addresses off, so two chains are never mixed. An invalid or incomplete selection offers no Regtest.

Start the local Bitcoin, Liquid and Boltz core with `make regtest-up`. See the [local regtest guide](tools/regtest/README.md) for setup, ports, and which services the extras overlay adds.

```sh
fvm flutter run --dart-define=BULL_REGTEST_HOST=stack.example
```

Use `BULL_REGTEST_HOST=127.0.0.1` explicitly when the fixture is forwarded to loopback. Use a bare host (a bracketed IPv6 address is also accepted), without a scheme, port, path or credentials. Fixture defaults are TCP Electrum on 50000/50001, HTTP Esplora on 3000/3001, Boltz HTTP on 9001 (`/v2`) and WebSocket on 9004, and the RecoverBull fixture onion through the host's SOCKS proxy on 59051. Silent Payments expects Blindbit at port 8000 of the same host; the core stack does not serve it yet. Configure access and forwarding separately.

The old keys are silently ignored on rebuild. To migrate, replace each old key (`BULL_REGTEST` + `_HOSTED_` + the suffix shown below) with its new name:

| Old suffix | New define | Explicit URL |
| --- | --- | --- |
| `ELECTRUM_BITCOIN` | `BULL_REGTEST_ELECTRUM_BITCOIN` | `tcp` or `ssl`, with port and no path |
| `ELECTRUM_LIQUID` | `BULL_REGTEST_ELECTRUM_LIQUID` | `tcp` or `ssl`, with port and no path |
| `ESPLORA_BITCOIN` | `BULL_REGTEST_ESPLORA_BITCOIN` | `http` or `https` |
| `ESPLORA_LIQUID` | `BULL_REGTEST_ESPLORA_LIQUID` | `http` or `https` |
| - | `BULL_REGTEST_EXPLORER_BITCOIN`, `BULL_REGTEST_EXPLORER_LIQUID` | `https`. Each is optional: without it, that chain's transactions and addresses on regtest have no explorer link |
| `BOLTZ_API` | `BULL_REGTEST_BOLTZ_API` | `http` or `https`, with optional `/v2` |
| `BOLTZ_WS` | `BULL_REGTEST_BOLTZ_WS` | `ws` or `wss`, ending in `/ws` |
| `RECOVERBULL` | `BULL_REGTEST_RECOVERBULL` | `https`, or `http` to an onion service; always uses embedded Tor, regardless of the loopback proxy preference. Optional: without it, encrypted-vault recovery is unavailable |
| - | `BULL_REGTEST_BLINDBIT` | `http` or `https`. Optional: without it, Silent Payments looks its servers up at runtime |
| - | `BULL_REGTEST_EXCHANGE_API`, `BULL_REGTEST_EXCHANGE_ACCOUNTS`, `BULL_REGTEST_EXCHANGE_APP` | `https`, all three or none. Optional: without them, regtest has no exchange. Swaps run by the exchange stay off on regtest |
| - | `BULL_REGTEST_PAYJOIN_DIRECTORY`, `BULL_REGTEST_PAYJOIN_RELAY` | `https`, both or none. Optional: without them, Payjoin on regtest needs `BULL_REGTEST_HOST` |

Service URLs must include a host and must not contain credentials, whitespace, a query or a fragment.

`make regtest-hosted-check` checks that the built-in regtest is reachable. Its RecoverBull key server and its exchange (API, sign-in and web app) ask for the regtest login, entered in the app under Settings > Danger Zone > Regtest credentials. The app sends that login only to Bull Bitcoin's regtest servers.

Payjoin on Regtest requires a local host for its logical HTTPS endpoints `localhost:8040` and `127.0.0.1:8041`. Pass `BULL_PAYJOIN_CERT_DER_BASE64` and `BULL_PAYJOIN_CERT_SHA256` as build defines for the approved fixture certificate. Missing or mismatched trust disables Regtest Payjoin without weakening TLS.

Ark is configured independently with `BULL_ARK_REGTEST_URL` and `BULL_ARK_REGTEST_ESPLORA_URL`. Both must be set; one alone silently leaves Ark unavailable. `BULL_ARK_REGTEST_INITIALIZE_NEW` defaults to `false`; opt in only to initialize a fresh, controlled Ark profile.

A saved Regtest installation fails to start when the build's regtest defines are invalid. To recover it, rebuild without them or with a complete set. It does not fall back to mainnet, testnet, or loopback. Liquid regtest receive QR codes and links contain the bare address: the displayed requested amount and note are not encoded until an interoperable regtest URI/asset contract is supported.
