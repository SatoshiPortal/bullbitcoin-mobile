#!/usr/bin/env bash
# Exercise tools/recoverbull_integration.sh cleanup with a fake D-Bus session,
# portal mount, FVM and FUSE tools: no real Flutter or FUSE is required.
#
# The script must keep a passing Flutter test green when xdg-document-portal's
# auto_unmount races our own unmount, keep a failing test's exit status, and
# never rm -rf the runtime directory while the portal mount is still active.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
script=${1:-"$root/tools/recoverbull_integration.sh"}
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
real_rm=$(command -v rm)

bin=$fixture/bin
mkdir -p "$bin"
export FAKE_MOUNT="$fixture/mounted" # holds the currently mounted target, empty when none
export FAKE_CALL_LOG="$fixture/calls.log"
export FAKE_RM_LOG="$fixture/rm.log"
export FAKE_REAL_RM="$real_rm"
: > "$FAKE_MOUNT"
: > "$FAKE_CALL_LOG"
: > "$FAKE_RM_LOG"

# A session-scoped xdg-document-portal: it mounts $XDG_RUNTIME_DIR/doc for the
# session and its auto_unmount competes with whoever unmounts after the tests.
cat > "$bin/dbus-run-session" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
if [[ ${FAKE_PORTAL_MOUNT:-0} == 1 ]]; then
  mkdir -p "$XDG_RUNTIME_DIR/doc"
  printf 'portal sentinel\n' > "$XDG_RUNTIME_DIR/doc/sentinel"
  printf '%s' "$XDG_RUNTIME_DIR/doc" > "$FAKE_MOUNT"
fi
args=("$@")
while ((${#args[@]} > 0)) && [[ ${args[0]} != bash ]]; do
  args=("${args[@]:1}")
done
exec "${args[@]}"
SH

cat > "$bin/mountpoint" <<'SH'
#!/usr/bin/env bash
set -uo pipefail
[[ ${1:-} == -q ]] && shift
target=${1:-}
if [[ ${FAKE_UNMOUNT_MODE:-ok} == persistent ]]; then
  exit 0
fi
[[ -s "$FAKE_MOUNT" ]] || exit 1
[[ $(cat "$FAKE_MOUNT") == "$target" ]]
SH

cat > "$bin/fusermount" <<'SH'
#!/usr/bin/env bash
set -uo pipefail
[[ ${1:-} == -u ]] && shift
target=${1:-}
printf 'fusermount -u %s\n' "$target" >> "$FAKE_CALL_LOG"
case ${FAKE_UNMOUNT_MODE:-ok} in
ok)
  : > "$FAKE_MOUNT"
  exit 0
  ;;
race)
  # The portal's auto_unmount won: the mount is gone, but fusermount still
  # rejects the stale /etc/mtab entry, as seen in CI run 47128776944.
  : > "$FAKE_MOUNT"
  printf 'fusermount: entry for %s not found in /etc/mtab\n' "$target" >&2
  exit 1
  ;;
persistent)
  printf 'fusermount: failed to unmount %s: Device or resource busy\n' "$target" >&2
  exit 1
  ;;
esac
SH

cat > "$bin/rm" <<'SH'
#!/usr/bin/env bash
set -uo pipefail
printf 'rm %s\n' "$*" >> "$FAKE_RM_LOG"
if [[ ${FAKE_RM_MODE:-ok} == race && ! -e "$FAKE_RM_LOG.raced" ]]; then
  : > "$FAKE_RM_LOG.raced"
  # mountpoint(1) already stopped listing the dead portal mount while the
  # kernel still refused to unlink it: the develop run 46994636981 failure.
  printf 'rm: cannot remove %s/runtime/doc: Is a directory\n' "${!#}" >&2
  : > "$FAKE_MOUNT"
  exit 1
fi
exec "$FAKE_REAL_RM" "$@"
SH

cat > "$bin/fvm" <<'SH'
#!/usr/bin/env bash
printf 'fvm %s\n' "$*" >> "$FAKE_CALL_LOG"
exit "${FAKE_FLUTTER_EXIT:-0}"
SH

cat > "$bin/gnome-keyring-daemon" <<'SH'
#!/usr/bin/env bash
cat > /dev/null
exit 0
SH

chmod +x "$bin"/*

failures=0
cases=0
run_case() {
  local name=$1 flutter_exit=$2 mount=$3 unmount=$4 rm_mode=$5 expect_status=$6 expect_state=$7 expect_text=${8:-}
  cases=$((cases + 1))
  local tmp=$fixture/tmp output status=0
  rm -rf "$tmp"
  mkdir -p "$tmp"
  : > "$FAKE_MOUNT"
  : > "$FAKE_CALL_LOG"
  : > "$FAKE_RM_LOG"
  rm -f "$FAKE_RM_LOG.raced"
  output=$(
    TMPDIR=$tmp PATH="$bin:$PATH" \
      FAKE_FLUTTER_EXIT=$flutter_exit FAKE_PORTAL_MOUNT=$mount FAKE_UNMOUNT_MODE=$unmount FAKE_RM_MODE=$rm_mode \
      bash "$script" 2>&1
  ) || status=$?

  local leftover=()
  mapfile -t leftover < <(find "$tmp" -mindepth 1 -maxdepth 1 -print 2>/dev/null)
  local status_ok=0 state_ok=0 text_ok=1
  if [[ $expect_status == nonzero ]]; then
    ((status != 0)) && status_ok=1
  else
    [[ $status == "$expect_status" ]] && status_ok=1
  fi
  if [[ $expect_state == gone ]]; then
    ((${#leftover[@]} == 0)) && state_ok=1
  else
    ((${#leftover[@]} == 1)) && state_ok=1
    if ((${#leftover[@]} == 1)) && grep -qF -- "${leftover[0]}" "$FAKE_RM_LOG"; then
      state_ok=0
      output+=$'\n'"the mounted state directory was passed to rm: ${leftover[0]}"
    fi
  fi
  if [[ -n $expect_text ]] && ! grep -qF -- "$expect_text" <<<"$output"; then
    text_ok=0
  fi

  if ((status_ok && state_ok && text_ok)); then
    printf 'ok   %s\n' "$name"
  else
    failures=$((failures + 1))
    printf 'FAIL %s (exit %s, expected %s; state %s, expected %s)\n' \
      "$name" "$status" "$expect_status" \
      "$(if ((${#leftover[@]})); then echo "left ${leftover[0]}"; else echo empty; fi)" "$expect_state"
    printf '%s\n' "$output" | sed 's/^/     /'
  fi
}

run_case 'green test, portal unmounts normally' 0 1 ok ok 0 gone
run_case 'green test, unmount races the portal auto_unmount' 0 1 race ok 0 gone
run_case 'failing test keeps its status through the race' 7 1 race ok 7 gone
run_case 'persistent mount is reported, state kept, not rm-ed' 0 1 persistent ok nonzero kept 'keeping'
run_case 'green test when the portal never mounted' 0 0 ok ok 0 gone
run_case 'rm races a dying portal mount' 0 1 ok race 0 gone

if ((failures > 0)); then
  echo "$failures of $cases case(s) failed"
  exit 1
fi
echo "all $cases cases passed"
