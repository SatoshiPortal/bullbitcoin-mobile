"""Read-only regtest protocol checks, using the faucet's Python image."""

import argparse
import base64
import hashlib
import http.client
import json
import os
import re
import socket
import sys
from contextlib import closing
from urllib.request import ProxyHandler, build_opener

from faucet import BOOTSTRAP_HEIGHT, RpcError, rpc

HTTP = build_opener(ProxyHandler({}))


def require(condition, message):
    if not condition:
        raise ValueError(message)


def get(host, port, path):
    with HTTP.open(f"http://{host}:{port}{path}", timeout=5) as response:
        return response.read()


def is_hex(value, size=None):
    return (
        isinstance(value, str)
        and (size is None or len(value) == 2 * size)
        and len(value) % 2 == 0
        and re.fullmatch(r"[0-9a-fA-F]+", value) is not None
    )


def electrum(host, port, expected_header, *, height=0):
    with socket.create_connection((host, port), timeout=5) as sock, sock.makefile("rb") as stream:
        def call(method, params):
            request = {"id": 1, "method": method, "params": params}
            sock.sendall(json.dumps(request).encode() + b"\n")
            response = json.loads(stream.readline())
            require(response["id"] == 1 and response.get("error") is None, f"{method} failed")
            return response["result"]

        if expected_header is None:
            call("server.ping", [])
            return "ping"
        raw = call("blockchain.block.header", [height])
        label = f"header at {height}" if height else "genesis header"
        if height:
            require(is_hex(raw, len(expected_header)), f"invalid {label}")
        header = bytes.fromhex(raw)
        require(header == expected_header, f"{label} does not match the chain node")
        if height:
            return f"{label} matches Core"
        fee = call("blockchain.estimatefee", [1])
        require(isinstance(fee, (int, float)), "invalid fee estimate")
        return f"genesis header {len(header)} bytes, estimatefee {fee}"


class BlindbitProbeError(ValueError):
    """Safe diagnostics with no remote response content or credentials."""


def blindbit_request(endpoint, path, *, expected_status=200):
    try:
        with closing(http.client.HTTPConnection(*endpoint, timeout=5)) as connection:
            if path == "/forward-tx":
                connection.request("POST", path, body=b"{}", headers={"Content-Type": "application/json"})
            else:
                connection.request("GET", path)
            with connection.getresponse() as response:
                if response.status != expected_status:
                    raise BlindbitProbeError(f"{path}: HTTP {response.status}, expected {expected_status}")
                if expected_status == 200:
                    return json.load(response)
    except (OSError, http.client.HTTPException) as error:
        raise BlindbitProbeError(f"{path}: {type(error).__name__}") from None
    except (json.JSONDecodeError, UnicodeError):
        raise BlindbitProbeError(f"{path}: invalid JSON") from None


