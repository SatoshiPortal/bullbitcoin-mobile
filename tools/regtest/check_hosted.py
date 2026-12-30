"""Read-only reachability check of Bull Bitcoin's regtest.

Usage: python3 tools/regtest/check_hosted.py tools/regtest/hosted.json

Every check only reads: Esplora, explorer and Electrum tips, the Boltz version and its
websocket handshake, the Blindbit index, the Payjoin directory through its relay,
the Ark server, the exchange's sites when the file names them and, when it names
one and TOR_SOCKS=host:port a Tor SOCKS proxy, the RecoverBull key server info.
The exchange and the key server may ask for the regtest login, which this check
never sends. Exits non-zero on any failure.
"""

import base64
import http.client
import json
import os
import socket
import ssl
import sys
import urllib.error
import urllib.parse
import urllib.request

TIMEOUT = 20


def get(url):
    request = urllib.request.Request(url, headers={"User-Agent": "regtest-check"})
    with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
        return response.status, response.read()


def tip(url):
    status, body = get(url.rstrip("/") + "/blocks/tip/height")
    height = int(body)
    assert status == 200 and height > 0
    return height


def explorer(url):
    """The web page answers and its API reports a tip."""
    status, body = get(url)
    assert status == 200 and b"<html" in body.lower()
    return tip(url.rstrip("/") + "/api")


def electrum_tip(url):
    endpoint = urllib.parse.urlsplit(url)
    assert endpoint.scheme == "ssl", url
    context = ssl.create_default_context()
    with socket.create_connection((endpoint.hostname, endpoint.port), TIMEOUT) as raw:
        with context.wrap_socket(raw, server_hostname=endpoint.hostname) as tls:
            request = {"id": 1, "method": "blockchain.headers.subscribe", "params": []}
            tls.sendall(json.dumps(request).encode() + b"\n")
            reply = json.loads(tls.makefile("rb").readline())
    return reply["result"]["height"]


def boltz(url):
    status, body = get(url.rstrip("/") + "/version")
    assert status == 200
    return json.loads(body)["version"]


def blindbit(url):
    status, body = get(url.rstrip("/") + "/info")
    info = json.loads(body)
    assert status == 200 and info["network"] == "regtest"
    return info["height"]


def websocket(url):
    endpoint = urllib.parse.urlsplit(url)
    assert endpoint.scheme == "wss", url
    context = ssl.create_default_context()
    key = base64.b64encode(os.urandom(16)).decode()
    request = (
        f"GET {endpoint.path or '/'} HTTP/1.1\r\nHost: {endpoint.hostname}\r\n"
        "Upgrade: websocket\r\nConnection: Upgrade\r\n"
        f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n"
    )
    with socket.create_connection((endpoint.hostname, endpoint.port or 443), TIMEOUT) as raw:
        with context.wrap_socket(raw, server_hostname=endpoint.hostname) as tls:
            tls.sendall(request.encode())
            status = tls.makefile("rb").readline().decode().strip()
    assert " 101 " in status + " ", status
    return status


def payjoin(directory, relay):
    """Reads the directory's OHTTP keys through the relay, as the app does."""
    target = urllib.parse.urlsplit(directory)
    proxy = urllib.parse.urlsplit(relay)
    authority = f"{target.hostname}:{target.port or 443}"
    connection = http.client.HTTPSConnection(proxy.hostname, proxy.port or 443, timeout=TIMEOUT)
    connection.connect()
    connection.sock.sendall(f"CONNECT {authority} HTTP/1.1\r\nHost: {authority}\r\n\r\n".encode())
    head = b""
    while b"\r\n\r\n" not in head:
        chunk = connection.sock.recv(1)
        assert chunk, "relay closed the connection"
        head += chunk
    assert b" 200" in head.splitlines()[0], head.splitlines()[0]
    tls = ssl.MemoryBIO(), ssl.MemoryBIO()
    inner = ssl.create_default_context().wrap_bio(*tls, server_hostname=target.hostname)

    def pump(step):
        while True:
            try:
                return step()
            except ssl.SSLWantReadError:
                connection.sock.sendall(tls[1].read())
                data = connection.sock.recv(65536)
                assert data, "relay closed the tunnel"
                tls[0].write(data)

    pump(inner.do_handshake)
    inner.write(
        f"GET /.well-known/ohttp-gateway HTTP/1.1\r\nHost: {target.hostname}\r\n"
        "Accept: application/ohttp-keys\r\nConnection: close\r\n\r\n".encode()
    )
    connection.sock.sendall(tls[1].read())
    status = pump(lambda: inner.read(4096)).splitlines()[0].decode()
    connection.close()
    assert " 200" in status, status
    return status


