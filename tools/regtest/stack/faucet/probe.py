"""Read-only regtest protocol checks, using the faucet's Python image."""

import argparse
import base64
import hashlib
import json
import os
import socket
import sys
from urllib.request import ProxyHandler, build_opener

from faucet import RpcError, rpc

HTTP = build_opener(ProxyHandler({}))


def require(condition, message):
    if not condition:
        raise ValueError(message)


def get(host, port, path):
    with HTTP.open(f"http://{host}:{port}{path}", timeout=5) as response:
        return response.read()


def electrum(host, port, expected_genesis):
    with socket.create_connection((host, port), timeout=5) as sock, sock.makefile("rb") as stream:
        def call(method, params):
            request = {"id": 1, "method": method, "params": params}
            sock.sendall(json.dumps(request).encode() + b"\n")
            response = json.loads(stream.readline())
            require(response["id"] == 1 and response.get("error") is None, str(response))
            return response["result"]

        if expected_genesis is None:
            call("server.ping", [])
            return "ping"
        header = bytes.fromhex(call("blockchain.block.header", [0]))
        require(header == expected_genesis, "genesis header does not match the chain node")
        fee = call("blockchain.estimatefee", [1])
        require(isinstance(fee, (int, float)), "invalid fee estimate")
        return f"genesis header {len(header)} bytes, estimatefee {fee}"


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
    parser.add_argument("mode", choices=("health", "smoke"))
    parser.add_argument("--host", help="Check published ports from the host instead of service DNS")
    args = parser.parse_args()
    smoke = args.mode == "smoke"
    failed = False

    def endpoint(service, variable, port):
        if args.host:
            return args.host, int(os.environ.get(variable, port))
        return service, port

    def check(label, action):
        nonlocal failed
        try:
            print(f"  ok    {label}: {action()}")
        except (OSError, ValueError, KeyError, TypeError, RpcError) as error:
            failed = True
            print(f"  FAIL  {label}: {error}", file=sys.stderr)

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
        rpc_endpoint = None if not args.host else f"127.0.0.1:{int(os.environ.get(port_variable, default_port))}"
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
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
