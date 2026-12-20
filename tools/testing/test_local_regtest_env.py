from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


TOOLS_DIR = Path(__file__).resolve().parents[1]
ENV_SCRIPT = TOOLS_DIR / "isolated_integration_env.sh"
REGTEST_SCRIPT = TOOLS_DIR / "local_regtest_integration.sh"
PAYJOIN_SCRIPT = TOOLS_DIR / "local_payjoin_integration.sh"


class IsolatedRegtestEnvTest(unittest.TestCase):
    def _create_fake_toolchain(
        self,
        root: Path,
        *,
        fvm_exit_code: int = 0,
        system_path: str = "/usr/bin:/bin",
    ) -> tuple[Path, Path]:
        fake_bin = root / "fake_bin"
        fake_bin.mkdir(parents=True)
        capture_file = root / "captures.jsonl"

        self._write_exec(
            fake_bin / "docker",
            f"""#!{sys.executable}
import sys
args = sys.argv[1:]
if args and args[0] == "exec":
    if "getblockchaininfo" in args:
        print('{{"chain": "regtest"}}')
    elif "getnewaddress" in args:
        print("bcrt1qtestaddress000000000000000000000")
    elif "getblockhash" in args:
        print("00" * 32)
elif args and args[0] == "inspect":
    if "--format" in args:
        fmt = args[args.index("--format") + 1]
        if "State.Pid" in fmt:
            print("42424")
        elif "State.Running" in fmt:
            print("true|running|0|false")
        else:
            print("status=running running=true exit=0 oom=false error=")
sys.exit(0)
""",
        )
        self._write_exec(
            fake_bin / "podman",
            """#!/bin/sh
case "${1:-}" in
  exec)
    shift
    for a in "$@"; do
      case "$a" in
        getblockchaininfo) printf '{"chain":"regtest"}\\n'; exit 0 ;;
        getnewaddress) printf 'bcrt1qtestaddress000000000000000000000\\n'; exit 0 ;;
        getblockhash) printf '0000000000000000000000000000000000000000000000000000000000000000\\n'; exit 0 ;;
      esac
    done
    ;;
  inspect)
    prev=""
    for a in "$@"; do
      if [ "$prev" = "--format" ]; then
        case "$a" in
          *State.Pid*) printf '42424\\n' ;;
          *State.Running*) printf 'true|running|0|false\\n' ;;
          *) printf 'status=running running=true exit=0 oom=false error=\\n' ;;
        esac
      fi
      prev="$a"
    done
    ;;
  unshare)
    shift
    exec "$@"
    ;;
esac
exit 0
""",
        )
        self._write_exec(
            fake_bin / "sudo",
            f"""#!/bin/sh
if [ "${{1:-}}" = "-E" ]; then
  echo "sudo -E must never be used" >&2
  exit 99
fi
if [ "${{1:-}}" = "rm" ]; then
  shift
  exec /bin/rm "$@"
fi
exec /usr/bin/env -i PATH="{fake_bin}:{system_path}" "$@"
""",
        )
        self._write_exec(
            fake_bin / "nsenter",
            """#!/bin/sh
while [ "$#" -gt 0 ]; do
  case "$1" in
    -t) shift 2 ;;
    -n) shift ;;
    --) shift; break ;;
    *) shift ;;
  esac
done
if [ "${1:-}" = "setpriv" ]; then
  shift
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --reuid|--regid) shift 2 ;;
      --init-groups) shift ;;
      *) break ;;
    esac
  done
fi
# Readiness probes invoke `python3 - <cert>` or `probe_electrs_block.py`; skip networking in tests.
if [ "${1:-}" = "python3" ] && [ "${2:-}" = "-" ]; then
  cat >/dev/null
  exit 0
fi
if [ "${1:-}" = "python3" ] && [ "${2##*/}" = "probe_electrs_block.py" ]; then
  printf '{"ok":true,"category":"ok","detail":""}\\n'
  exit 0
fi
exec "$@"
""",
        )
        self._write_exec(
            fake_bin / "timeout",
            """#!/bin/sh
shift
exec "$@"
""",
        )
        self._write_exec(
            fake_bin / "xvfb-run",
            """#!/bin/sh
while [ "$#" -gt 0 ]; do
  case "$1" in
    -a) shift ;;
    *) break ;;
  esac
done
exec "$@"
""",
        )
        self._write_exec(
            fake_bin / "dbus-run-session",
            """#!/bin/sh
if [ "${1:-}" = "--" ]; then
  shift
fi
exec "$@"
""",
        )
        self._write_exec(
            fake_bin / "gnome-keyring-daemon",
            """#!/bin/sh
cat >/dev/null
exit 0
""",
        )
        self._write_exec(
            fake_bin / "mountpoint",
            """#!/bin/sh
exit 1
""",
        )
        self._write_exec(
            fake_bin / "cargo",
            """#!/bin/sh
exit 0
""",
        )
        self._write_exec(
            fake_bin / "fvm",
            f"""#!{sys.executable}
import json, os, stat, sys
from pathlib import Path

xdg_config = Path(os.environ["XDG_CONFIG_HOME"])
user_dirs = (xdg_config / "user-dirs.dirs").read_text(encoding="utf-8")
runtime_mode = stat.S_IMODE(Path(os.environ["XDG_RUNTIME_DIR"]).stat().st_mode)
entry = {{
    "argv": sys.argv[1:],
    "env": dict(os.environ),
    "user_dirs": user_dirs,
    "runtime_mode": runtime_mode,
}}
with open({str(capture_file)!r}, "a", encoding="utf-8") as fh:
    fh.write(json.dumps(entry) + "\\n")
sys.exit({fvm_exit_code})
""",
        )
        return fake_bin, capture_file

    @staticmethod
    def _write_exec(path: Path, content: str) -> None:
        path.write_text(content, encoding="utf-8")
        path.chmod(0o755)

    def _read_captures(self, capture_file: Path) -> list[dict]:
        return [
            json.loads(line)
            for line in capture_file.read_text(encoding="utf-8").splitlines()
            if line.strip()
        ]

    def test_regtest_preserves_host_env_across_sudo_and_isolates_xdg(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fake_bin, capture_file = self._create_fake_toolchain(root)
            caller_home = root / "caller_home"
            cargo_bin = caller_home / ".cargo" / "bin"
            cargo_bin.mkdir(parents=True)
            caller_path = f"{fake_bin}:/usr/bin:/bin"
            env = {
                "PATH": caller_path,
                "HOME": str(caller_home),
                "FVM_CACHE_PATH": str(caller_home / "fvm"),
                "PUB_CACHE": str(caller_home / ".pub-cache"),
                "PROTOC": "/opt/protoc/bin/protoc",
                "RUSTUP_TOOLCHAIN": "1.100.0",
                "RUSTUP_AUTO_INSTALL": "0",
                "ANDROID_NDK": "/opt/android/ndk/27",
                "ANDROID_NDK_LATEST_HOME": "/opt/android/ndk/28",
                "CARGO_TARGET_DIR": "/tmp/shared-target",
                "CCACHE_DIR": "/tmp/ccache",
                "NIX_CFLAGS_COMPILE": "-O2",
                "NO_PROXY": "localhost,127.0.0.1",
                "no_proxy": "localhost,127.0.0.1",
                "GNOME_KEYRING_CONTROL": "/run/user/1000/keyring",
                "GNOME_KEYRING_PID": "99999",
            }
            # Leave TMPDIR, CARGO_HOME, and RUSTUP_HOME unset to confirm none are fabricated.
            result = subprocess.run(
                ["bash", str(REGTEST_SCRIPT)],
                cwd=TOOLS_DIR.parent,
                env=env,
                text=True,
                capture_output=True,
                check=False,
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            captures = self._read_captures(capture_file)

        self.assertEqual(len(captures), 2)
        self.assertIn("integration_test/coins_test.dart", captures[0]["argv"])
        self.assertIn("integration_test/exchange_rate_test.dart", captures[1]["argv"])

        for cap in captures:
            cenv = cap["env"]
            self.assertEqual(cenv["HOME"], str(caller_home))
            self.assertEqual(cenv["PATH"], caller_path)
            self.assertEqual(cenv["FVM_CACHE_PATH"], str(caller_home / "fvm"))
            self.assertEqual(cenv["PUB_CACHE"], str(caller_home / ".pub-cache"))
            self.assertEqual(cenv["PROTOC"], "/opt/protoc/bin/protoc")
            self.assertEqual(cenv["RUSTUP_TOOLCHAIN"], "1.100.0")
            self.assertEqual(cenv["RUSTUP_AUTO_INSTALL"], "0")
            self.assertEqual(cenv["ANDROID_NDK"], "/opt/android/ndk/27")
            self.assertEqual(cenv["ANDROID_NDK_LATEST_HOME"], "/opt/android/ndk/28")
            self.assertEqual(cenv["CARGO_TARGET_DIR"], "/tmp/shared-target")
            self.assertEqual(cenv["CCACHE_DIR"], "/tmp/ccache")
            self.assertEqual(cenv["NIX_CFLAGS_COMPILE"], "-O2")
            self.assertEqual(cenv["NO_PROXY"], "localhost,127.0.0.1")
            self.assertEqual(cenv["no_proxy"], "localhost,127.0.0.1")
            self.assertNotIn("TMPDIR", cenv)
            self.assertNotIn("CARGO_HOME", cenv)
            self.assertNotIn("RUSTUP_HOME", cenv)
            self.assertNotIn("GNOME_KEYRING_CONTROL", cenv)
            self.assertNotIn("GNOME_KEYRING_PID", cenv)
            self.assertEqual(cap["runtime_mode"], 0o700)
            self.assertIn(f'XDG_DOCUMENTS_DIR="{cenv["XDG_DOCUMENTS_DIR"]}"', cap["user_dirs"])
            for xdg_key in ("XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_DOCUMENTS_DIR", "XDG_RUNTIME_DIR"):
                self.assertFalse(Path(cenv[xdg_key]).is_relative_to(caller_home))

        self.assertNotEqual(captures[0]["env"]["XDG_DATA_HOME"], captures[1]["env"]["XDG_DATA_HOME"])
        self.assertNotEqual(captures[0]["env"]["XDG_RUNTIME_DIR"], captures[1]["env"]["XDG_RUNTIME_DIR"])

    def test_regtest_podman_forwards_tmpdir_and_strips_host_keyring(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fake_bin, capture_file = self._create_fake_toolchain(root)
            caller_home = root / "caller_home"
            caller_home.mkdir()
            caller_tmp = root / "caller_tmp"
            caller_tmp.mkdir()
            caller_path = f"{fake_bin}:/usr/bin:/bin"
            env = {
                "CONTAINER_ENGINE": "podman",
                "PATH": caller_path,
                "HOME": str(caller_home),
                "TMPDIR": str(caller_tmp),
                "RUSTUP_TOOLCHAIN": "1.100.0",
                "RUSTUP_AUTO_INSTALL": "0",
                "GNOME_KEYRING_CONTROL": "/run/user/1000/host-keyring",
                "GNOME_KEYRING_PID": "7777",
                "XDG_DATA_HOME": str(caller_home / ".local/share"),
            }
            result = subprocess.run(
                ["bash", str(REGTEST_SCRIPT)],
                cwd=TOOLS_DIR.parent,
                env=env,
                text=True,
                capture_output=True,
                check=False,
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            captures = self._read_captures(capture_file)

        self.assertEqual(len(captures), 2)
        for cap in captures:
            cenv = cap["env"]
            self.assertEqual(cenv["HOME"], str(caller_home))
            self.assertEqual(cenv["PATH"], caller_path)
            self.assertEqual(cenv["TMPDIR"], str(caller_tmp))
            self.assertNotIn("GNOME_KEYRING_CONTROL", cenv)
            self.assertNotIn("GNOME_KEYRING_PID", cenv)
            self.assertNotIn("FVM_CACHE_PATH", cenv)
            self.assertNotIn("PUB_CACHE", cenv)
            self.assertNotIn("CARGO_HOME", cenv)
            self.assertNotIn("RUSTUP_HOME", cenv)
            self.assertNotEqual(cenv["XDG_DATA_HOME"], str(caller_home / ".local/share"))

    def test_payjoin_preserves_hook_env_and_isolates_xdg(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fake_bin, capture_file = self._create_fake_toolchain(root)
            caller_home = root / "caller_home"
            caller_home.mkdir()
            caller_tmp = root / "caller_tmp"
            caller_tmp.mkdir()
            peer = root / "payjoin-cli"
            mailrooms = root / "bull-regtest-mailrooms"
            self._write_exec(peer, "#!/bin/sh\nexit 0\n")
            self._write_exec(mailrooms, "#!/bin/sh\nexit 0\n")
            caller_path = f"{fake_bin}:/usr/bin:/bin"
            env = {
                "PATH": caller_path,
                "HOME": str(caller_home),
                "TMPDIR": str(caller_tmp),
                "PROTOC": "/opt/protoc/bin/protoc",
                "RUSTUP_TOOLCHAIN": "1.100.0",
                "RUSTUP_AUTO_INSTALL": "0",
                "BULL_PAYJOIN_TEST_PEER": str(peer),
                "BULL_PAYJOIN_MAILROOMS": str(mailrooms),
                "GNOME_KEYRING_CONTROL": "/run/user/1000/host-keyring",
            }
            result = subprocess.run(
                ["bash", str(PAYJOIN_SCRIPT)],
                cwd=TOOLS_DIR.parent,
                env=env,
                text=True,
                capture_output=True,
                check=False,
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            captures = self._read_captures(capture_file)

        self.assertEqual(len(captures), 1)
        cap = captures[0]
        cenv = cap["env"]
        self.assertIn("integration_test/payjoin_test.dart", cap["argv"])
        self.assertEqual(cenv["HOME"], str(caller_home))
        self.assertEqual(cenv["PATH"], caller_path)
        self.assertEqual(cenv["TMPDIR"], str(caller_tmp))
        self.assertEqual(cenv["PROTOC"], "/opt/protoc/bin/protoc")
        self.assertEqual(cenv["RUSTUP_TOOLCHAIN"], "1.100.0")
        self.assertEqual(cenv["RUSTUP_AUTO_INSTALL"], "0")
        self.assertEqual(cenv["BULL_PAYJOIN_TEST_PEER"], str(peer))
        self.assertTrue(cenv["BULL_PAYJOIN_TEST_CERT"].endswith("/mailrooms/cert.der"))
        self.assertNotIn("GNOME_KEYRING_CONTROL", cenv)
        self.assertNotIn("GNOME_KEYRING_PID", cenv)
        self.assertNotIn("CARGO_HOME", cenv)
        self.assertNotIn("RUSTUP_HOME", cenv)
        self.assertEqual(cap["runtime_mode"], 0o700)
        self.assertFalse(Path(cenv["XDG_DATA_HOME"]).is_relative_to(caller_home))

    def test_cleanup_preserves_nonzero_test_exit_code(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fake_bin, _ = self._create_fake_toolchain(root, fvm_exit_code=42)
            state_parent = root / "states"
            state_parent.mkdir()
            caller_home = root / "caller_home"
            caller_home.mkdir()
            env = {
                "PATH": f"{fake_bin}:/usr/bin:/bin",
                "HOME": str(caller_home),
                "TMPDIR": str(state_parent),
            }
            result = subprocess.run(
                ["bash", str(REGTEST_SCRIPT)],
                cwd=TOOLS_DIR.parent,
                env=env,
                text=True,
                capture_output=True,
                check=False,
            )

            self.assertEqual(result.returncode, 42)
            self.assertEqual(list(state_parent.iterdir()), [])

    def test_cargo_bin_added_once_only_when_cargo_not_on_path(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            hermetic_bin = root / "hermetic_bin"
            hermetic_bin.mkdir()
            for tool in (
                "awk",
                "basename",
                "bash",
                "cat",
                "chmod",
                "cut",
                "date",
                "dirname",
                "env",
                "grep",
                "id",
                "mkdir",
                "mktemp",
                "python3",
                "rm",
                "sleep",
                "sort",
            ):
                resolved = shutil.which(tool)
                self.assertIsNotNone(resolved, f"Missing required system utility: {tool}")
                (hermetic_bin / tool).symlink_to(resolved)

            fake_bin, capture_file = self._create_fake_toolchain(root, system_path=str(hermetic_bin))
            (fake_bin / "cargo").unlink()
            caller_home = root / "caller_home"
            cargo_bin = caller_home / ".cargo" / "bin"
            cargo_bin.mkdir(parents=True)
            self._write_exec(cargo_bin / "cargo", "#!/bin/sh\nexit 0\n")
            caller_path = f"{fake_bin}:{hermetic_bin}"
            env = {
                "PATH": caller_path,
                "HOME": str(caller_home),
            }
            result = subprocess.run(
                ["bash", str(REGTEST_SCRIPT)],
                cwd=TOOLS_DIR.parent,
                env=env,
                text=True,
                capture_output=True,
                check=False,
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            captures = self._read_captures(capture_file)

        self.assertEqual(len(captures), 2)
        expected_path = f"{cargo_bin}:{caller_path}"
        self.assertEqual(captures[0]["env"]["PATH"], expected_path)
        self.assertEqual(captures[1]["env"]["PATH"], expected_path)
        self.assertNotIn("CARGO_HOME", captures[0]["env"])

    def test_unmount_state_documents_retries_stale_mountinfo_entry(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fake_bin = root / "fake_bin"
            fake_bin.mkdir()
            state_dir = root / "state"
            stale_doc = state_dir / "app" / "runtime" / "doc"
            (state_dir / "app" / "runtime").mkdir(parents=True)
            # Intentionally do NOT create `stale_doc` directory so we verify mountinfo works without stat().
            mountinfo = root / "mountinfo"
            mountinfo.write_text(
                f"101 22 0:99 / {stale_doc} rw - fuse.portal rw\n",
                encoding="utf-8",
            )
            count_file = root / "attempts"
            self._write_exec(
                fake_bin / "fusermount",
                f"""#!{sys.executable}
import sys
from pathlib import Path
count_file = Path({str(count_file)!r})
count = int(count_file.read_text()) + 1 if count_file.exists() else 1
count_file.write_text(str(count))
if count >= 2:
    Path({str(mountinfo)!r}).write_text("", encoding="utf-8")
sys.exit(0)
""",
            )
            result = subprocess.run(
                [
                    "bash",
                    "-c",
                    f'source "{ENV_SCRIPT}" && unmount_state_documents "{state_dir}"',
                ],
                env={
                    "PATH": f"{fake_bin}:{os.environ['PATH']}",
                    "ISOLATED_MOUNTINFO_FILE": str(mountinfo),
                },
                text=True,
                capture_output=True,
                check=False,
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(count_file.read_text(encoding="utf-8"), "2")

    def test_unmount_state_documents_preserves_state_when_mount_persists(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fake_bin, _ = self._create_fake_toolchain(root)
            state_parent = root / "states"
            state_parent.mkdir()
            mountinfo = root / "mountinfo"
            self._write_exec(
                fake_bin / "fusermount",
                "#!/bin/sh\nexit 1\n",
            )
            # Wrap fvm to register a persistent document portal mount for coins_test.
            orig_fvm = (fake_bin / "fvm").read_text(encoding="utf-8")
            self._write_exec(
                fake_bin / "fvm",
                f"""#!{sys.executable}
import os
from pathlib import Path
doc = Path(os.environ["XDG_RUNTIME_DIR"]) / "doc"
Path({str(mountinfo)!r}).write_text(f"101 22 0:99 / {{doc}} rw - fuse.portal rw\\n", encoding="utf-8")
exec({orig_fvm!r})
""",
            )
            caller_home = root / "caller_home"
            caller_home.mkdir()
            result = subprocess.run(
                ["bash", str(REGTEST_SCRIPT)],
                cwd=TOOLS_DIR.parent,
                env={
                    "PATH": f"{fake_bin}:/usr/bin:/bin",
                    "HOME": str(caller_home),
                    "TMPDIR": str(state_parent),
                    "ISOLATED_MOUNTINFO_FILE": str(mountinfo),
                },
                text=True,
                capture_output=True,
                check=False,
            )

            self.assertNotEqual(result.returncode, 0)
            self.assertIn("still mounted after five unmount attempts", result.stderr)
            self.assertEqual(len(list(state_parent.iterdir())), 1)

    def test_subshell_trap_unmounts_doc_on_inner_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fake_bin = root / "fake_bin"
            fake_bin.mkdir()
            test_home = root / "isolated_home"
            doc_dir = test_home / "runtime" / "doc"
            mountinfo = root / "mountinfo"
            mountinfo.write_text("", encoding="utf-8")
            unmounted_flag = root / "unmounted"
            self._write_exec(fake_bin / "xvfb-run", "#!/bin/sh\nshift\nexec \"$@\"\n")
            self._write_exec(fake_bin / "dbus-run-session", "#!/bin/sh\nshift\nexec \"$@\"\n")
            self._write_exec(fake_bin / "gnome-keyring-daemon", "#!/bin/sh\ncat >/dev/null\nexit 0\n")
            self._write_exec(
                fake_bin / "fusermount",
                f"""#!{sys.executable}
import sys
from pathlib import Path
Path({str(unmounted_flag)!r}).write_text(sys.argv[2], encoding="utf-8")
Path({str(mountinfo)!r}).write_text("", encoding="utf-8")
sys.exit(0)
""",
            )
            self._write_exec(
                fake_bin / "failing-runner",
                f"""#!{sys.executable}
import sys
from pathlib import Path
Path({str(mountinfo)!r}).write_text("101 22 0:99 / {doc_dir} rw - fuse.portal rw\\n", encoding="utf-8")
sys.exit(17)
""",
            )
            result = subprocess.run(
                [
                    "bash",
                    "-c",
                    f'source "{ENV_SCRIPT}" && net_exec() {{ "$@"; }} && run_isolated_flutter_test "{test_home}" -- failing-runner',
                ],
                env={
                    "PATH": f"{fake_bin}:{os.environ['PATH']}",
                    "HOME": str(root / "caller_home"),
                    "ISOLATED_MOUNTINFO_FILE": str(mountinfo),
                },
                text=True,
                capture_output=True,
                check=False,
            )

            self.assertEqual(result.returncode, 17, result.stderr)
            self.assertTrue(unmounted_flag.exists())
            self.assertEqual(unmounted_flag.read_text(encoding="utf-8"), str(doc_dir))

    def test_probe_electrs_block_classifies_outcomes(self):
        import hashlib
        import socketserver
        import threading

        sys.path.insert(0, str(TOOLS_DIR))
        try:
            import probe_electrs_block as probe
        finally:
            sys.path.pop(0)

        header = b"\x01" * 80
        expected_hash = hashlib.sha256(hashlib.sha256(header).digest()).digest()[::-1].hex()

        def serve_once(payload: bytes):
            class Handler(socketserver.StreamRequestHandler):
                def handle(self):
                    self.rfile.readline()
                    if payload:
                        self.wfile.write(payload)
                        self.wfile.flush()

            server = socketserver.TCPServer(("127.0.0.1", 0), Handler)
            thread = threading.Thread(target=server.handle_request, daemon=True)
            thread.start()
            return server, thread

        cases = [
            (f'{{"id":1,"result":"{header.hex()}"}}\n'.encode(), expected_hash, True, "ok"),
            (b'{"id":1,"error":{"code":-1,"message":"boom"}}\n', expected_hash, False, "rpc_error"),
            (b'{"id":1,"result":"abcd"}\n', expected_hash, False, "bad_header_len"),
            (f'{{"id":1,"result":"{header.hex()}"}}\n'.encode(), "ff" * 32, False, "hash_mismatch"),
            (b"not-json\n", expected_hash, False, "invalid_json"),
            (b"", expected_hash, False, "eof"),
        ]
        for payload, target_hash, expect_ok, expect_category in cases:
            with self.subTest(category=expect_category):
                server, thread = serve_once(payload)
                try:
                    out = probe.probe_block_header(
                        target_hash,
                        height=110,
                        host="127.0.0.1",
                        port=server.server_address[1],
                        timeout=1.0,
                    )
                finally:
                    thread.join(timeout=2)
                    server.server_close()
                self.assertEqual(out["ok"], expect_ok)
                self.assertEqual(out["category"], expect_category)

        # Connection refused
        import socket as _socket

        with _socket.socket(_socket.AF_INET, _socket.SOCK_STREAM) as probe_sock:
            probe_sock.bind(("127.0.0.1", 0))
            closed_port = probe_sock.getsockname()[1]
        refused = probe.probe_block_header(expected_hash, host="127.0.0.1", port=closed_port, timeout=0.5)
        self.assertFalse(refused["ok"])
        self.assertEqual(refused["category"], "connection_refused")

        # Secret redaction
        redacted = probe.redact_secrets("electrs --cookie ci:supersecret -rpcpassword=pw123 cookie='abc'")
        self.assertNotIn("supersecret", redacted)
        self.assertNotIn("pw123", redacted)
        self.assertNotIn("abc", redacted)

    def test_wait_for_electrs_block_delayed_success_timeout_and_fast_fail(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fake_bin = root / "fake_bin"
            fake_bin.mkdir()
            state = root / "state"
            (state / "node" / "regtest").mkdir(parents=True)
            (state / "node" / "regtest" / "debug.log").write_text(
                "bitcoind started -rpcpassword=secretpw\n", encoding="utf-8"
            )
            mode_file = root / "mode"
            attempts_file = root / "attempts"
            self._write_exec(
                fake_bin / "docker",
                f"""#!{sys.executable}
import sys
from pathlib import Path
args = sys.argv[1:]
mode = Path({str(mode_file)!r}).read_text(encoding="utf-8").strip()
if args and args[0] == "inspect":
    if mode == "inspect_fail":
        print("daemon error", file=sys.stderr)
        sys.exit(1)
    target = args[-1]
    if target.endswith("-electrs"):
        if mode == "oom":
            print("false|exited|137|true")
            sys.exit(0)
        if mode == "stopped":
            print("false|exited|1|false")
            sys.exit(0)
    print("true|running|0|false")
    sys.exit(0)
if args and args[0] == "logs":
    if mode == "inspect_fail":
        sys.exit(1)
    print("starting electrs --cookie ci:verysecretcookie")
    sys.exit(0)
if args and args[0] == "exec":
    print("container bitcoind debug line -rpcpassword=execsecret")
    sys.exit(0)
sys.exit(0)
""",
            )
            net_exec_stub = (
                f'net_exec() {{ '
                f'n=$(cat "{attempts_file}" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "{attempts_file}"; '
                f'm=$(cat "{mode_file}"); '
                f'if [ "$m" = "delayed" ] && [ "$n" -ge 3 ]; then printf \'{{"ok":true,"category":"ok","detail":""}}\\n\'; return 0; fi; '
                f'printf \'{{"ok":false,"category":"connection_refused","detail":"refused"}}\\n\'; return 1; '
                f'}}'
            )

            # Delayed success after 2 transient refusals
            mode_file.write_text("delayed", encoding="utf-8")
            res = subprocess.run(
                [
                    "bash",
                    "-c",
                    f'set -euo pipefail; source "{ENV_SCRIPT}"; {net_exec_stub}; '
                    f'wait_for_electrs_block docker btc electrs {"00"*32} 110 5 0.02',
                ],
                env={"PATH": f"{fake_bin}:{os.environ['PATH']}"},
                text=True,
                capture_output=True,
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(attempts_file.read_text(encoding="utf-8").strip(), "3")

            # Timeout prints last_category and last_detail
            attempts_file.unlink()
            mode_file.write_text("timeout", encoding="utf-8")
            res = subprocess.run(
                [
                    "bash",
                    "-c",
                    f'set -euo pipefail; source "{ENV_SCRIPT}"; {net_exec_stub}; '
                    f'wait_for_electrs_block docker btc electrs {"00"*32} 110 0 0.02',
                ],
                env={"PATH": f"{fake_bin}:{os.environ['PATH']}"},
                text=True,
                capture_output=True,
            )
            self.assertNotEqual(res.returncode, 0)
            self.assertIn("last_category=connection_refused", res.stderr)

            # Fast-fail on OOMKilled without running any probe
            for fail_mode, expected_text in (
                ("oom", "oom=true"),
                ("stopped", "exit=1"),
            ):
                if attempts_file.exists():
                    attempts_file.unlink()
                mode_file.write_text(fail_mode, encoding="utf-8")
                res = subprocess.run(
                    [
                        "bash",
                        "-c",
                        f'set -euo pipefail; source "{ENV_SCRIPT}"; {net_exec_stub}; '
                        f'wait_for_electrs_block docker bull-bitcoin bull-electrs {"00"*32} 110 30 0.05',
                    ],
                    env={"PATH": f"{fake_bin}:{os.environ['PATH']}"},
                    text=True,
                    capture_output=True,
                )
                self.assertNotEqual(res.returncode, 0)
                self.assertIn(expected_text, res.stderr)
                self.assertFalse(attempts_file.exists(), "must fast-fail before probing")

            # Diagnostics redact secrets, dump debug.log, and never fail when inspect/logs fail
            mode_file.write_text("timeout", encoding="utf-8")
            diag = subprocess.run(
                [
                    "bash",
                    "-c",
                    f'set -euo pipefail; source "{ENV_SCRIPT}"; '
                    f'dump_isolated_container_diagnostics docker "{state}" bull-electrs bull-bitcoin',
                ],
                env={"PATH": f"{fake_bin}:{os.environ['PATH']}"},
                text=True,
                capture_output=True,
            )
            self.assertEqual(diag.returncode, 0, diag.stderr)
            self.assertIn("--cookie <redacted>", diag.stderr)
            self.assertNotIn("verysecretcookie", diag.stderr)
            self.assertIn("bitcoind debug.log", diag.stderr)
            self.assertIn("-rpcpassword=<redacted>", diag.stderr)
            self.assertNotIn("secretpw", diag.stderr)

            mode_file.write_text("inspect_fail", encoding="utf-8")
            diag_fail = subprocess.run(
                [
                    "bash",
                    "-c",
                    f'set -euo pipefail; source "{ENV_SCRIPT}"; '
                    f'dump_isolated_container_diagnostics docker "{state}" bull-electrs',
                ],
                env={"PATH": f"{fake_bin}:{os.environ['PATH']}"},
                text=True,
                capture_output=True,
            )
            self.assertEqual(diag_fail.returncode, 0, diag_fail.stderr)
            self.assertIn("inspect failed", diag_fail.stderr)
            self.assertIn("logs unavailable", diag_fail.stderr)

            # Non-integer timeout_secs fails fast with exit code 2
            bad_timeout = subprocess.run(
                [
                    "bash",
                    "-c",
                    f'set -euo pipefail; source "{ENV_SCRIPT}"; {net_exec_stub}; '
                    f'wait_for_electrs_block docker btc electrs {"00"*32} 110 1.5 0.02',
                ],
                env={"PATH": f"{fake_bin}:{os.environ['PATH']}"},
                text=True,
                capture_output=True,
            )
            self.assertEqual(bad_timeout.returncode, 2)
            self.assertIn("non-negative integer", bad_timeout.stderr)

            # Unreadable host debug.log falls back to container exec and redacts secrets
            debug_log = state / "node" / "regtest" / "debug.log"
            mode_file.write_text("timeout", encoding="utf-8")
            debug_log.chmod(0o000)
            try:
                diag_exec = subprocess.run(
                    [
                        "bash",
                        "-c",
                        f'set -euo pipefail; source "{ENV_SCRIPT}"; '
                        f'dump_isolated_container_diagnostics docker "{state}" bull-electrs bull-bitcoin',
                    ],
                    env={"PATH": f"{fake_bin}:{os.environ['PATH']}"},
                    text=True,
                    capture_output=True,
                )
            finally:
                debug_log.chmod(0o644)
            self.assertEqual(diag_exec.returncode, 0, diag_exec.stderr)
            self.assertIn("bitcoind debug.log via exec", diag_exec.stderr)
            self.assertIn("-rpcpassword=<redacted>", diag_exec.stderr)
            self.assertNotIn("execsecret", diag_exec.stderr)


if __name__ == "__main__":
    unittest.main()
