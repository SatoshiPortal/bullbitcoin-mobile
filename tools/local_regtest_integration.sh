#!/usr/bin/env bash
set -euo pipefail

# Run standalone integration tests inside a disposable Bitcoin/Electrum network.
# The surrounding Linux build must be prepared before entering the namespace.
script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$script_dir/isolated_integration_env.sh"

engine=${CONTAINER_ENGINE:-docker}
case "$engine" in docker|podman) ;; *) echo "Unsupported container engine" >&2; exit 2 ;; esac
state=$(mktemp -d "${TMPDIR:-/tmp}/bull-local-regtest.XXXXXXXX")
name="bull-local-${state##*.}"
cleanup() {
  local code=$? unmount_status=0
  trap - EXIT
  for container in "$name-electrs" "$name-bitcoin"; do
    if "$engine" inspect "$container" >/dev/null 2>&1; then
      "$engine" rm -f "$container" >/dev/null || echo "Could not remove $container" >&2
    fi
  done
  unmount_state_documents "$state" || unmount_status=$?
  if ((unmount_status != 0)); then
    echo "local regtest integration: keeping $state because a document portal mount remained active." >&2
    if ((code != 0)); then exit "$code"; fi
    exit 1
  fi
  if ! remove_isolated_state "$state"; then
    echo "local regtest integration: could not remove $state." >&2
    if ((code != 0)); then exit "$code"; fi
    exit 1
  fi
  exit "$code"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

bitcoin=ghcr.io/getumbrel/docker-bitcoind@sha256:21181ae7f34176f6e9541f821b0b2b2e8cb09a00ae28175098b18e70f832edf7
electrs=ghcr.io/vulpemventures/electrs@sha256:999a2218f423c0fb167ee53b282aa7929a9d4abba38ef16f67f407acd00589d4
container_user=()
if [[ "$engine" == docker ]]; then
  container_user=(--user "$(id -u):$(id -g)")
fi
mkdir -p "$state/node"
"$engine" run -d "${container_user[@]}" --network=none --memory=768m --name "$name-bitcoin" \
  -v "$state/node:/node" "$bitcoin" -regtest -datadir=/node -server \
  -listen=0 -printtoconsole=0 -fallbackfee=0.0002 -rpcuser=ci -rpcpassword=ci >/dev/null
core() { "$engine" exec "$name-bitcoin" bitcoin-cli -regtest -datadir=/node -rpcuser=ci -rpcpassword=ci "$@"; }
timeout 45 "$engine" exec "$name-bitcoin" bitcoin-cli -regtest -datadir=/node -rpcuser=ci -rpcpassword=ci -rpcwait getblockchaininfo |
  python3 -c 'import json,sys; assert json.load(sys.stdin)["chain"] == "regtest"'
core createwallet ci >/dev/null
address=$(core -rpcwallet=ci getnewaddress)
core generatetoaddress 110 "$address" >/dev/null
expected=$(core getblockhash 110)
"$engine" run -d "${container_user[@]}" --network="container:$name-bitcoin" --memory=768m \
  --name "$name-electrs" -v "$state/node:/node:ro" "$electrs" \
  --network regtest --daemon-dir /node --daemon-rpc-addr 127.0.0.1:18443 \
  --electrum-rpc-addr 127.0.0.1:50000 --db-dir /tmp/electrs \
  --cookie ci:ci --jsonrpc-import >/dev/null
pid=$("$engine" inspect "$name-bitcoin" --format '{{.State.Pid}}')
net_exec() {
  if [[ "$engine" == podman ]]; then
    podman unshare nsenter -t "$pid" -n -- "$@"
  else
    sudo nsenter -t "$pid" -n -- setpriv --reuid "$(id -u)" --regid "$(id -g)" --init-groups "$@"
  fi
}
net_exec python3 - "$expected" <<'PY'
import hashlib
import json
import socket
import sys
import time

deadline = time.monotonic() + 90
while time.monotonic() < deadline:
    try:
        with socket.create_connection(("127.0.0.1", 50000), timeout=1) as connection:
            connection.sendall(b'{"id":1,"method":"blockchain.block.header","params":[110]}\n')
            reply = json.loads(connection.makefile("rb").readline())
            header = bytes.fromhex(reply["result"])
            if len(header) == 80 and hashlib.sha256(hashlib.sha256(header).digest()).digest()[::-1].hex() == sys.argv[1]:
                break
    except (OSError, ValueError, KeyError, TypeError):
        pass
    time.sleep(0.5)
else:
    raise SystemExit("Electrum did not index the expected regtest block")
PY

for test in integration_test/coins_test.dart integration_test/exchange_rate_test.dart; do
  test_home="$state/$(basename "$test" .dart)"
  echo "=== $test ==="
  run_isolated_flutter_test "$test_home" -- \
    fvm flutter test "$test" -d linux --no-pub --reporter expanded \
    --dart-define=BULL_REGTEST_HOST=127.0.0.1 --dart-define=BULL_REGTEST_VALIDATION=true
done
