# Boltz swaps

The Boltz owner uses one encrypted `databases/swaps.sqlite` for mainnet, testnet and regtest. Swap rows, secure-storage blobs and automatic-swap settings are scoped by the canonical network `persistenceCode`; a provider id is never a sufficient row or blob identity. A missing autoswap row starts disabled, including on regtest, and never inherits another network's consent, recipient or blocking state. This does not move the engine's existing scoped swap-key handles out of Secrets.

Published standalone rows retain their current status and pending signed lockup state. The app's historical swap identities are checked before admitting the encrypted store; an ambiguous earlier import fails closed. A published unqualified mainnet or testnet secure-storage blob is adopted only after its stored row confirms the network, then removed from its old key. Development-only regtest sources are not migration targets. Legacy files and their journals remain intact.

The unpublished Boltz and public-order schema-1 snapshots were amended in place before release. A development install that already created an intermediate version of either schema has no supported in-place upgrade: export any required backup first, then clear app data with `adb shell pm clear <applicationId>` or reinstall the app before opening this revision.

The app opens the engine with `Swaps.open` after the single database has been admitted. One set of `store`, `resolver` and `boltz` handles follows provider and environment changes without reopening storage; `followEnvironment` does not start polling by itself. The package reads and updates the Boltz server and autoswap settings, with a typed failure for unsupported environments. Before the app wallet catalogue is retired, composition supplies the wallet choice and wallet-relative address and history projections.

## Background claims

`BackgroundSwapClaims` claims Lightning receives and chain swaps that have a stored claim address while the app is closed; it never refunds, coop-signs a send swap or broadcasts a lockup.
It uses the same network support and Boltz endpoints as `Swaps.open`, including the build-selected Boltz and explorer endpoints for Regtest. An unsupported network or missing Regtest profile does not fall back to another network.
Android schedules claims separately; on iOS they run after log pruning and before wallet sync in the single refresh.
The iOS 20-second budget starts in Dart after Flutter engine boot and gates admission only; claims reserve 10 seconds and skip REST reconciliation when no time can be spared.
Neither a claim nor a wallet sync has an end-to-end timeout: Electrum timeouts are per connection or read, and cooperative Boltz HTTP requests can take up to 30 seconds each.
No iOS device timing has been measured.

The locked task uses `backgroundSwapKeychain()` from `package:secrets/storage.dart`, which refuses writes and access to the swap master key, and never reads a seed or asks for a wallet address.
It skips the run for a configured Tor proxy, an active onion or SOCKS Electrum route, or an onion Boltz server.
If the process dies after broadcast but before persisting the claim, the app can repair the row at its next resolution once it verifies the spender in the wallet; it skips that public outspend lookup when using custom Electrum.
SQL guards keep an already recorded settlement from being rolled back by a stale writer, but cannot recover a missing post-broadcast write.

## Dependencies

Composition supplies fresh receive addresses for claim and refund destinations, and wallet-relative transaction evidence for swap reconciliation. These callbacks avoid importing either feature owner from the package.
