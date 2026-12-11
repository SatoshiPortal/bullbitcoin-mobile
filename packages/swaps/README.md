# Boltz swaps

The Boltz owner uses one encrypted `databases/swaps.sqlite` for mainnet, testnet and regtest. Swap rows, secure-storage blobs and automatic-swap settings are scoped by the canonical network `persistenceCode`; a provider id is never a sufficient row or blob identity. A missing autoswap row starts disabled, including on regtest, and never inherits another network's consent, recipient or blocking state. This does not move the engine's existing scoped swap-key handles out of Secrets.

Published standalone rows retain their current status and pending signed lockup state. The app's historical swap identities are checked before admitting the encrypted store; an ambiguous earlier import fails closed. A published unqualified mainnet or testnet secure-storage blob is adopted only after its stored row confirms the network, then removed from its old key. Development-only regtest sources are not migration targets. Legacy files and their journals remain intact.

The unpublished Boltz and public-order schema-1 snapshots were amended in place before release. A development install that already created an intermediate version of either schema has no supported in-place upgrade: export any required backup first, then clear app data with `adb shell pm clear <applicationId>` or reinstall the app before opening this revision.

The app opens the engine with `Swaps.open` after the single database has been admitted. One set of `store`, `resolver` and `boltz` handles follows provider and environment changes without reopening storage; `followEnvironment` does not start polling by itself. The package reads and updates the Boltz server and autoswap settings, with a typed failure for unsupported environments. Before the app wallet catalogue is retired, composition supplies the wallet choice and wallet-relative address and history projections.

## Background claims

`BackgroundSwapClaims` claims, while the app is closed, the swaps that pay one of our wallets: a Lightning receive, or a chain swap whose claim address is stored. A missed claim can lose the swap at its timeout; a refund can wait, so the pass never refunds, coop-signs or sends a lockup. It refreshes those swaps' status from Boltz over REST, then claims the ones due, one at a time while the run's budget admits the next.

It runs while the app session is locked, by design: it reads each swap's own stored secret through `backgroundSwapKeychain()` from `package:secrets/storage.dart`, which refuses the swap master key and any write, and it never builds `Secrets`, reads a seed or asks a wallet for an address. A swap without a stored claim address waits for the app. The task has no Tor: it skips the run when the user routes through Tor, an Electrum server of the environment is an onion or behind a SOCKS proxy, or the Boltz server is an onion. The app may run at the same time. A claim the other side already broadcast is refused as a double spend, and the app records the spending transaction when it next resolves the swap: funds are never at risk, at worst one attempt is wasted.

## Dependencies

Composition supplies fresh receive addresses for claim and refund destinations, and wallet-relative transaction evidence for swap reconciliation. These callbacks avoid importing either feature owner from the package.
