from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile
import textwrap
import unittest
from pathlib import Path

from tools.testing.test_ci_cache_keys import ANALYZE_YML, _extract_block, _extract_top_job


SCRIPT = Path(__file__).resolve().parents[1] / "verify_packed_native_assets.py"


class VerifyPackedNativeAssetsTest(unittest.TestCase):
    def _create_hook(
        self,
        root: Path,
        package: str,
        build_hash: str,
        *,
        rel_so: str | None = None,
        flat_schema: bool = False,
        abs_so: Path | None = None,
        status: str = "success",
        timestamp: str | None = None,
        create_so_file: bool = True,
    ) -> tuple[Path, Path | None]:
        hook_dir = root / ".dart_tool" / "hooks_runner" / package / build_hash
        hook_dir.mkdir(parents=True, exist_ok=True)
        output_file = hook_dir / "output.json"

        so_path: Path | None = None
        assets = []
        if abs_so is not None:
            so_target = abs_so
            assets.append({"file": str(so_target)} if flat_schema else {"encoding": {"file": str(so_target)}})
        elif rel_so is not None:
            so_path = root / rel_so
            if create_so_file:
                so_path.parent.mkdir(parents=True, exist_ok=True)
                so_path.write_bytes(b"ELF")
            asset = {"file": str(so_path)} if flat_schema else {"encoding": {"file": str(so_path)}}
            assets.append(asset)

        payload = {
            "assets": assets,
            "assets_for_linking": {},
            "status": status,
        }
        if timestamp is not None:
            payload["timestamp"] = timestamp
        output_file.write_text(json.dumps(payload), encoding="utf-8")
        return output_file, so_path

    def _write_manifest(self, manifest_path: Path, root: Path, paths: list[Path]) -> None:
        rel_entries = [p.relative_to(root).as_posix().encode("utf-8") for p in paths]
        manifest_path.write_bytes(b"\0".join(rel_entries) + b"\0")

    def _run_cli(self, root: Path, manifest_path: Path) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, str(SCRIPT), "--root", str(root), "--manifest", str(manifest_path)],
            text=True,
            capture_output=True,
            check=False,
        )

    def test_prepare_packs_zxing_library_without_intermediates(self):
        workflow = ANALYZE_YML.read_text(encoding="utf-8")
        prepare = _extract_top_job(workflow, "prepare-x64")
        pack = _extract_block(prepare, "- name: Pack generated code and Native Assets")
        script = textwrap.dedent(pack.split("run: |\n", 1)[1])

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            subprocess.run(["git", "init", "-q"], cwd=root, check=True)
            (root / ".gitignore").write_text("/lib/generated/\n", encoding="utf-8")
            for rel in ("lib/generated/l10n/localization.dart", "lib/generated/novlang/fixture.dart"):
                generated = root / rel
                generated.parent.mkdir(parents=True, exist_ok=True)
                generated.touch()
            (root / "tools").mkdir()
            shutil.copyfile(SCRIPT, root / "tools" / SCRIPT.name)

            library = Path(".dart_tool/hooks_runner/shared/flutter_zxing/build/6b4ebf10e7/libfzx.so")
            self._create_hook(root, "flutter_zxing", "6b4ebf10e7", rel_so=library.as_posix())
            for rel in ("out0.o", "part0/6b4ebf10e7/libfzx_core0.a"):
                intermediate = root / library.parent / rel
                intermediate.parent.mkdir(parents=True, exist_ok=True)
                intermediate.touch()

            result = subprocess.run(
                ["bash", "-eo", "pipefail", "-c", script],
                cwd=root,
                env={**os.environ, "RUNNER_TEMP": directory},
                text=True,
                capture_output=True,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            with tarfile.open(root / "flutter-codegen.tar.gz") as archive:
                names = archive.getnames()
                self.assertIn(library.as_posix(), names)
                self.assertFalse(any(name.endswith((".o", ".a")) for name in names))
                checksums = archive.extractfile(".dart_tool/hooks_runner/ci_packed_checksums.sha256")
                self.assertIn(library.as_posix(), checksums.read().decode("utf-8"))

    def test_succeeds_for_flat_and_encoded_native_libraries(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "manifest"
            ark_out, ark_so = self._create_hook(
                root,
                "ark",
                "6b4ebf10e7",
                rel_so=".dart_tool/hooks_runner/shared/ark/build/6b4ebf10e7/target/x86_64-unknown-linux-gnu/release/librust_lib_scuttle.so",
            )
            sqlite_out, sqlite_so = self._create_hook(
                root,
                "sqlite3",
                "6b4ebf10e7",
                rel_so=".dart_tool/hooks_runner/shared/sqlite3/build/download-6739a37e/libsqlite3mc.so",
                flat_schema=True,
            )
            objc_out, _ = self._create_hook(root, "objective_c", "6b4ebf10e7")
            self._write_manifest(manifest, root, [ark_out, ark_so, sqlite_out, sqlite_so, objc_out])

            result = self._run_cli(root, manifest)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Verified 2 packed Native Assets shared libraries.", result.stdout)

    def test_fails_when_one_declared_so_is_omitted_from_manifest(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "manifest"
            ark_out, ark_so = self._create_hook(
                root,
                "ark",
                "6b4ebf10e7",
                rel_so=".dart_tool/hooks_runner/shared/ark/build/6b4ebf10e7/target/x86_64-unknown-linux-gnu/release/librust_lib_scuttle.so",
            )
            sqlite_out, _sqlite_so = self._create_hook(
                root,
                "sqlite3",
                "6b4ebf10e7",
                rel_so=".dart_tool/hooks_runner/shared/sqlite3/build/cmake-123/libsqlite3mc.so",
            )
            # Omit sqlite_so even though ark_so is present.
            self._write_manifest(manifest, root, [ark_out, ark_so, sqlite_out])

            result = self._run_cli(root, manifest)

        self.assertEqual(result.returncode, 1)
        self.assertIn("missing from pack manifest", result.stderr)
        self.assertIn("libsqlite3mc.so", result.stderr)

    def test_fails_when_declared_so_is_missing_on_disk(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "manifest"
            ark_out, ark_so = self._create_hook(
                root,
                "ark",
                "6b4ebf10e7",
                rel_so=".dart_tool/hooks_runner/shared/ark/build/6b4ebf10e7/target/x86_64-unknown-linux-gnu/release/librust_lib_scuttle.so",
            )
            self._write_manifest(manifest, root, [ark_out, ark_so])
            ark_so.unlink()

            result = self._run_cli(root, manifest)

        self.assertEqual(result.returncode, 1)
        self.assertIn("does not exist on disk", result.stderr)

    def test_fails_when_no_output_json_exists(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "manifest"
            dummy = root / "foo.g.dart"
            dummy.write_text("", encoding="utf-8")
            self._write_manifest(manifest, root, [dummy])

            result = self._run_cli(root, manifest)

        self.assertEqual(result.returncode, 1)
        self.assertIn("No Native Assets output.json files found", result.stderr)

    def test_fails_when_zero_so_libraries_are_declared(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "manifest"
            objc_out, _ = self._create_hook(root, "objective_c", "6b4ebf10e7")
            self._write_manifest(manifest, root, [objc_out])

            result = self._run_cli(root, manifest)

        self.assertEqual(result.returncode, 1)
        self.assertIn("No Native Assets shared libraries (.so) declared", result.stderr)

    def test_fails_when_declared_so_escapes_workspace_root(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / "ws"
            root.mkdir()
            outside = Path(directory) / "outside.so"
            outside.write_bytes(b"ELF")
            manifest = root / "manifest"
            ark_out, _ = self._create_hook(root, "ark", "6b4ebf10e7", abs_so=outside)
            self._write_manifest(manifest, root, [ark_out])

            result = self._run_cli(root, manifest)

        self.assertEqual(result.returncode, 1)
        self.assertIn("escapes workspace root", result.stderr)

    def test_ignores_stale_hash_record_when_newer_record_succeeds(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "manifest"
            self._create_hook(
                root,
                "ark",
                "000stale00",
                rel_so=".dart_tool/hooks_runner/shared/ark/build/000stale00/missing.so",
                status="failure",
                timestamp="2026-12-01 00:00:00.000",
                create_so_file=False,
            )
            ark_out, ark_so = self._create_hook(
                root,
                "ark",
                "6b4ebf10e7",
                rel_so=".dart_tool/hooks_runner/shared/ark/build/6b4ebf10e7/target/x86_64-unknown-linux-gnu/release/librust_lib_scuttle.so",
                status="success",
                timestamp="2026-12-17 16:31:38.000",
            )
            self._write_manifest(manifest, root, [ark_out, ark_so])

            result = self._run_cli(root, manifest)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Verified 1 packed Native Assets shared libraries.", result.stdout)

    def test_ignores_stale_package_directory_omitted_from_package_config(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            package_config = root / ".dart_tool" / "package_config.json"
            package_config.parent.mkdir(parents=True, exist_ok=True)
            package_config.write_text(json.dumps({"packages": [{"name": "ark"}]}), encoding="utf-8")
            manifest = root / "manifest"
            self._create_hook(
                root,
                "removed_pkg",
                "deadbeef01",
                rel_so=".dart_tool/hooks_runner/shared/removed_pkg/build/deadbeef01/libgone.so",
                create_so_file=False,
            )
            ark_out, ark_so = self._create_hook(
                root,
                "ark",
                "6b4ebf10e7",
                rel_so=".dart_tool/hooks_runner/shared/ark/build/6b4ebf10e7/target/x86_64-unknown-linux-gnu/release/librust_lib_scuttle.so",
            )
            self._write_manifest(manifest, root, [ark_out, ark_so])

            result = self._run_cli(root, manifest)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Verified 1 packed Native Assets shared libraries.", result.stdout)

    def test_fails_when_versioned_so_is_omitted_from_manifest(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "manifest"
            ark_out, _ = self._create_hook(
                root,
                "ark",
                "6b4ebf10e7",
                rel_so=".dart_tool/hooks_runner/shared/ark/build/6b4ebf10e7/target/x86_64-unknown-linux-gnu/release/libfoo.so.1",
            )
            self._write_manifest(manifest, root, [ark_out])

            result = self._run_cli(root, manifest)

        self.assertEqual(result.returncode, 1)
        self.assertIn("missing from pack manifest", result.stderr)
        self.assertIn("libfoo.so.1", result.stderr)

    def test_succeeds_for_symlinked_so_when_link_and_target_are_packed(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "manifest"
            ark_out, target_so = self._create_hook(
                root,
                "ark",
                "6b4ebf10e7",
                rel_so=".dart_tool/hooks_runner/shared/ark/build/6b4ebf10e7/target/x86_64-unknown-linux-gnu/release/libfoo.so.1",
            )
            link_so = target_so.parent / "libfoo.so"
            link_so.symlink_to("libfoo.so.1")
            ark_out.write_text(
                json.dumps({"assets": [{"encoding": {"file": str(link_so)}}], "assets_for_linking": {}, "status": "success"}),
                encoding="utf-8",
            )
            self._write_manifest(manifest, root, [ark_out, link_so, target_so])

            result = self._run_cli(root, manifest)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Verified 1 packed Native Assets shared libraries.", result.stdout)

    def test_fails_when_symlinked_so_target_is_omitted_from_manifest(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "manifest"
            ark_out, target_so = self._create_hook(
                root,
                "ark",
                "6b4ebf10e7",
                rel_so=".dart_tool/hooks_runner/shared/ark/build/6b4ebf10e7/target/x86_64-unknown-linux-gnu/release/libfoo.so.1",
            )
            link_so = target_so.parent / "libfoo.so"
            link_so.symlink_to("libfoo.so.1")
            ark_out.write_text(
                json.dumps({"assets": [{"encoding": {"file": str(link_so)}}], "assets_for_linking": {}, "status": "success"}),
                encoding="utf-8",
            )
            self._write_manifest(manifest, root, [ark_out, link_so])

            result = self._run_cli(root, manifest)

        self.assertEqual(result.returncode, 1)
        self.assertIn("symlink target missing from pack manifest", result.stderr)
        self.assertIn("libfoo.so.1", result.stderr)

    def test_fails_when_symlinked_so_target_escapes_workspace_root(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / "ws"
            root.mkdir()
            outside = Path(directory) / "outside.so"
            outside.write_bytes(b"ELF")
            manifest = root / "manifest"
            ark_out, _ = self._create_hook(root, "ark", "6b4ebf10e7")
            link_dir = root / ".dart_tool" / "hooks_runner" / "shared" / "ark" / "build" / "6b4ebf10e7"
            link_dir.mkdir(parents=True, exist_ok=True)
            link_so = link_dir / "libescape.so"
            link_so.symlink_to(outside)
            ark_out.write_text(
                json.dumps({"assets": [{"encoding": {"file": str(link_so)}}], "assets_for_linking": {}, "status": "success"}),
                encoding="utf-8",
            )
            self._write_manifest(manifest, root, [ark_out, link_so])

            result = self._run_cli(root, manifest)

        self.assertEqual(result.returncode, 1)
        self.assertIn("symlink target escapes workspace root", result.stderr)

    def test_write_and_check_checksums_detects_changed_and_missing_outputs(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "manifest"
            checksums = root / ".dart_tool" / "hooks_runner" / "ci_packed_checksums.sha256"
            ark_out, ark_so = self._create_hook(
                root,
                "ark",
                "6b4ebf10e7",
                rel_so=".dart_tool/hooks_runner/shared/ark/build/6b4ebf10e7/target/x86_64-unknown-linux-gnu/release/librust_lib_scuttle.so",
            )
            self._write_manifest(manifest, root, [ark_out, ark_so])

            write_res = subprocess.run(
                [
                    sys.executable,
                    str(SCRIPT),
                    "--root",
                    str(root),
                    "--manifest",
                    str(manifest),
                    "--write-checksums",
                    str(checksums),
                ],
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(write_res.returncode, 0, write_res.stderr)
            self.assertTrue(checksums.is_file())

            ok_res = subprocess.run(
                [sys.executable, str(SCRIPT), "--root", str(root), "--check-checksums", str(checksums)],
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(ok_res.returncode, 0, ok_res.stderr)
            self.assertIn("Verified Native Assets hook outputs were not rerun.", ok_res.stdout)

            ark_out.write_text(ark_out.read_text(encoding="utf-8") + " ", encoding="utf-8")
            warn_res = subprocess.run(
                [sys.executable, str(SCRIPT), "--root", str(root), "--check-checksums", str(checksums), "--warn-only"],
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(warn_res.returncode, 0, warn_res.stderr)
            self.assertIn("::warning::Native Assets hook output changed:", warn_res.stdout)
            self.assertIn("ark/6b4ebf10e7/output.json", warn_res.stdout)

            ark_so.unlink()
            fail_res = subprocess.run(
                [sys.executable, str(SCRIPT), "--root", str(root), "--check-checksums", str(checksums)],
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(fail_res.returncode, 1)
            self.assertIn("ERROR: Native Assets hook output changed:", fail_res.stderr)
            self.assertIn("ERROR: Native Assets hook output missing:", fail_res.stderr)
