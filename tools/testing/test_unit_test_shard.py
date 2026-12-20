import os
import subprocess
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).resolve().parents[1] / "unit_test_shard.sh"
FILES = [f"test/{name}_test.dart" for name in "abcdefg"] + ["test/nested/h_test.dart", "test/helper.dart"]


class UnitTestShardTest(unittest.TestCase):
    def test_host_path_restores_original_path_for_all_members_and_runners(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            original = root / "original"
            nested = root / "nested"
            original.mkdir()
            nested.mkdir()
            for folder, marker in ((original, "original"), (nested, "nested")):
                fvm = folder / "fvm"
                fvm.write_text(f'#!/bin/sh\nprintf "{marker}\\n"\n')
                fvm.chmod(0o755)
            (root / "test").mkdir()
            (root / "test" / "a_test.dart").write_text("")
            (root / "test" / "b_test.dart").write_text("")
            env = dict(
                os.environ,
                PATH=f"{nested}:{original}:{os.environ['PATH']}",
                UNIT_TEST_HOST_PATH=f"{original}:{os.environ['PATH']}",
                TEST_TOTAL_SHARDS="1",
                TEST_SHARD_INDEX="0",
            )
            flutter_cmd = ["bash", str(SCRIPT), "flutter"]
            dart_cmd = ["bash", str(SCRIPT), "dart"]
            access = subprocess.run(flutter_cmd, cwd=root, env=dict(env, MELOS_PACKAGE_NAME="access"), text=True, capture_output=True, check=False)
            other_flutter = subprocess.run(flutter_cmd, cwd=root, env=dict(env, MELOS_PACKAGE_NAME="onion"), text=True, capture_output=True, check=False)
            pure_dart = subprocess.run(dart_cmd, cwd=root, env=dict(env, MELOS_PACKAGE_NAME="ark"), text=True, capture_output=True, check=False)
            sharded = subprocess.run(
                flutter_cmd,
                cwd=root,
                env=dict(env, MELOS_PACKAGE_NAME="ark", TEST_TOTAL_SHARDS="2", TEST_SHARD_INDEX="1"),
                text=True,
                capture_output=True,
                check=False,
            )
            ordinary = subprocess.run(
                flutter_cmd,
                cwd=root,
                env={k: v for k, v in dict(env, MELOS_PACKAGE_NAME="access").items() if k != "UNIT_TEST_HOST_PATH"},
                text=True,
                capture_output=True,
                check=False,
            )
        self.assertEqual(access.returncode, 0, access.stderr)
        self.assertEqual(other_flutter.returncode, 0, other_flutter.stderr)
        self.assertEqual(pure_dart.returncode, 0, pure_dart.stderr)
        self.assertEqual(sharded.returncode, 0, sharded.stderr)
        self.assertEqual(ordinary.returncode, 0, ordinary.stderr)
        self.assertEqual(access.stdout.strip(), "original")
        self.assertEqual(other_flutter.stdout.strip(), "original")
        self.assertEqual(pure_dart.stdout.strip(), "original")
        self.assertIn("original", sharded.stdout.splitlines())
        self.assertEqual(ordinary.stdout.strip(), "nested")

    def run_shard(self, total, index, files=FILES):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in files:
                (root / name).parent.mkdir(parents=True, exist_ok=True)
                (root / name).write_text("")
            # A fake fvm records the test files it is asked to run.
            bin_dir = root / "bin"
            bin_dir.mkdir()
            (bin_dir / "fvm").write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n')
            (bin_dir / "fvm").chmod(0o755)
            env = dict(os.environ, PATH=f"{bin_dir}:{os.environ['PATH']}", TEST_TOTAL_SHARDS=str(total), TEST_SHARD_INDEX=str(index), MELOS_PACKAGE_NAME="member")
            result = subprocess.run(["bash", str(SCRIPT), "flutter", "--reporter=compact"], cwd=root, env=env, text=True, capture_output=True, check=False)
        files_run = [line for line in result.stdout.splitlines() if line.endswith("_test.dart")]
        return result, files_run

    def test_shards_partition_every_test_file(self):
        seen = []
        for index in range(3):
            result, files_run = self.run_shard(3, index)
            self.assertEqual(result.returncode, 0, result.stderr)
            seen += files_run
        self.assertEqual(sorted(seen), sorted(f for f in FILES if f.endswith("_test.dart")))

    def test_unsharded_run_passes_no_file(self):
        result, files_run = self.run_shard(1, 0)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(files_run, [])
        self.assertIn("test", result.stdout.splitlines())

    def test_empty_shard_succeeds_without_running_tests(self):
        outputs = [self.run_shard(3, index, files=["test/only_test.dart"]) for index in range(3)]
        self.assertTrue(all(result.returncode == 0 for result, _ in outputs))
        self.assertEqual(sum(len(files_run) for _, files_run in outputs), 1)
        # Without files, `flutter test` would run the whole member: the empty shards must not call the runner at all.
        empty = [result for result, files_run in outputs if not files_run]
        self.assertTrue(all("test" not in result.stdout.splitlines() for result in empty))

    def test_rejects_an_index_outside_the_shards(self):
        result, _ = self.run_shard(3, 3)
        self.assertEqual(result.returncode, 2)

    def test_access_trace_preserves_inventory_output_and_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in FILES:
                (root / name).parent.mkdir(parents=True, exist_ok=True)
                (root / name).write_text("")
            bin_dir = root / "bin"
            bin_dir.mkdir()
            fvm = bin_dir / "fvm"
            fvm.write_text(
                '#!/bin/sh\nprintf "%s\\n" "$@" > "$ARGUMENTS"\n'
                'echo "test stdout"\necho "test stderr" >&2\nexit 23\n'
            )
            fvm.chmod(0o755)
            env = dict(
                os.environ,
                PATH=f"{bin_dir}:{os.environ['PATH']}",
                TEST_TOTAL_SHARDS="3",
                TEST_SHARD_INDEX="1",
                MELOS_PACKAGE_NAME="access",
                ARGUMENTS=str(root / "arguments"),
                SENSITIVE_FIXTURE="do-not-print-this-value",
            )
            command = ["bash", str(SCRIPT), "flutter", "--enable-vmservice", "--reporter=compact"]
            plain = subprocess.run(command, cwd=root, env=env, text=True, capture_output=True, check=False)
            plain_args = (root / "arguments").read_text()
            traced = subprocess.run(command, cwd=root, env=dict(env, TRACE_ACCESS_SHARD="1"), text=True, capture_output=True, check=False)
            traced_args = (root / "arguments").read_text()
        self.assertEqual(plain.returncode, 23)
        self.assertEqual(traced.returncode, plain.returncode)
        self.assertEqual(traced_args, plain_args)
        self.assertEqual(traced.stderr, plain.stderr)
        lines = traced.stdout.splitlines()
        markers = [line for line in lines if line.startswith("Access shard trace:")]
        self.assertEqual(len(markers), 2)
        self.assertEqual(markers[0], "Access shard trace: start")
        self.assertRegex(markers[1], r"^Access shard trace: end \(elapsed \d+s, exit 23\)$")
        self.assertEqual("\n".join(line for line in lines if line not in markers) + "\n", plain.stdout)
        self.assertNotIn(env["SENSITIVE_FIXTURE"], traced.stdout + traced.stderr)

    def test_verbose_access_trace_filters_raw_output(self):
        secret = "private-ci-fixture"
        output = "\n".join([
            "[ +464 ms] Running build hooks for linux_x64.",
            f"[  +27 ms] Skipping build for sqlite3 in /{secret}. Last build on today.",
            f"[ +502 ms] Rerunning build for onion in /{secret}. Input changed",
            f"[   +1 ms] Rerunning build for unknown_package in /{secret}. Input changed",
            "[ +137 ms] Running build hooks for linux_x64 done.",
            f"00:00 +0: loading /{secret}",
            f"[        ] Compiling file:///{secret} took 9468ms",
            f"::warning::{secret}",
        ])
        for status in (0, 23):
            with self.subTest(status=status):
                result = subprocess.run(
                    ["python3", str(SCRIPT.with_name("trace_access_hooks.py")), "python3",
                     "-c", f"import sys; print({output!r}, file=sys.stderr); sys.exit({status})"],
                    text=True, capture_output=True, check=False,
                )
                self.assertEqual(result.returncode, status)
                self.assertIn("Skipping build for sqlite3", result.stdout)
                self.assertIn("Rerunning build for onion (input changed)", result.stdout)
                self.assertIn("first test loading", result.stdout)
                self.assertIn("test compilation took 9468ms", result.stdout)
                self.assertNotIn("unknown_package", result.stdout)
                self.assertNotIn(secret, result.stdout + result.stderr)

    def test_real_access_shard_inventory_is_unchanged(self):
        access = SCRIPT.parents[1] / "features" / "access"
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fvm = root / "fvm"
            fvm.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$ARGUMENTS"\n')
            fvm.chmod(0o755)
            env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", TEST_TOTAL_SHARDS="3", TEST_SHARD_INDEX="1", MELOS_PACKAGE_NAME="access")
            command = ["bash", str(SCRIPT), "flutter", "--enable-vmservice", "--reporter=compact"]
            env["ARGUMENTS"] = str(root / "args")
            plain = subprocess.run(command, cwd=access, env=env, text=True, capture_output=True, check=False)
            plain_args = (root / "args").read_text().splitlines()
            traced = subprocess.run(
                command, cwd=access, env=dict(env, TRACE_ACCESS_SHARD="1", TRACE_ACCESS_HOOKS="1"),
                text=True, capture_output=True, check=False,
            )
            traced_args = (root / "args").read_text().splitlines()
        self.assertEqual(plain.returncode, 0)
        self.assertEqual(traced.returncode, 0)
        self.assertEqual(traced_args.count("-v"), 1)
        self.assertEqual([arg for arg in traced_args if arg != "-v"], plain_args)
        self.assertTrue(any(arg.endswith("_test.dart") for arg in plain_args))

    def test_real_access_unsharded_trace_runs_the_whole_suite(self):
        access = SCRIPT.parents[1] / "features" / "access"
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fvm = root / "fvm"
            fvm.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$ARGUMENTS"\n')
            fvm.chmod(0o755)
            env = dict(
                os.environ,
                PATH=f"{root}:{os.environ['PATH']}",
                TEST_TOTAL_SHARDS="1",
                TEST_SHARD_INDEX="0",
                MELOS_PACKAGE_NAME="access",
                ARGUMENTS=str(root / "args"),
            )
            command = ["bash", str(SCRIPT), "flutter", "--enable-vmservice", "--reporter=compact"]
            plain = subprocess.run(command, cwd=access, env=env, text=True, capture_output=True, check=False)
            plain_args = (root / "args").read_text().splitlines()
            traced = subprocess.run(
                command,
                cwd=access,
                env=dict(env, TRACE_ACCESS_SHARD="1", TRACE_ACCESS_HOOKS="1"),
                text=True,
                capture_output=True,
                check=False,
            )
            traced_args = (root / "args").read_text().splitlines()
        self.assertEqual(plain.returncode, 0)
        self.assertEqual(traced.returncode, 0)
        self.assertEqual(traced_args.count("-v"), 1)
        self.assertEqual([arg for arg in traced_args if arg != "-v"], plain_args)
        self.assertFalse(any(arg.endswith("_test.dart") for arg in plain_args))

    def test_root_packages_run_from_workspace_root_with_prefixed_paths(self):
        with tempfile.TemporaryDirectory() as directory:
            ws = Path(directory)
            pkg = ws / "packages" / "rust_bindings"
            other = ws / "packages" / "exchange"
            for root in (pkg, other):
                for name in ("a_test.dart", "b_test.dart", "c_test.dart"):
                    (root / "test" / name).parent.mkdir(parents=True, exist_ok=True)
                    (root / "test" / name).write_text("")
            bin_dir = ws / "bin"
            bin_dir.mkdir()
            fvm = bin_dir / "fvm"
            fvm.write_text('#!/bin/sh\npwd -P\nprintf "%s\\n" "$@"\n')
            fvm.chmod(0o755)
            base_env = dict(
                os.environ,
                PATH=f"{bin_dir}:{os.environ['PATH']}",
                UNIT_TEST_WORKSPACE_ROOT=str(ws),
                UNIT_TEST_ROOT_PACKAGES="ark,onion,rust_bindings",
                TEST_TOTAL_SHARDS="1",
                TEST_SHARD_INDEX="0",
            )
            unsharded = subprocess.run(
                ["bash", str(SCRIPT), "flutter", "--reporter=compact"],
                cwd=pkg,
                env=dict(base_env, MELOS_PACKAGE_NAME="rust_bindings"),
                text=True,
                capture_output=True,
                check=False,
            )
            sharded_lines = []
            for idx in range(2):
                res = subprocess.run(
                    ["bash", str(SCRIPT), "dart", "--reporter=compact"],
                    cwd=pkg,
                    env=dict(base_env, MELOS_PACKAGE_NAME="rust_bindings", TEST_TOTAL_SHARDS="2", TEST_SHARD_INDEX=str(idx)),
                    text=True,
                    capture_output=True,
                    check=False,
                )
                self.assertEqual(res.returncode, 0, res.stderr)
                lines = res.stdout.splitlines()
                self.assertEqual(lines[1], str(ws.resolve()))
                sharded_lines.extend(l for l in lines if l.endswith("_test.dart"))
            ordinary = subprocess.run(
                ["bash", str(SCRIPT), "flutter", "--reporter=compact"],
                cwd=other,
                env=dict(base_env, MELOS_PACKAGE_NAME="exchange"),
                text=True,
                capture_output=True,
                check=False,
            )
        self.assertEqual(unsharded.returncode, 0, unsharded.stderr)
        u_lines = unsharded.stdout.splitlines()
        self.assertEqual(u_lines[0], str(ws.resolve()))
        self.assertIn("packages/rust_bindings/test", u_lines)
        self.assertEqual(
            sorted(sharded_lines),
            [
                "packages/rust_bindings/test/a_test.dart",
                "packages/rust_bindings/test/b_test.dart",
                "packages/rust_bindings/test/c_test.dart",
            ],
        )
        self.assertEqual(ordinary.returncode, 0, ordinary.stderr)
        o_lines = ordinary.stdout.splitlines()
        self.assertEqual(o_lines[0], str(other.resolve()))
        self.assertIn("test", o_lines)

    def test_priority_file_moves_matching_tests_first_without_changing_partition(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            names = [f"test/t{i}_test.dart" for i in range(6)]
            for name in names:
                (root / name).parent.mkdir(parents=True, exist_ok=True)
                (root / name).write_text("")
            bin_dir = root / "bin"
            bin_dir.mkdir()
            (bin_dir / "fvm").write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n')
            (bin_dir / "fvm").chmod(0o755)
            priority = root / "priority.txt"
            priority.write_text(
                "\n".join([
                    "# comment",
                    "",
                    "other:test/t0_test.dart",
                    "member:test/missing_test.dart",
                    "member:test/t5_test.dart",
                    "member:test/t4_test.dart",
                    "member:test/t5_test.dart  # duplicate",
                    "member:test/t2_test.dart",
                ])
                + "\n"
            )
            base_env = dict(
                os.environ,
                PATH=f"{bin_dir}:{os.environ['PATH']}",
                TEST_TOTAL_SHARDS="2",
                MELOS_PACKAGE_NAME="member",
            )
            baseline_all = []
            prioritized_all = []
            for idx in range(2):
                base_res = subprocess.run(
                    ["bash", str(SCRIPT), "flutter"],
                    cwd=root,
                    env=dict(base_env, TEST_SHARD_INDEX=str(idx), UNIT_TEST_PRIORITY_FILE=str(root / "absent.txt")),
                    text=True,
                    capture_output=True,
                    check=False,
                )
                prio_res = subprocess.run(
                    ["bash", str(SCRIPT), "flutter"],
                    cwd=root,
                    env=dict(base_env, TEST_SHARD_INDEX=str(idx), UNIT_TEST_PRIORITY_FILE=str(priority)),
                    text=True,
                    capture_output=True,
                    check=False,
                )
                self.assertEqual(base_res.returncode, 0, base_res.stderr)
                self.assertEqual(prio_res.returncode, 0, prio_res.stderr)
                base_files = [l for l in base_res.stdout.splitlines() if l.endswith("_test.dart")]
                prio_files = [l for l in prio_res.stdout.splitlines() if l.endswith("_test.dart")]
                self.assertEqual(sorted(prio_files), sorted(base_files))
                self.assertEqual(len(prio_files), len(set(prio_files)))
                expected_head = [p for p in ("test/t5_test.dart", "test/t4_test.dart", "test/t2_test.dart") if p in base_files]
                self.assertEqual(prio_files[: len(expected_head)], expected_head)
                self.assertEqual(prio_files[len(expected_head) :], [f for f in base_files if f not in expected_head])
                baseline_all.extend(base_files)
                prioritized_all.extend(prio_files)
            self.assertEqual(sorted(baseline_all), sorted(names))
            self.assertEqual(sorted(prioritized_all), sorted(names))

    def test_checked_in_slow_unit_test_files_exist(self):
        repo = SCRIPT.parent.parent
        priority_file = SCRIPT.parent / "slow_unit_test_files.txt"
        self.assertTrue(priority_file.is_file())
        entries = []
        for raw in priority_file.read_text(encoding="utf-8").splitlines():
            line = raw.split("#", 1)[0].strip()
            if not line:
                continue
            pkg, rel = line.split(":", 1)
            entries.append((pkg, rel))
            if pkg == "bb_mobile":
                candidate = repo / rel
            elif (repo / "packages" / pkg / rel).exists():
                candidate = repo / "packages" / pkg / rel
            else:
                candidate = repo / "features" / pkg / rel
            self.assertTrue(candidate.is_file(), f"missing slow test entry {pkg}:{rel} ({candidate})")
        self.assertGreater(len(entries), 0)
        self.assertEqual(len(entries), len(set(entries)))


if __name__ == "__main__":
    unittest.main()
