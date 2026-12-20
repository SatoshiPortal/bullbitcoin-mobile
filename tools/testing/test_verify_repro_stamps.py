from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path

from tools.verify_repro_stamps import (
    format_openssl_build_stamp,
    parse_epoch,
    verify_archive,
)

SCRIPT = Path(__file__).resolve().parents[1] / "verify_repro_stamps.py"
REPO_ROOT = SCRIPT.parents[1]

# 2026-12-05 00:00:00 UTC -> Saturday, single-digit day padded with two spaces.
EPOCH_SINGLE_DIGIT_DAY = 1796428800
EXPECTED_SINGLE_DIGIT_STAMP = b"built on: Sat Dec  5 00:00:00 2026 UTC"

# 2026-12-20 06:56:14 UTC -> Sunday, double-digit day.
EPOCH_DOUBLE_DIGIT_DAY = 1797749774
EXPECTED_DOUBLE_DIGIT_STAMP = b"built on: Sun Dec 20 06:56:14 2026 UTC"


class VerifyReproStampsTest(unittest.TestCase):
    def _build_archive(
        self,
        directory: str,
        filename: str,
        entries: dict[str, bytes | None],
    ) -> Path:
        archive = Path(directory) / filename
        with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as zf:
            for name, content in entries.items():
                if content is not None:
                    zf.writestr(name, content)
        return archive

    def test_formats_single_digit_day_with_perl_gmtime_padding(self):
        self.assertEqual(
            format_openssl_build_stamp(EPOCH_SINGLE_DIGIT_DAY),
            EXPECTED_SINGLE_DIGIT_STAMP,
        )

    def test_formats_double_digit_day_in_utc(self):
        self.assertEqual(
            format_openssl_build_stamp(EPOCH_DOUBLE_DIGIT_DAY),
            EXPECTED_DOUBLE_DIGIT_STAMP,
        )

    def test_rejects_empty_and_non_numeric_epoch(self):
        for bad in ("", "   ", "-1", "123abc", "Sat Dec  5 00:00:00 2026 UTC"):
            with self.assertRaises(ValueError):
                parse_epoch(bad)

    def test_accepts_apk_with_matching_compressed_stamps(self):
        stamp = EXPECTED_DOUBLE_DIGIT_STAMP
        with tempfile.TemporaryDirectory() as directory:
            apk = self._build_archive(
                directory,
                "BULL-release.apk",
                {
                    "lib/arm64-v8a/librust_lib_bull_sdk.so": b"\x00" + stamp + b"\x00",
                    "lib/arm64-v8a/librust_lib_onion.so": b"prefix\x00" + stamp + b"\x00suffix",
                    "lib/arm64-v8a/libbdk_dart_ffi.so": b"no openssl stamp",
                    "lib/arm64-v8a/librust_lib_scuttle.so": b"no openssl stamp",
                },
            )
            verified = verify_archive(
                apk,
                EPOCH_DOUBLE_DIGIT_DAY,
                expected_abis=("arm64-v8a",),
            )
            self.assertEqual(
                verified,
                [
                    "arm64-v8a/librust_lib_bull_sdk.so: built on: Sun Dec 20 06:56:14 2026 UTC",
                    "arm64-v8a/librust_lib_onion.so: built on: Sun Dec 20 06:56:14 2026 UTC",
                ],
            )

    def test_accepts_multi_abi_aab_with_matching_stamps(self):
        stamp = EXPECTED_SINGLE_DIGIT_STAMP
        abis = ("arm64-v8a", "armeabi-v7a", "x86_64")
        entries = {}
        for abi in abis:
            entries[f"base/lib/{abi}/librust_lib_bull_sdk.so"] = b"\x00" + stamp + b"\x00"
            entries[f"base/lib/{abi}/librust_lib_onion.so"] = b"\x00" + stamp + b"\x00"
            entries[f"base/lib/{abi}/libpayjoin_ffi_wrapper.so"] = b"clean"
        with tempfile.TemporaryDirectory() as directory:
            aab = self._build_archive(directory, "BULL-release.aab", entries)
            verified = verify_archive(aab, EPOCH_SINGLE_DIGIT_DAY)
            self.assertEqual(len(verified), 6)

    def test_rejects_wall_clock_mismatch_in_required_lib(self):
        with tempfile.TemporaryDirectory() as directory:
            apk = self._build_archive(
                directory,
                "BULL-release.apk",
                {
                    "lib/arm64-v8a/librust_lib_bull_sdk.so": b"\x00built on: Sun Dec 20 07:56:51 2026 UTC\x00",
                    "lib/arm64-v8a/librust_lib_onion.so": b"\x00" + EXPECTED_DOUBLE_DIGIT_STAMP + b"\x00",
                },
            )
            with self.assertRaisesRegex(ValueError, "Mismatched OpenSSL build timestamp.*librust_lib_bull_sdk.so"):
                verify_archive(apk, EPOCH_DOUBLE_DIGIT_DAY, expected_abis=("arm64-v8a",))

    def test_rejects_missing_stamp_in_required_lib(self):
        with tempfile.TemporaryDirectory() as directory:
            apk = self._build_archive(
                directory,
                "BULL-release.apk",
                {
                    "lib/arm64-v8a/librust_lib_bull_sdk.so": b"\x00" + EXPECTED_DOUBLE_DIGIT_STAMP + b"\x00",
                    "lib/arm64-v8a/librust_lib_onion.so": b"binary without build stamp",
                },
            )
            with self.assertRaisesRegex(ValueError, "Missing OpenSSL 'built on:' timestamp.*librust_lib_onion.so"):
                verify_archive(apk, EPOCH_DOUBLE_DIGIT_DAY, expected_abis=("arm64-v8a",))

    def test_rejects_multiple_stamps_in_single_lib(self):
        stamp = EXPECTED_DOUBLE_DIGIT_STAMP
        with tempfile.TemporaryDirectory() as directory:
            apk = self._build_archive(
                directory,
                "BULL-release.apk",
                {
                    "lib/arm64-v8a/librust_lib_bull_sdk.so": b"\x00" + stamp + b"\x00" + stamp + b"\x00",
                    "lib/arm64-v8a/librust_lib_onion.so": b"\x00" + stamp + b"\x00",
                },
            )
            with self.assertRaisesRegex(ValueError, "Multiple OpenSSL 'built on:' timestamps.*librust_lib_bull_sdk.so"):
                verify_archive(apk, EPOCH_DOUBLE_DIGIT_DAY, expected_abis=("arm64-v8a",))

    def test_rejects_mismatched_stamp_in_other_shipped_so(self):
        stamp = EXPECTED_DOUBLE_DIGIT_STAMP
        with tempfile.TemporaryDirectory() as directory:
            apk = self._build_archive(
                directory,
                "BULL-release.apk",
                {
                    "lib/arm64-v8a/librust_lib_bull_sdk.so": b"\x00" + stamp + b"\x00",
                    "lib/arm64-v8a/librust_lib_onion.so": b"\x00" + stamp + b"\x00",
                    "lib/arm64-v8a/libbdk_dart_ffi.so": b"\x00built on: Sun Dec 20 07:52:54 2026 UTC\x00",
                },
            )
            with self.assertRaisesRegex(ValueError, "Mismatched OpenSSL build timestamp.*libbdk_dart_ffi.so"):
                verify_archive(apk, EPOCH_DOUBLE_DIGIT_DAY, expected_abis=("arm64-v8a",))

    def test_rejects_mismatch_in_secondary_aab_abi(self):
        stamp = EXPECTED_DOUBLE_DIGIT_STAMP
        with tempfile.TemporaryDirectory() as directory:
            aab = self._build_archive(
                directory,
                "BULL-release.aab",
                {
                    "base/lib/arm64-v8a/librust_lib_bull_sdk.so": b"\x00" + stamp + b"\x00",
                    "base/lib/arm64-v8a/librust_lib_onion.so": b"\x00" + stamp + b"\x00",
                    "base/lib/armeabi-v7a/librust_lib_bull_sdk.so": b"\x00" + stamp + b"\x00",
                    "base/lib/armeabi-v7a/librust_lib_onion.so": b"\x00built on: Sun Dec 20 07:52:54 2026 UTC\x00",
                },
            )
            with self.assertRaisesRegex(ValueError, "armeabi-v7a/librust_lib_onion.so"):
                verify_archive(aab, EPOCH_DOUBLE_DIGIT_DAY)

    def test_accepts_secondary_aab_module_without_required_libs_and_labels_stamped_lib(self):
        stamp = EXPECTED_DOUBLE_DIGIT_STAMP
        with tempfile.TemporaryDirectory() as directory:
            aab = self._build_archive(
                directory,
                "BULL-release.aab",
                {
                    "base/lib/arm64-v8a/librust_lib_bull_sdk.so": b"\x00" + stamp + b"\x00",
                    "base/lib/arm64-v8a/librust_lib_onion.so": b"\x00" + stamp + b"\x00",
                    "feature_x/lib/arm64-v8a/libplain.so": b"no openssl stamp",
                    "feature_x/lib/arm64-v8a/libextra.so": b"\x00" + stamp + b"\x00",
                },
            )
            verified = verify_archive(aab, EPOCH_DOUBLE_DIGIT_DAY)
            self.assertIn(
                "feature_x/arm64-v8a/libextra.so: built on: Sun Dec 20 06:56:14 2026 UTC",
                verified,
            )

    def test_rejects_mismatch_in_secondary_aab_module(self):
        stamp = EXPECTED_DOUBLE_DIGIT_STAMP
        with tempfile.TemporaryDirectory() as directory:
            aab = self._build_archive(
                directory,
                "BULL-release.aab",
                {
                    "base/lib/arm64-v8a/librust_lib_bull_sdk.so": b"\x00" + stamp + b"\x00",
                    "base/lib/arm64-v8a/librust_lib_onion.so": b"\x00" + stamp + b"\x00",
                    "feature_x/lib/arm64-v8a/libextra.so": b"\x00built on: Sun Dec 20 07:52:54 2026 UTC\x00",
                },
            )
            with self.assertRaisesRegex(ValueError, "feature_x/arm64-v8a/libextra.so"):
                verify_archive(aab, EPOCH_DOUBLE_DIGIT_DAY)

    def test_rejects_unstamped_required_lib_in_secondary_aab_module(self):
        stamp = EXPECTED_DOUBLE_DIGIT_STAMP
        with tempfile.TemporaryDirectory() as directory:
            aab = self._build_archive(
                directory,
                "BULL-release.aab",
                {
                    "base/lib/arm64-v8a/librust_lib_bull_sdk.so": b"\x00" + stamp + b"\x00",
                    "base/lib/arm64-v8a/librust_lib_onion.so": b"\x00" + stamp + b"\x00",
                    "feature_x/lib/arm64-v8a/librust_lib_onion.so": b"stripped stamp",
                },
            )
            with self.assertRaisesRegex(ValueError, "Missing OpenSSL 'built on:' timestamp.*feature_x/arm64-v8a/librust_lib_onion.so"):
                verify_archive(aab, EPOCH_DOUBLE_DIGIT_DAY)

    def test_rejects_missing_required_lib_and_invalid_archive(self):
        stamp = EXPECTED_DOUBLE_DIGIT_STAMP
        with tempfile.TemporaryDirectory() as directory:
            apk = self._build_archive(
                directory,
                "BULL-release.apk",
                {"lib/arm64-v8a/librust_lib_bull_sdk.so": b"\x00" + stamp + b"\x00"},
            )
            with self.assertRaisesRegex(ValueError, "Missing required OpenSSL library: arm64-v8a/librust_lib_onion.so"):
                verify_archive(apk, EPOCH_DOUBLE_DIGIT_DAY, expected_abis=("arm64-v8a",))

            corrupt = Path(directory) / "corrupt.apk"
            corrupt.write_bytes(b"not a zip")
            with self.assertRaisesRegex(ValueError, "Invalid archive"):
                verify_archive(corrupt, EPOCH_DOUBLE_DIGIT_DAY)

    def test_makefile_wires_cargo_env_and_repro_stamps_for_apk_and_aab(self):
        for extra_args in ([], ["FORMAT=aab"]):
            plan = subprocess.run(
                ["make", "-n", "android", "release", *extra_args],
                cwd=REPO_ROOT,
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(plan.returncode, 0, plan.stderr)
            self.assertIn("SOURCE_DATE_EPOCH", plan.stdout)
            self.assertIn("config.toml", plan.stdout)
            self.assertIn("verify-repro-stamps ARCHIVE=", plan.stdout)

        with tempfile.TemporaryDirectory() as directory:
            apk = self._build_archive(
                directory,
                "BULL-release.apk",
                {
                    "lib/arm64-v8a/librust_lib_bull_sdk.so": b"\x00" + EXPECTED_DOUBLE_DIGIT_STAMP + b"\x00",
                    "lib/arm64-v8a/librust_lib_onion.so": b"\x00" + EXPECTED_DOUBLE_DIGIT_STAMP + b"\x00",
                },
            )
            via_make = subprocess.run(
                [
                    "make",
                    "--no-print-directory",
                    "verify-repro-stamps",
                    f"ARCHIVE={apk}",
                    f"REPRO_EPOCH={EPOCH_DOUBLE_DIGIT_DAY}",
                ],
                cwd=REPO_ROOT,
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(via_make.returncode, 0, via_make.stdout + via_make.stderr)
            self.assertIn("arm64-v8a/librust_lib_bull_sdk.so", via_make.stdout)
            self.assertIn("arm64-v8a/librust_lib_onion.so", via_make.stdout)

            # An exported REPRO_EPOCH env var must not override the commit epoch.
            env_plan = subprocess.run(
                ["make", "-n", "verify-repro-stamps", f"ARCHIVE={apk}"],
                cwd=REPO_ROOT,
                env={**os.environ, "REPRO_EPOCH": "1"},
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(env_plan.returncode, 0, env_plan.stderr)
            self.assertIn('epoch="";', env_plan.stdout)


if __name__ == "__main__":
    unittest.main()
