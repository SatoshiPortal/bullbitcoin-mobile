#!/bin/sh
set -eu

umask 077
config=/app/lnd/regtest-lnd.conf
{
  cat /etc/regtest-lnd/lnd.conf
  printf 'bitcoind.rpcuser=%s\nbitcoind.rpcpass=%s\n' \
    "${BTC_RPC_USER:?}" "${BTC_RPC_PASSWORD:?}"
} > "$config"

# Compose may change the peer's IP on down/up; LND remembers peer IPs, not DNS.
if [ "$1" = boltz-lnd ] && [ -s /app/lnd/regtest-peer ]; then
  (
    read -r peer < /app/lnd/regtest-peer
    lnd_cli() { lncli --network=regtest --lnddir=/app/lnd "$@"; }
    for attempt in $(seq 60); do
      if lnd_cli listpeers 2>/dev/null | grep -Fq "\"$peer\"" ||
         lnd_cli connect "$peer@boltz-lnd-peer:9735" >/dev/null 2>&1; then
        exit 0
      fi
      sleep 2
    done
    echo 'Lightning test peer did not reconnect; re-run stack.sh up.' >&2
  ) &
fi

exec lnd --lnddir=/app/lnd --configfile="$config" \
  --alias="$1" --tlsextradomain="$1"
