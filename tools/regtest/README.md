# Local regtest for Bull Bitcoin Mobile

Use this disposable Bitcoin and Liquid stack to develop or test wallet synchronization, on-chain transactions and Boltz swaps without the shared hosted regtest. The core stack uses prebuilt images only; no Flutter SDK, local service builds or host Python/Node installation is needed to run it.

## Quick start

From the repository root, with a running Docker Engine and its Compose plugin or with Podman and `podman-compose` available:

```sh
make regtest-up
make regtest-health
make regtest-smoke
make regtest-logs
make regtest-mine n=2
make regtest-fund address="$REGTEST_ADDRESS" chain=btc amount=0.1
make regtest-down
```

Set `REGTEST_ADDRESS` to a Bitcoin regtest address before running `regtest-fund`, or use `chain=liquid` with a Liquid regtest address. Amounts are in BTC or L-BTC. You can also send coins or mine one block from the faucet at `http://127.0.0.1:3010`. `regtest-up` creates the local `.env` on first use, bootstraps both chains, funds Boltz and opens a Lightning channel to its test peer. The first run may take several minutes to pull images and initialize.

The wrapper prefers Docker Compose when its daemon is reachable, then tries Podman Compose. Force the choice with `CONTAINER_ENGINE=docker` or `CONTAINER_ENGINE=podman-compose`. For a second instance, run `tools/regtest/stack/stack.sh init` in a separate checkout, assign different host ports in its `.env`, and set a distinct `COMPOSE_PROJECT_NAME` for all its commands. The default project name is `bull-mobile-regtest`.

`regtest-down` keeps the named data volumes and `.env`. Use `tools/regtest/stack/stack.sh down -v` only for the selected disposable project when you intend to erase its chains, wallets and Lightning channels. See the [stack operator notes](stack/README.md) for wrapper commands and troubleshooting. `make regtest-hosted-check` remains the read-only check of the separate hosted profile.

For Silent Payments, opt in with `REGTEST_BLINDBIT=1` on all stack commands. Only this mode builds an extra image; see the [BlindBit operator notes](stack/README.md#optional-blindbit-index-for-silent-payments).

## Ports and services

| Host port | Variable in `stack/.env` | Purpose |
| ---: | --- | --- |
| 3000 | `ESPLORA_BTC_PORT` | Bitcoin Esplora HTTP API |
| 3001 | `ESPLORA_LIQUID_PORT` | Liquid Esplora HTTP API |
| 50000 | `ELECTRUM_BTC_PORT` | Plaintext Bitcoin Electrum TCP |
| 50001 | `ELECTRUM_LIQUID_PORT` | Plaintext Liquid Electrum TCP |
| 9001 | `BOLTZ_API_PORT` | Boltz HTTP API (`/v2`) |
| 9004 | `BOLTZ_WS_PORT` | Boltz WebSocket (`/v2/ws`) |
| 3010 | `FAUCET_PORT` | Funding and mining UI |
| 18443 | `BTC_RPC_PORT` | Bitcoin Core RPC (loopback only) |
| 18884 | `LIQUID_RPC_PORT` | Elements RPC (loopback only) |
| 18886 | `LIQUID_P2P_PORT` | Elements P2P (loopback only) |
| 7070 | `ARK_PORT` | Ark gRPC (round 2) |
| 8000 | `BLINDBIT_PORT` | BlindBit oracle for Silent Payments (`REGTEST_BLINDBIT=1` only) |
| 8040 | `PAYJOIN_DIRECTORY_PORT` | Payjoin directory (round 2) |
| 8041 | `PAYJOIN_RELAY_PORT` | Payjoin relay (round 2) |
| 59051 | `RECOVERBULL_SOCKS_PORT` | RecoverBull SOCKS endpoint (round 2) |

- `bitcoin` and `elements` run the isolated regtest chains. `electrs-btc` and `electrs-liquid` index them and serve Electrum and the underlying Esplora APIs.
- `automine-btc` and `automine-liquid` bootstrap spendable coins and mine periodically. `faucet` funds addresses and exposes both Esplora APIs with regtest fee defaults and Bitcoin package submission.
- `boltz-postgres` stores Boltz state. `boltz-lnd` and `boltz-lnd-peer` provide a funded Lightning channel with inbound and outbound liquidity. `boltz` runs the swap backend, and `boltz-ws` proxies its public HTTP and WebSocket routes.
- The opt-in `blindbit` service indexes the same Bitcoin chain as `electrs-btc`. Ark, RecoverBull and Payjoin are not included in the local stack.

Bitcoin and Elements RPC and Elements P2P always bind to loopback. App-facing ports also bind to `127.0.0.1` by default, which works on the host and from the Android emulator at `10.0.2.2`. For a physical phone on a trusted network, opt in by setting `REGTEST_BIND_IP=0.0.0.0` in `.env` and use the host's reachable LAN address. This exposes the unauthenticated faucet and development services on all IPv4 interfaces; never expose them to the internet.

## Point an Android development build at the stack

Use a host reachable from the device, without a scheme, port, path or credentials. For example, `10.0.2.2` is the standard Android Emulator address for the development host; for a physical phone use the host's reachable LAN address. Set developer mode and select regtest in the app. For example:

```sh
make regtest-defines host=10.0.2.2
fvm flutter run --dart-define=BULL_REGTEST_HOST=10.0.2.2
```

`BULL_REGTEST_HOST` selects one host, not custom ports. Keep the app-facing ports at their contract values (or forward those exact ports) for app testing. Port offsets are useful for independent CLI testing but are not an app profile. Use only throwaway development wallets on these chains.

Silent Payments requires access to both BlindBit HTTP on `8000` and Bitcoin Electrum TCP on `50000` on the selected host.

If using separate local Ark fixtures, set `BULL_ARK_REGTEST_URL` and `BULL_ARK_REGTEST_ESPLORA_URL`. Local Payjoin needs both `--dart-define=BULL_PAYJOIN_CERT_DER_BASE64=<certificate-DER-base64>` and `--dart-define=BULL_PAYJOIN_CERT_SHA256=<approved-certificate-sha256>` for the same approved fixture certificate. The host define changes routing, not the fixture's logical TLS names (`localhost:8040` and `127.0.0.1:8041`) or trust. This stack does not generate the Payjoin pin or the Ark overrides.
