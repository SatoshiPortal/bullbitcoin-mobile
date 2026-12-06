#!/usr/bin/env bash
set -euo pipefail

# Called after Compose starts the miners and Boltz services.
# Reuse existing deposits and channels so running up again does not reset Lightning state.
stack=$1

rpc() { "$stack" exec boltz node /etc/regtest-boltz/rpc.mjs "$@"; }
lnd_cli() {
    local node=$1
    shift
    "$stack" exec "$node" lncli --network=regtest --lnddir=/app/lnd "$@"
}
mine() { "$stack" exec "automine-$1" python3 /app/faucet.py mine "$1" "$2" >/dev/null; }
fund() { "$stack" fund "$2" "$1" 1 >/dev/null; }

# Parse CLI JSON in the Boltz image rather than requiring jq on the host.
json() {
    "$stack" exec boltz node -e '
      const data = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
      const value = ('"$1"');
      if (value === false || value == null) process.exit(1);
      if (value !== true) console.log(value);
    ' "${@:2}"
}

wait_for() {
    local label=$1 deadline=$((SECONDS + 150))
    shift
    until "$@" >/dev/null 2>&1; do
        if (( SECONDS >= deadline )); then
            echo "Timed out waiting for $label; inspect stack.sh logs." >&2
            "$@" || true
            return 1
        fi
        sleep 2
    done
}

chain_ready() {
    rpc "$1" '' getblockchaininfo |
        json 'data.chain === process.argv[1] && data.blocks >= 110' "$2" &&
        rpc "$1" faucet getwalletinfo &&
        rpc "$1" boltz getwalletinfo
}

core_funded() {
    rpc "$1" boltz getbalances | json '
      ((amount) => amount(data.mine.trusted) +
          (process.argv[2] === "total" ? amount(data.mine.untrusted_pending) : 0) >= 0.2)
        (value => process.argv[1] === "LIQUID" ? (value.bitcoin ?? 0) : value)
    ' "$1" "$2"
}
lnd_funded() {
    lnd_cli "$1" walletbalance | json 'Number(data[process.argv[1]]) >= 20000000' "$2"
}
lnd_synced() {
    lnd_cli "$1" getinfo | json 'data.synced_to_chain && data.chains[0].network === "regtest"'
}
channel_exists() {
    lnd_cli boltz-lnd listchannels |
        json 'data.channels.some(channel => channel.remote_pubkey === process.argv[1])' "$peer_key"
}
channel_pending() {
    lnd_cli boltz-lnd pendingchannels |
        json '(data.pending_open_channels ?? []).some(entry => entry.channel.remote_node_pub === process.argv[1])' "$peer_key"
}
channel_active() {
    lnd_cli boltz-lnd listchannels |
        json 'data.channels.some(channel => channel.active && channel.remote_pubkey === process.argv[1])' "$peer_key"
}
peer_connected() {
    lnd_cli boltz-lnd listpeers |
        json '(data.peers ?? []).some(peer => peer.pub_key === process.argv[1])' "$peer_key"
}

wait_for 'Bitcoin regtest and its wallets' chain_ready BTC regtest
wait_for 'Liquid regtest and its wallets' chain_ready LIQUID liquidregtest
wait_for 'Boltz LND sync' lnd_synced boltz-lnd
wait_for 'peer LND sync' lnd_synced boltz-lnd-peer

for spec in 'BTC btc' 'LIQUID liquid'; do
    read -r rpc_chain chain <<< "$spec"
    if ! core_funded "$rpc_chain" total; then
        address=$(rpc "$rpc_chain" boltz getnewaddress | json 'data')
        fund "$chain" "$address"
        printf 'Sent 1 %s to the Boltz on-chain wallet\n' "$rpc_chain"
    fi
    if ! core_funded "$rpc_chain" confirmed; then mine "$chain" 1; fi
    wait_for "$rpc_chain confirmed funds" core_funded "$rpc_chain" confirmed
done

for node in boltz-lnd boltz-lnd-peer; do
    if ! lnd_funded "$node" total_balance; then
        address=$(lnd_cli "$node" newaddress p2wkh | json 'data.address')
        fund btc "$address"
        printf 'Sent 1 BTC to %s\n' "$node"
    fi
    if ! lnd_funded "$node" confirmed_balance; then mine btc 1; fi
    wait_for "$node confirmed funds" lnd_funded "$node" confirmed_balance
done

peer_key=$(lnd_cli boltz-lnd-peer getinfo | json 'data.identity_pubkey')
printf '%s\n' "$peer_key" |
    "$stack" exec boltz-lnd sh -c 'umask 077; cat > /app/lnd/regtest-peer'

if ! channel_exists; then
    if ! channel_pending; then
        lnd_cli boltz-lnd openchannel --connect=boltz-lnd-peer:9735 \
            --node_key="$peer_key" --local_amt=10000000 --push_amt=5000000 \
            --sat_per_vbyte=2 >/dev/null
    fi
    mine btc 6
fi
if ! channel_active && ! peer_connected; then
    lnd_cli boltz-lnd connect "$peer_key@boltz-lnd-peer:9735" ||
        wait_for 'Lightning peer' peer_connected
fi
wait_for 'active Lightning channel' channel_active
echo 'Boltz ready: confirmed BTC and L-BTC wallets, active BTC Lightning channel.'