def blindbit_scan(oracle, electrum_endpoint, rpc_endpoint):
    def core(method, params=None):
        try:
            return rpc("btc", method, params, endpoint=rpc_endpoint)
        except (OSError, ValueError, KeyError, TypeError, RpcError):
            raise BlindbitProbeError(f"Bitcoin Core {method}: RPC unavailable or invalid") from None

    def field(payload, name):
        return payload.get(name) if isinstance(payload, dict) else None

    tip = blindbit_request(oracle, "/block-height")
    height = field(tip, "block_height")
    if type(height) is not int or height < BOOTSTRAP_HEIGHT:
        raise BlindbitProbeError(f"/block-height: expected an integer height >= {BOOTSTRAP_HEIGHT}")
    chain = core("getblockchaininfo")
    blocks = field(chain, "blocks")
    if field(chain, "chain") != "regtest" or type(blocks) is not int:
        raise BlindbitProbeError("Bitcoin Core getblockchaininfo: expected a regtest chain with an integer tip")
    if not 0 <= blocks - height <= 1:
        raise BlindbitProbeError("/block-height: expected the Core tip or one block behind")

    block_hash = core("getblockhash", [height])
    if not is_hex(block_hash, 32):
        raise BlindbitProbeError("Bitcoin Core getblockhash: invalid block hash")
    header = core("getblockheader", [block_hash, False])
    if not is_hex(header, 80):
        raise BlindbitProbeError("Bitcoin Core getblockheader: invalid header")

    info = blindbit_request(oracle, "/info")
    flags = {
        "tweaks_only": False,
        "tweaks_full_basic": False,
        "tweaks_full_with_dust_filter": True,
        "tweaks_cut_through_with_dust_filter": False,
    }
    # The index can advance between requests; do not require the two heights to match.
    info_height = field(info, "height")
    if (
        field(info, "network") != "regtest"
        or type(info_height) is not int
        or info_height < BOOTSTRAP_HEIGHT
    ):
        raise BlindbitProbeError("/info: expected a regtest index with an integer height")
    if not all(field(info, key) is value for key, value in flags.items()):
        raise BlindbitProbeError("/info: expected the full dust-filtered index only")

    for kind in ("new-utxos", "spent"):
        path = f"/filter/{kind}/{height}"
        data = blindbit_request(oracle, path)
        if field(data, "block_hash") != block_hash:
            raise BlindbitProbeError(f"{path}: block hash does not match Core")
        if not is_hex(field(data, "data")):
            raise BlindbitProbeError(f"{path}: expected nonempty, even-length hex filter data")

    path = f"/tweak-index/{height}?dustLimit=1000"
    tweaks = blindbit_request(oracle, path)
    if not isinstance(tweaks, list) or not all(is_hex(tweak, 33) for tweak in tweaks):
        raise BlindbitProbeError(f"{path}: expected an array of 33-byte hex tweaks")

    try:
        electrum(*electrum_endpoint, bytes.fromhex(header), height=height)
    except (OSError, ValueError, KeyError, TypeError):
        raise BlindbitProbeError(
            f"Bitcoin Electrum blockchain.block.header at {height}: unavailable, invalid or differs from Core"
        ) from None
    return f"Core, Electrum and both filters agree at height {height}; dust-filtered tweaks available"


