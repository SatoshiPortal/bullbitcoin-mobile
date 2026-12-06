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

The default Compose network and named volumes belong to the selected project. Round 2 will add `compose.extras.yaml` here for Blindbit, Ark, RecoverBull and Payjoin; this directory intentionally contains only the core `compose.yaml` today.
