from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


TOOLS_DIR = Path(__file__).resolve().parents[1]
REGTEST_SCRIPT = TOOLS_DIR / "local_regtest_integration.sh"
PAYJOIN_SCRIPT = TOOLS_DIR / "local_payjoin_integration.sh"


class IsolatedRegtestEnvTest(unittest.TestCase):
    def _create_fake_toolchain(self, root: Path, *, fvm_exit_code: int = 0) -> tuple[Path, Path]:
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
        print("42424")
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
    for a in "$@"; do
      if [ "$a" = "--format" ]; then
        printf '42424\\n'
      fi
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
exec /usr/bin/env -i PATH="{fake_bin}:/usr/bin:/bin" "$@"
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
# Readiness probes invoke `python3 - <expected_or_cert>` with heredocs; skip networking in tests.
if [ "${1:-}" = "python3" ] && [ "${2:-}" = "-" ]; then
  cat >/dev/null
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
                "RUSTUP_HOME": str(caller_home / ".rustup"),
                "CARGO_HOME": str(caller_home / ".cargo"),
                "PROTOC": "/opt/protoc/bin/protoc",
                "RUSTUP_TOOLCHAIN": "1.100.0",
                "NO_PROXY": "localhost,127.0.0.1",
                "no_proxy": "localhost,127.0.0.1",
                "GNOME_KEYRING_CONTROL": "/run/user/1000/keyring",
                "GNOME_KEYRING_PID": "99999",
            }
            # Leave TMPDIR intentionally unset to confirm it is not fabricated.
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
            self.assertEqual(cenv["PROTOC"], "/opt/protoc/bin/protoc")
            self.assertEqual(cenv["RUSTUP_TOOLCHAIN"], "1.100.0")
            self.assertEqual(cenv["RUSTUP_AUTO_INSTALL"], "0")
            self.assertEqual(cenv["NO_PROXY"], "localhost,127.0.0.1")
            self.assertEqual(cenv["no_proxy"], "localhost,127.0.0.1")
            self.assertNotIn("TMPDIR", cenv)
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
            fake_bin, capture_file = self._create_fake_toolchain(root)
            (fake_bin / "cargo").unlink()
            caller_home = root / "caller_home"
            cargo_bin = caller_home / ".cargo" / "bin"
            cargo_bin.mkdir(parents=True)
            self._write_exec(cargo_bin / "cargo", "#!/bin/sh\nexit 0\n")
            caller_path = f"{fake_bin}:/usr/bin:/bin"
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


if __name__ == "__main__":
    unittest.main()
