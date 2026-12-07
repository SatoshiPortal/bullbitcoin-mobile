#!/usr/bin/env bash
set -euo pipefail

# A separate data directory and Secret Service keep restored wallets out of
# both the aggregate suite and the developer's normal desktop keyring.
if [[ "$(uname -s)" != Linux ]]; then
  echo "The isolated RecoverBull integration test requires Linux." >&2
  exit 1
fi

# xdg-document-portal mounts a FUSE filesystem on $XDG_RUNTIME_DIR/doc and
# auto-unmounts it when its D-Bus session closes. Unmounting from inside the
# session (below) leaves the portal alive, so the mount is stable. This helper
# still verifies the outcome: a concurrent auto_unmount can make `fusermount`
# reject a stale /etc/mtab entry even though the mount is already gone. Retries
# are bounded and only ever delay while the mount is still reported.
unmount_documents() {
  local target=$1
  [[ -d $target ]] || return 0
  mountpoint -q "$target" || return 0
  for _ in 1 2 3 4 5; do
    if fusermount -u "$target"; then
      if ! mountpoint -q "$target"; then
        return 0
      fi
    elif ! mountpoint -q "$target"; then
      echo "recoverbull integration: $target was already unmounted concurrently; continuing." >&2
      return 0
    fi
    sleep 0.1
  done
  echo "recoverbull integration: $target is still mounted after five unmount attempts." >&2
  return 1
}
export -f unmount_documents

# Remove the state directory, tolerating a mount that the kernel drops between
# attempts; report a real removal failure instead of leaving it in the logs.
remove_state() {
  local attempt
  for attempt in 1 2 3 4 5; do
    rm -rf "$state" && return 0
    sleep 0.1
  done
  return 1
}

state="$(mktemp -d)"
finish() {
  local code=$? unmount_status=0
  trap - EXIT
  unmount_documents "$state/runtime/doc" || unmount_status=$?
  if ((unmount_status != 0)); then
    echo "recoverbull integration: the document portal is still mounted at $state/runtime/doc; keeping $state for inspection." >&2
    if ((code != 0)); then exit "$code"; fi
    exit 1
  fi
  if ! remove_state; then
    echo "recoverbull integration: could not remove $state." >&2
    if ((code != 0)); then exit "$code"; fi
    exit 1
  fi
  exit "$code"
}
trap finish EXIT
export XDG_DATA_HOME="$state/data" XDG_CONFIG_HOME="$state/config" XDG_RUNTIME_DIR="$state/runtime"
unset GNOME_KEYRING_CONTROL GNOME_KEYRING_PID
mkdir -m 700 -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_RUNTIME_DIR" "$state/documents"
printf 'XDG_DOCUMENTS_DIR="%s/documents"\n' "$state" > "$XDG_CONFIG_HOME/user-dirs.dirs"
dbus-run-session -- bash -c '
  set -euo pipefail
  echo "" | gnome-keyring-daemon --unlock --daemonize --components=secrets
  status=0
  fvm flutter test integration_test/recoverbull_test.dart -d linux --reporter=expanded || status=$?
  # Unmount before the session (and therefore the portal) ends; finish() is the
  # safety net for a session that died without reaching this point.
  unmount_documents "$XDG_RUNTIME_DIR/doc" || true
  exit "$status"
'
