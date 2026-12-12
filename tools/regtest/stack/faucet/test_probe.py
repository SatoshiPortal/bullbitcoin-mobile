import io
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import MagicMock, call, patch

import probe


HEIGHT = 120
BLOCK_HASH = "ab" * 32
HEADER = "12" * 80
ORACLE = ("blindbit", 8000)
ELECTRUM = ("electrs-btc", 50000)
TWEAKS = f"/tweak-index/{HEIGHT}?dustLimit=1000"
FILTERS = (f"/filter/new-utxos/{HEIGHT}", f"/filter/spent/{HEIGHT}")


class BlindbitScanTest(unittest.TestCase):
    def setUp(self):
        self.responses = {
            "/block-height": {"block_height": HEIGHT},
            # /info can advance independently from the sampled height.
            "/info": {
                "network": "regtest",
                "height": HEIGHT + 1,
                "tweaks_only": False,
                "tweaks_full_basic": False,
                "tweaks_full_with_dust_filter": True,
                "tweaks_cut_through_with_dust_filter": False,
            },
            **{path: {"block_hash": BLOCK_HASH, "data": "00"} for path in FILTERS},
            TWEAKS: [],
        }
        self.core_responses = {
            "getblockchaininfo": {"chain": "regtest", "blocks": HEIGHT},
            "getblockhash": BLOCK_HASH,
            "getblockheader": HEADER,
        }
        self.http = self.enterContext(patch.object(
            probe, "blindbit_request", side_effect=lambda _, path: self.responses[path]
        ))
        self.rpc = self.enterContext(patch.object(
            probe, "rpc", side_effect=lambda _, method, *args, **kw: self.core_responses[method]
        ))
        self.electrum = self.enterContext(patch.object(probe, "electrum"))

    def scan(self):
        return probe.blindbit_scan(ORACLE, ELECTRUM, None)

    def test_same_chain_uses_one_height_and_all_scan_endpoints(self):
        self.assertIn(str(HEIGHT), self.scan())
        self.assertEqual(self.http.call_args_list, [
            call(ORACLE, path) for path in ("/block-height", "/info", *FILTERS, TWEAKS)
        ])
        self.assertEqual(self.rpc.call_args_list, [
            call("btc", "getblockchaininfo", None, endpoint=None),
            call("btc", "getblockhash", [HEIGHT], endpoint=None),
            call("btc", "getblockheader", [BLOCK_HASH, False], endpoint=None),
        ])
        self.electrum.assert_called_once_with(*ELECTRUM, bytes.fromhex(HEADER), height=HEIGHT)

    def test_one_block_lag_with_nonempty_tweaks(self):
        self.core_responses["getblockchaininfo"]["blocks"] = HEIGHT + 1
        self.responses[TWEAKS] = ["02" + "ab" * 32]
        self.assertIn(str(HEIGHT), self.scan())

    def test_reject_stale_or_ahead_index(self):
        for tip in (HEIGHT - 1, HEIGHT + 2):
            with self.subTest(tip=tip):
                self.core_responses["getblockchaininfo"]["blocks"] = tip
                with self.assertRaisesRegex(probe.BlindbitProbeError, "/block-height.*one block"):
                    self.scan()

    def test_reject_malformed_or_bootstrapping_height(self):
        for height in ("120", 120.0, True, None, 109):
            with self.subTest(height=height):
                self.responses["/block-height"]["block_height"] = height
                with self.assertRaisesRegex(probe.BlindbitProbeError, "/block-height.*integer"):
                    self.scan()

    def test_reject_other_network_or_invalid_core_tip(self):
        for core in ({"chain": "main", "blocks": HEIGHT}, {"chain": "regtest", "blocks": True}):
            with self.subTest(core=core):
                self.core_responses["getblockchaininfo"] = core
                with self.assertRaisesRegex(probe.BlindbitProbeError, "getblockchaininfo.*regtest"):
                    self.scan()

    def test_reject_incompatible_info(self):
        info = self.responses["/info"]
        for key, value in (
            ("network", "signet"), ("height", "120"), ("tweaks_only", True),
            ("tweaks_full_basic", True), ("tweaks_full_with_dust_filter", False),
            ("tweaks_cut_through_with_dust_filter", True), ("tweaks_full_with_dust_filter", 1),
        ):
            with self.subTest(key=key, value=value):
                self.responses["/info"] = {**info, key: value}
                with self.assertRaisesRegex(probe.BlindbitProbeError, "/info:"):
                    self.scan()

    def test_reject_invalid_core_hash_and_header(self):
        for method in ("getblockhash", "getblockheader"):
            with self.subTest(method=method), patch.dict(self.core_responses, {method: "bad"}):
                with self.assertRaisesRegex(probe.BlindbitProbeError, f"Core {method}: invalid"):
                    self.scan()

    def test_reject_missing_wrong_chain_or_bad_encoding_for_either_filter(self):
        for path in FILTERS:
            for response in (
                None, {"block_hash": "cd" * 32, "data": "00"},
                *({"block_hash": BLOCK_HASH, "data": data} for data in ("", "0", "zz", "00 ", None)),
            ):
                with self.subTest(path=path, response=response), patch.dict(self.responses, {path: response}):
                    with self.assertRaisesRegex(probe.BlindbitProbeError, path):
                        self.scan()

    def test_reject_missing_or_malformed_tweaks(self):
        for value in (None, {}, ["02"], ["xx" * 33], ["  " * 33], [42]):
            with self.subTest(value=value):
                self.responses[TWEAKS] = value
                with self.assertRaisesRegex(probe.BlindbitProbeError, r"tweak-index/120\?dustLimit=1000"):
                    self.scan()

    def test_reject_other_electrum_chain_at_same_height(self):
        self.electrum.side_effect = ValueError("private remote data")
        with self.assertRaisesRegex(probe.BlindbitProbeError, "Electrum.*120.*differs") as raised:
            self.scan()
        self.assertNotIn("private remote data", str(raised.exception))