def ark(url):
    status, _ = get(url)
    assert status < 400
    return status


def exchange(url):
    try:
        status, _ = get(url)
    except urllib.error.HTTPError as error:
        status = error.code
        login = error.headers.get("www-authenticate", "").lower()
        assert status == 401 and login.startswith("basic"), status
    return status


def recoverbull(url, proxy):
    host, port = proxy.rsplit(":", 1)
    target = urllib.parse.urlsplit(url)
    with socket.create_connection((host, int(port)), TIMEOUT * 3) as sock:
        sock.sendall(b"\x05\x01\x00")
        assert sock.recv(2) == b"\x05\x00", "SOCKS5 handshake refused"
        name = target.hostname.encode()
        sock.sendall(
            b"\x05\x01\x00\x03"
            + bytes([len(name)])
            + name
            + (target.port or 80).to_bytes(2, "big")
        )
        reply = sock.recv(10)
        assert reply[1] == 0, f"SOCKS5 connect failed: {reply[1]}"
        sock.sendall(
            f"GET /info HTTP/1.1\r\nHost: {target.hostname}\r\nConnection: close\r\n\r\n".encode()
        )
        head = sock.makefile("rb").read(4096).decode(errors="replace").lower()
    status = head.splitlines()[0].strip() if head else "no answer"
    login = " 401 " in status + " " and "\r\nwww-authenticate: basic" in head
    assert " 200 " in status + " " or login, status
    return status


def main():
    with open(sys.argv[1], encoding="utf-8") as config:
        defines = json.load(config)
    checks = [
        ("Esplora Bitcoin", tip, defines["BULL_REGTEST_ESPLORA_BITCOIN"]),
        ("Esplora Liquid", tip, defines["BULL_REGTEST_ESPLORA_LIQUID"]),
        ("Bitcoin explorer", explorer, defines["BULL_REGTEST_EXPLORER_BITCOIN"]),
        ("Liquid explorer", explorer, defines["BULL_REGTEST_EXPLORER_LIQUID"]),
        ("Electrum Bitcoin", electrum_tip, defines["BULL_REGTEST_ELECTRUM_BITCOIN"]),
        ("Electrum Liquid", electrum_tip, defines["BULL_REGTEST_ELECTRUM_LIQUID"]),
        ("Boltz API", boltz, defines["BULL_REGTEST_BOLTZ_API"]),
        ("Boltz websocket", websocket, defines["BULL_REGTEST_BOLTZ_WS"]),
        ("Blindbit", blindbit, defines["BULL_REGTEST_BLINDBIT"]),
        (
            "Payjoin through its relay",
            lambda directory: payjoin(directory, defines["BULL_REGTEST_PAYJOIN_RELAY"]),
            defines["BULL_REGTEST_PAYJOIN_DIRECTORY"],
        ),
        ("Ark server", ark, defines["BULL_ARK_REGTEST_URL"]),
    ]
    checks += [
        (name, exchange, defines[key])
        for name, key in [
            ("Exchange API", "BULL_REGTEST_EXCHANGE_API"),
            ("Exchange sign-in", "BULL_REGTEST_EXCHANGE_ACCOUNTS"),
            ("Exchange web app", "BULL_REGTEST_EXCHANGE_APP"),
        ]
        if defines.get(key)
    ]
    failed = False
    for name, check, url in checks:
        try:
            print(f"ok   {name}: {check(url)}")
        except Exception as error:  # noqa: BLE001 - report every failing service
            failed = True
            print(f"FAIL {name} ({url}): {error}")
    proxy = os.environ.get("TOR_SOCKS")
    url = defines.get("BULL_REGTEST_RECOVERBULL")
    if not url:
        print("skip RecoverBull: this regtest has no key server")
    elif proxy:
        try:
            print(f"ok   RecoverBull: {recoverbull(url, proxy)}")
        except Exception as error:  # noqa: BLE001
            failed = True
            print(f"FAIL RecoverBull ({url}): {error}")
    else:
        print("skip RecoverBull: set TOR_SOCKS=host:port to check the onion service")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
