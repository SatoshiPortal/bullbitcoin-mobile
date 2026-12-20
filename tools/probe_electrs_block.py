#!/usr/bin/env python3
"""Single-shot Electrum block header probe for isolated regtest readiness checks."""

from __future__ import annotations

import hashlib
import json
import re
import socket
import sys

_SECRET_RE = re.compile(
    r"((?:--cookie[= ]+|-?rpcpassword=))[^\s\"']+|((?:cookie[\"']?\s*[:=]\s*[\"']?))[^\s\"']+",
    re.IGNORECASE,
)


def redact_secrets(text: str) -> str:
    return _SECRET_RE.sub(lambda m: (m.group(1) or m.group(2)) + "<redacted>", text)


def _result(ok: bool, category: str, detail: str = "") -> dict[str, object]:
    cleaned = redact_secrets(detail).replace("\n", " ").strip()
    if len(cleaned) > 200:
        cleaned = cleaned[:197] + "..."
    return {"ok": ok, "category": category, "detail": cleaned}


def probe_block_header(
    expected_hash: str,
    height: int = 110,
    host: str = "127.0.0.1",
    port: int = 50000,
    timeout: float = 1.0,
) -> dict[str, object]:
    expected = expected_hash.strip().lower()
    request = (
        json.dumps({"id": 1, "method": "blockchain.block.header", "params": [height]})
        + "\n"
    ).encode("ascii")
    try:
        with socket.create_connection((host, port), timeout=timeout) as connection:
            connection.settimeout(timeout)
            connection.sendall(request)
            raw_line = connection.makefile("rb").readline()
    except ConnectionRefusedError as error:
        return _result(False, "connection_refused", str(error))
    except (socket.timeout, TimeoutError) as error:
        return _result(False, "timeout", str(error))
    except OSError as error:
        return _result(False, "socket_error", str(error))

    if not raw_line:
        return _result(False, "eof", "empty reply")

    raw_text = raw_line.decode("utf-8", errors="replace").strip()
    try:
        reply = json.loads(raw_text)
    except ValueError as error:
        return _result(False, "invalid_json", f"{error}: {raw_text}")

    if not isinstance(reply, dict):
        return _result(False, "invalid_json", raw_text)

    if reply.get("error") is not None:
        return _result(False, "rpc_error", str(reply["error"]))

    header_hex = reply.get("result")
    if not isinstance(header_hex, str):
        return _result(False, "missing_result", raw_text)

    try:
        header = bytes.fromhex(header_hex)
    except ValueError as error:
        return _result(False, "invalid_hex", str(error))

    if len(header) != 80:
        return _result(False, "bad_header_len", f"got {len(header)} bytes")

    actual = hashlib.sha256(hashlib.sha256(header).digest()).digest()[::-1].hex()
    if actual != expected:
        return _result(False, "hash_mismatch", f"expected={expected} actual={actual}")

    return _result(True, "ok")


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    if not (1 <= len(args) <= 5):
        print(
            "usage: probe_electrs_block.py <expected_hash> [height] [host] [port] [timeout]",
            file=sys.stderr,
        )
        return 2
    expected_hash = args[0]
    height = int(args[1]) if len(args) >= 2 else 110
    host = args[2] if len(args) >= 3 else "127.0.0.1"
    port = int(args[3]) if len(args) >= 4 else 50000
    timeout = float(args[4]) if len(args) >= 5 else 1.0
    outcome = probe_block_header(expected_hash, height=height, host=host, port=port, timeout=timeout)
    print(json.dumps(outcome, separators=(",", ":")))
    return 0 if outcome["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
