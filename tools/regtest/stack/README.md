# Compose stack operator notes

See the [local regtest guide](../README.md) for the port contract, quick start and Android build settings.

Use `./stack.sh init` before the first `up` if you need to edit host ports, `REGTEST_HOST` (the host printed by `defines`), `REGTEST_BIND_IP`, or `AUTOMINE_INTERVAL_SECONDS`. The wrapper generates a private `.env` from `.env.example` with distinct random RPC users and passwords and does not overwrite an existing file. Keep that file with the project; changing credentials or ports requires a `down` followed by `up`. Do not commit or share it.

```sh
./stack.sh ps
./stack.sh logs --tail=80 boltz
./stack.sh exec bitcoin bitcoin-cli -regtest -rpccookiefile=/rpc/regtest/.cookie getblockcount
./stack.sh exec elements elements-cli -chain=liquidregtest -rpcport=18884 -rpccookiefile=/rpc/liquidregtest/.cookie getblockcount
./stack.sh restart boltz boltz-ws
```

`health` checks service availability, PostgreSQL and the core protocol listeners without changing state. `smoke` additionally checks both Esplora fee estimates, Electrum genesis headers and fee queries, the Boltz reverse-swap catalogue and the WebSocket upgrade. Both probe from inside Compose, so a green result does not prove a phone can reach the published host ports. If Python 3 is available on the host, `python3 tools/regtest/stack/faucet/probe.py smoke --host 127.0.0.1` exercises the published endpoints directly; export the relevant port variables for this optional check if they differ from the defaults.

If `up` times out, inspect the affected services with `ps` and `logs`. Rerun `up` after resolving the problem; the bootstrap reuses confirmed funds and the existing channel. After restarting a chain node, restart its electrs service too: the indexer can hold the previous node address. When changing configuration, prefer `down` and `up` over restarting individual containers.

Boltz v3.13.0 declares support for Bitcoin Core through 31.0.0 and LND through 0.20.1, and logs `unsupported BTC Core version` / `unsupported BTC LND version` outside that range. Those messages are not fatal on the versions this stack pins: wallets initialize, pairs are served and swaps settle, which the app's regtest recipe confirmed with a chain swap on Core 32.1.0 and LND 0.21.1-beta. Treat the messages as a known, documented gap rather than a startup failure.

## Optional BlindBit index for Silent Payments

The default Compose network and named volumes belong to the selected project. `REGTEST_BLINDBIT=1` adds `compose.extras.yaml`; omitting the selector (or setting it to `0`) keeps the twelve prebuilt core services. Export the same selector and project for every command, including `down`. The selector is a shell setting, not a value in `.env`.

```sh
export REGTEST_BLINDBIT=1
make regtest-up
make regtest-health
make regtest-smoke
make regtest-down
```

`up` builds only BlindBit if its expected local image is absent. The build uses official [BlindBit Oracle v1 source](https://github.com/setavenger/blindbit-oracle/tree/e9d1f4c0407bbb14aee3e16e9ad09e900d75b60b), a checked archive hash, and pinned Go and BusyBox images; it removes the single `/forward-tx` route, which would otherwise target public signet. Bump the `-rN` suffix of the local image tag in both `compose.extras.yaml` and `stack.sh` whenever the build recipe changes. If `up` detects an older container, use `down` without `-v` and then `up` with the same selector and project.

Both `health` and `smoke` check the dust-filtered tweaks and both filters at one height, comparing BlindBit and Electrum to the project's Bitcoin Core. BlindBit may lag by one block. `up` requires two consecutive samples two seconds apart and verifies that a single empty `POST /forward-tx` returns 404. After mining two blocks, run `smoke` again to verify catch-up. The unauthenticated HTTP endpoint uses port `8000` by default, with the same loopback binding as the other app ports. Never publish it publicly.

`down` keeps the BlindBit index as well as the Core chain. Keep those volumes paired; do not reuse an index with a different chain. For the optional host probe add `--blindbit` to the `probe.py` command. Export `BLINDBIT_PORT`, `ELECTRUM_BTC_PORT`, and `BTC_RPC_PORT` if remapped; Core RPC still connects only to local loopback.
