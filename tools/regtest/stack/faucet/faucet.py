"""Stdlib-only regtest faucet, bootstrap and miner."""

import argparse
import base64
import fcntl
import json
import os
import re
import signal
import threading
import time
from contextlib import ExitStack
from decimal import Decimal
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import ProxyHandler, Request, build_opener

CHAINS = {
    "btc": ("BTC", "bitcoin:18443", "regtest"),
    "liquid": ("LIQUID", "elements:18884", "liquidregtest"),
}
WALLET = "faucet"
# Mine Bitcoin to Taproot. The Elements faucet's wallet cannot derive bech32m.
MINING_ADDRESS_ARGS = {
    "btc": ["regtest-miner-taproot", "bech32m"],
    "liquid": ["regtest-miner"],
}
BOOTSTRAP_HEIGHT = 110
MAX_BODY = 2048
MAX_ESPLORA_BODY = 2 * 1024 * 1024
FALLBACK_FEES = {"1": 20.0, "3": 20.0, "6": 20.0}  # sat/vB, matches node fallbackfee
STOP = threading.Event()
HTTP = build_opener(ProxyHandler({}))


class RpcError(Exception):
    def __init__(self, code=None):
        self.code = code
        super().__init__("Node RPC unavailable" if code is None else f"Node RPC error {code}")


def rpc(chain, method, params=None, *, wallet=False, endpoint=None):
    prefix, node, _ = CHAINS[chain]
    credentials = f"{os.environ[prefix + '_RPC_USER']}:{os.environ[prefix + '_RPC_PASSWORD']}"
    auth = base64.b64encode(credentials.encode()).decode()
    path = f"/wallet/{WALLET}" if wallet else "/"
    request = Request(
        f"http://{endpoint or node}{path}",
        data=json.dumps(
            {"jsonrpc": "1.0", "id": method, "method": method, "params": params or []}
        ).encode(),
        headers={"Authorization": f"Basic {auth}", "Content-Type": "application/json"},
    )
    try:
        try:
            response = HTTP.open(request, timeout=15)
        except HTTPError as error:
            response = error  # Core also returns JSON-RPC errors with HTTP 4xx/5xx.
        with response:
            reply = json.load(response)
    except (OSError, URLError, ValueError):
        raise RpcError() from None
    if reply["error"] is not None:
        raise RpcError(reply["error"]["code"])
    return reply["result"]


def wait_for_node(chain):
    deadline = time.monotonic() + 120
    while not STOP.is_set():
        try:
            info = rpc(chain, "getblockchaininfo")
        except RpcError:
            if time.monotonic() >= deadline:
                raise
            STOP.wait(1)
            continue
        if info["chain"] != CHAINS[chain][2]:
            raise RuntimeError("Refusing to operate on a non-regtest chain")
        return True
    return False


def mining_address(chain):
    label = MINING_ADDRESS_ARGS[chain][0]
    addresses = rpc(chain, "getaddressesbylabel", [label], wallet=True)
    return next(iter(addresses))


