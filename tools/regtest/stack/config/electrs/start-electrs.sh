#!/bin/sh
set -eu

network=$1
daemon=$2
electrum_port=$3
shift 3

# Only share the RPC credential, never the daemon's wallet or blocks.
while ! [ -s "/rpc/$network/.cookie" ] || ! getent hosts "${daemon%:*}" >/dev/null; do
    sleep 1
done

exec /build/electrs --network "$network" --daemon-dir /rpc \
    --daemon-rpc-addr "$daemon" --jsonrpc-import --db-dir /index \
    --electrum-rpc-addr "0.0.0.0:$electrum_port" --http-addr 0.0.0.0:3000 "$@"