class BlindbitTransportTest(unittest.TestCase):
    def test_header_comparison_queries_sampled_height(self):
        sock = MagicMock()
        sock.__enter__.return_value = sock
        sock.makefile.return_value.__enter__.return_value = io.BytesIO(
            b'{"id":1,"result":"' + HEADER.encode() + b'"}\n'
        )
        with patch.object(probe.socket, "create_connection", return_value=sock):
            with self.assertRaisesRegex(ValueError, f"header at {HEIGHT} does not match"):
                probe.electrum(*ELECTRUM, bytes(80), height=HEIGHT)
        sock.sendall.assert_called_once_with(
            b'{"id": 1, "method": "blockchain.block.header", "params": [120]}\n'
        )

    def test_forward_check_uses_only_empty_object_and_requires_404(self):
        for status in (404, 400, 302, 200):
            with self.subTest(status=status), patch.object(probe.http.client, "HTTPConnection") as connection:
                response = connection.return_value.getresponse.return_value
                response.__enter__.return_value = response
                response.status = status
                if status == 404:
                    probe.blindbit_request(ORACLE, "/forward-tx", expected_status=404)
                else:
                    with self.assertRaisesRegex(probe.BlindbitProbeError, f"HTTP {status}, expected 404"):
                        probe.blindbit_request(ORACLE, "/forward-tx", expected_status=404)
                connection.return_value.request.assert_called_once_with(
                    "POST", "/forward-tx", body=b"{}", headers={"Content-Type": "application/json"}
                )
                response.read.assert_not_called()

    def test_get_failure_reports_only_path_and_status(self):
        for path in (*FILTERS, TWEAKS):
            with self.subTest(path=path), patch.object(probe.http.client, "HTTPConnection") as connection:
                response = connection.return_value.getresponse.return_value
                response.__enter__.return_value = response
                response.status = 500
                with self.assertRaises(probe.BlindbitProbeError) as raised:
                    probe.blindbit_request(ORACLE, path)
                self.assertEqual(str(raised.exception), f"{path}: HTTP 500, expected 200")
                connection.return_value.request.assert_called_once_with("GET", path)
                response.read.assert_not_called()


class BlindbitSelectionTest(unittest.TestCase):
    def run_probe(self, mode, *options):
        def core_http(host, port, path):
            return {
                "/blocks/tip/height": b"120",
                "/fee-estimates": b'{"1":2}',
                "/v2/version": b'{"version":"regtest"}',
                "/v2/swap/reverse": b'{"BTC":{"BTC":{},"L-BTC":{}}}',
                "/": b"faucet",
            }[path]

        def core_rpc(chain, method, params, *, endpoint):
            if method == "getblockhash":
                return BLOCK_HASH
            if method == "getblockheader":
                return HEADER
            raise AssertionError(method)

        with (
            patch.object(probe.sys, "argv", ["probe.py", mode, *options]),
            patch.object(probe, "get", side_effect=core_http),
            patch.object(probe, "rpc", side_effect=core_rpc) as rpc,
            patch.object(probe, "electrum"),
            patch.object(probe, "websocket"),
            patch.object(probe, "blindbit_request") as request,
            patch.object(probe, "blindbit_scan") as scan,
            redirect_stdout(io.StringIO()),
            redirect_stderr(io.StringIO()) as errors,
        ):
            result = probe.main()
            self.assertEqual(result, 0, errors.getvalue())
            request.assert_not_called()
            return scan, rpc

    def test_core_only_never_queries_blindbit(self):
        for mode in ("health", "smoke"):
            with self.subTest(mode=mode):
                scan, _ = self.run_probe(mode)
                scan.assert_not_called()

    def test_opt_in_queries_once_in_both_modes(self):
        for mode in ("health", "smoke"):
            with self.subTest(mode=mode):
                scan, _ = self.run_probe(mode, "--blindbit")
                scan.assert_called_once_with(ORACLE, ELECTRUM, None)

    def test_host_mode_keeps_core_rpc_local_with_remapped_ports(self):
        with patch.dict(probe.os.environ, {
            "BLINDBIT_PORT": "18000", "ELECTRUM_BTC_PORT": "51000", "BTC_RPC_PORT": "19443",
        }):
            scan, rpc = self.run_probe("smoke", "--blindbit", "--host", "regtest.example")
        scan.assert_called_once_with(
            ("regtest.example", 18000), ("regtest.example", 51000), "127.0.0.1:19443"
        )
        self.assertEqual(rpc.call_args_list[:2], [
            call("btc", "getblockhash", [0], endpoint="127.0.0.1:19443"),
            call("btc", "getblockheader", [BLOCK_HASH, False], endpoint="127.0.0.1:19443"),
        ])
        self.assertTrue(all(item.kwargs["endpoint"].startswith("127.0.0.1:") for item in rpc.call_args_list))