def initialize(chain):
    if not wait_for_node(chain):
        return None
    # The wrapper initializes in the miner container; do not race its bootstrap.
    with open("/tmp/faucet-init.lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if WALLET not in rpc(chain, "listwallets"):
            existing = {wallet["name"] for wallet in rpc(chain, "listwalletdir")["wallets"]}
            if WALLET in existing:
                rpc(chain, "loadwallet", {"filename": WALLET, "load_on_startup": True})
            else:
                rpc(chain, "createwallet", {"wallet_name": WALLET, "load_on_startup": True})
        try:
            address = mining_address(chain)
        except RpcError as error:
            if error.code != -11:  # No address has this label yet.
                raise
            address = rpc(chain, "getnewaddress", MINING_ADDRESS_ARGS[chain], wallet=True)
        remaining = BOOTSTRAP_HEIGHT - rpc(chain, "getblockcount")
        if remaining > 0 and not STOP.is_set():
            rpc(chain, "generatetoaddress", [remaining, address])
        return address


def automate(chain):
    interval = int(os.environ["AUTOMINE_INTERVAL_SECONDS"])
    if interval <= 0:
        raise ValueError("AUTOMINE_INTERVAL_SECONDS must be positive")
    while not STOP.is_set():
        try:
            address = initialize(chain)
            if address is None:
                return
            print(f"{chain} mining address: {address}", flush=True)
            while not STOP.wait(interval):
                rpc(chain, "generatetoaddress", [1, address])
        except RpcError as error:
            print(f"{chain}: {error}; retrying", flush=True)
            STOP.wait(2)


def fund(chain, address, amount):
    if not isinstance(address, str) or not re.fullmatch(r"[A-Za-z0-9]{14,150}", address):
        raise ValueError("Invalid address")
    if not isinstance(amount, (str, int, Decimal)) or isinstance(amount, bool):
        raise ValueError("Invalid amount")
    if isinstance(amount, Decimal):
        if not amount.is_finite() or amount.as_tuple().exponent < -8 or not 0 < amount <= 10:
            raise ValueError("Invalid amount")
        text = format(amount, "f")
    else:
        text = str(amount)
    if not re.fullmatch(r"[0-9]{1,3}(?:\.[0-9]{1,8})?", text):
        raise ValueError("Use a decimal amount with at most eight fractional digits")
    value = Decimal(text)
    if not 0 < value <= 10:
        raise ValueError("Amount must be greater than 0 and at most 10")
    if not rpc(chain, "validateaddress", [address])["isvalid"]:
        raise ValueError("Address is invalid for the selected chain")
    return rpc(chain, "sendtoaddress", [address, text], wallet=True)


def mine(chain, count):
    if not 1 <= count <= 1000:
        raise ValueError("Block count must be between 1 and 1000")
    return rpc(chain, "generatetoaddress", [count, mining_address(chain)])


class ResponseHandler(BaseHTTPRequestHandler):
    def setup(self):
        self.request.settimeout(10)
        super().setup()

    def respond(self, status, content, content_type="application/json", cache="no-store"):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Cache-Control", cache)
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(content)

    def send_json(self, status, payload):
        self.respond(status, json.dumps(payload).encode())

    def read_body(self, limit):
        length = int(self.headers.get("Content-Length", "0"))
        if not 1 <= length <= limit:
            raise ValueError("Invalid request length")
        return self.rfile.read(length)

    def log_message(self, *_):
        # BaseHTTPRequestHandler logs the untrusted request line by default.
        pass


class FaucetHandler(ResponseHandler):
    def do_GET(self):
        if self.path == "/":
            return self.respond(200, self.server.page, "text/html; charset=utf-8")
        self.send_json(404, {"error": "Not found"})

    def do_POST(self):
        if self.path not in ("/api/fund", "/api/mine"):
            return self.send_json(404, {"error": "Not found"})
        if self.headers.get_content_type() != "application/json":
            return self.send_json(415, {"error": "Content-Type must be application/json"})
        try:
            data = json.loads(self.read_body(MAX_BODY), parse_float=Decimal)
            chain = data.get("chain") if isinstance(data, dict) else None
            if not isinstance(chain, str) or chain not in CHAINS:
                raise ValueError("Select btc or liquid")
            if self.path == "/api/fund":
                result = {"txid": fund(chain, data.get("address"), data.get("amount"))}
            else:
                result = {"blockhash": mine(chain, 1)[0]}
        except (json.JSONDecodeError, UnicodeError, TypeError, RecursionError):
            return self.send_json(400, {"error": "Invalid JSON request"})
        except ValueError as error:
            return self.send_json(400, {"error": str(error)})
        except RpcError as error:
            return self.send_json(503, {"error": str(error)})
        self.send_json(200, result)


class EsploraHandler(ResponseHandler):
    def do_GET(self):
        self.forward()

    def do_POST(self):
        try:
            body = self.read_body(MAX_ESPLORA_BODY)
        except (ValueError, OSError):
            return self.send_json(400, {"error": "Invalid request body"})
        if self.path == "/txs/package" and self.server.chain == "btc":
            try:
                package = json.loads(body)
                if not isinstance(package, list) or not 1 <= len(package) <= 25:
                    raise ValueError()
                if not all(isinstance(tx, str) and len(tx) % 2 == 0 and re.fullmatch(r"[0-9a-fA-F]+", tx)
                           for tx in package):
                    raise ValueError()
            except (ValueError, RecursionError):
                return self.send_json(400, {"error": "Expected 1–25 hex transactions"})
            try:
                return self.send_json(200, rpc("btc", "submitpackage", [package]))
            except RpcError as error:
                return self.send_json(503 if error.code is None else 400, {"error": str(error)})
        self.forward(body)

    def forward(self, body=None):
        if not self.path.startswith("/") or self.path.startswith("//"):
            return self.send_json(400, {"error": "Expected an Esplora path"})
        upstream = "electrs-btc" if self.server.chain == "btc" else "electrs-liquid"
        try:
            request = Request(
                f"http://{upstream}:3000{self.path}",
                data=body, method=self.command,
                headers={"Content-Type": self.headers.get_content_type()} if body is not None else {},
            )
            try:
                response = HTTP.open(request, timeout=15)
            except HTTPError as error:
                response = error
            with response:
                status = response.status
                content = response.read()
                mime = response.headers.get("Content-Type", "application/octet-stream")
                cache = response.headers.get("Cache-Control", "no-store")
        except (OSError, ValueError):
            return self.send_json(502, {"error": "Esplora unavailable"})
        if status == 200 and self.path == "/fee-estimates" and content.strip() == b"{}":
            return self.send_json(200, FALLBACK_FEES)
        self.respond(status, content, mime, cache)


def serve():
    with ExitStack() as stack:
        faucet = stack.enter_context(ThreadingHTTPServer(("0.0.0.0", 3010), FaucetHandler))
        faucet.page = Path(__file__).with_name("index.html").read_bytes()
        for chain, port in (("btc", 3000), ("liquid", 3001)):
            server = stack.enter_context(ThreadingHTTPServer(("0.0.0.0", port), EsploraHandler))
            server.chain = chain
            threading.Thread(target=server.serve_forever, args=(0.1,), daemon=True).start()
            stack.callback(server.shutdown)
        faucet.timeout = 0.25
        while not STOP.is_set():
            faucet.handle_request()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("serve")
    for command in ("init", "automine", "fund", "mine"):
        sub = commands.add_parser(command)
        sub.add_argument("chain", choices=CHAINS)
        if command == "fund":
            sub.add_argument("address")
            sub.add_argument("amount")
        if command == "mine":
            sub.add_argument("count", type=int)
    args = parser.parse_args()

    if args.command == "serve":
        serve()
    elif args.command == "automine":
        automate(args.chain)
    elif args.command == "init":
        address = initialize(args.chain)
        if address is not None:
            print(f"{args.chain}: {address} (height {rpc(args.chain, 'getblockcount')})")
    elif args.command == "mine":
        print(f"{args.chain}: {json.dumps(mine(args.chain, args.count))}")
    else:
        print(fund(args.chain, args.address, args.amount))


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: STOP.set())
    signal.signal(signal.SIGINT, lambda *_: STOP.set())
    try:
        main()
    except (RpcError, ValueError, RuntimeError) as error:
        raise SystemExit(str(error)) from None