def websocket(host, port, path):
    key = base64.b64encode(os.urandom(16)).decode()
    expected = base64.b64encode(
        hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()
    ).decode()
    request = (
        f"GET {path} HTTP/1.1\r\nHost: {host}:{port}\r\nUpgrade: websocket\r\n"
        f"Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n"
    )
    with socket.create_connection((host, port), timeout=5) as sock, sock.makefile("rb") as stream:
        sock.sendall(request.encode())
        status = stream.readline().decode().strip()
        require(status.split()[1:2] == ["101"], status)
        for line in stream:
            if not line.strip():
                break
            name, _, value = line.decode().partition(":")
            if name.lower() == "sec-websocket-accept":
                require(value.strip() == expected, "incorrect WebSocket accept key")
                return status
        raise ValueError("missing WebSocket accept key")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("health", "smoke", "blindbit-route"))
    parser.add_argument("--host", help="Check published ports from the host instead of service DNS")
    parser.add_argument("--blindbit", action="store_true", help="Check the optional BlindBit index")
    args = parser.parse_args()
    if args.mode == "blindbit-route" and not args.blindbit:
        parser.error("blindbit-route requires --blindbit")
    smoke = args.mode == "smoke"
    failed = False

    def endpoint(service, variable, port):
        if args.host:
            return args.host, int(os.environ.get(variable, port))
        return service, port

    def node_endpoint(port_variable, default_port):
        # The probe host may be remote, but published node RPC is always local.
        return None if not args.host else f"127.0.0.1:{int(os.environ.get(port_variable, default_port))}"

    def check(label, action):
        nonlocal failed
        try:
            print(f"  ok    {label}: {action()}")
        except (OSError, ValueError, KeyError, TypeError, RpcError) as error:
            failed = True
            print(f"  FAIL  {label}: {error}", file=sys.stderr)

    def oracle():
        return endpoint("blindbit", "BLINDBIT_PORT", 8000)

    def check_blindbit(label, action):
        def run():
            try:
                return action()
            except BlindbitProbeError:
                raise
            except ValueError:
                raise BlindbitProbeError("invalid endpoint or port configuration") from None

        check(label, run)

    if args.mode == "blindbit-route":
        def route_disabled():
            blindbit_request(oracle(), "/forward-tx", expected_status=404)
            return "POST /forward-tx returned HTTP 404"

        check_blindbit("BlindBit disabled route", route_disabled)
        return int(failed)

    def esplora(host, port):
        height = int(get(host, port, "/blocks/tip/height"))
        require(height >= 110, f"chain still bootstrapping (tip {height})")
        if smoke:
            fees = json.loads(get(host, port, "/fee-estimates"))
            require(fees["1"] > 0, "no positive fee estimate")
        return f"tip {height}" + (", fee estimates available" if smoke else "")

    def boltz(host, port):
        version = json.loads(get(host, port, "/v2/version"))["version"]
        if not smoke:
            return version
        catalog = json.loads(get(host, port, "/v2/swap/reverse"))
        pairs = sorted(f"{source}/{target}" for source, targets in catalog.items() for target in targets)
        require({"BTC/BTC", "BTC/L-BTC"} <= set(pairs), f"missing reverse swap pairs: {pairs}")
        return f"{version}, reverse pairs: {', '.join(pairs)}"

    check("Esplora Bitcoin", lambda: esplora(*endpoint("faucet", "ESPLORA_BTC_PORT", 3000)))
    check("Esplora Liquid", lambda: esplora(*endpoint("faucet", "ESPLORA_LIQUID_PORT", 3001)))
    def genesis(chain, port_variable, default_port):
        if not smoke:
            return None
        # Comparing the serialized header with the node avoids applying
        # Bitcoin's hash rules to Elements' signed header. Published node RPC
        # is always local; never send its credentials to the probe's host.
        rpc_endpoint = node_endpoint(port_variable, default_port)
        block_hash = rpc(chain, "getblockhash", [0], endpoint=rpc_endpoint)
        return bytes.fromhex(rpc(chain, "getblockheader", [block_hash, False], endpoint=rpc_endpoint))

    check("Electrum Bitcoin", lambda: electrum(
        *endpoint("electrs-btc", "ELECTRUM_BTC_PORT", 50000), genesis("btc", "BTC_RPC_PORT", 18443)
    ))
    check("Electrum Liquid", lambda: electrum(
        *endpoint("electrs-liquid", "ELECTRUM_LIQUID_PORT", 50001), genesis("liquid", "LIQUID_RPC_PORT", 18884)
    ))
    check("Boltz API", lambda: boltz(*endpoint("boltz-ws", "BOLTZ_API_PORT", 9001)))
    check("Boltz WebSocket (hosted path)", lambda: websocket(*endpoint("boltz-ws", "BOLTZ_WS_PORT", 9004), "/v2/ws"))
    # The app's local profile appends /ws to the WebSocket base; the hosted
    # profile uses /v2/ws. Both paths must upgrade.
    check("Boltz WebSocket (app path)", lambda: websocket(*endpoint("boltz-ws", "BOLTZ_WS_PORT", 9004), "/ws"))
    check("Faucet", lambda: f"HTTP 200, {len(get(*endpoint('faucet', 'FAUCET_PORT', 3010), '/'))} bytes")
    if args.blindbit:
        check_blindbit("BlindBit", lambda: blindbit_scan(
            oracle(), endpoint("electrs-btc", "ELECTRUM_BTC_PORT", 50000), node_endpoint("BTC_RPC_PORT", 18443)
        ))
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
