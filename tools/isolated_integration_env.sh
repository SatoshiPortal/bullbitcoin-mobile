#!/usr/bin/env bash
# Shared XDG isolation and Native Assets hook-environment preservation helpers
# for local containerized integration test runners.

unmount_documents() {
  local target=$1
  [[ -d $target ]] || return 0
  command -v mountpoint >/dev/null 2>&1 || return 0
  mountpoint -q "$target" || return 0
  for _ in 1 2 3 4 5; do
    if fusermount -u "$target" >/dev/null 2>&1; then
      if ! mountpoint -q "$target"; then
        return 0
      fi
    elif ! mountpoint -q "$target"; then
      return 0
    fi
    sleep 0.1
  done
  echo "Isolated integration cleanup: $target is still mounted after five unmount attempts." >&2
  return 1
}

unmount_state_documents() {
  local state_dir=$1
  local status=0 doc
  for doc in "$state_dir"/*/runtime/doc; do
    unmount_documents "$doc" || status=$?
  done
  return "$status"
}

remove_isolated_state() {
  local state_dir=$1 use_sudo=${2:-0} attempt
  for attempt in 1 2 3 4 5; do
    if [[ $use_sudo == 1 ]]; then
      sudo rm -rf -- "$state_dir" && return 0
    else
      rm -rf -- "$state_dir" && return 0
    fi
    sleep 0.1
  done
  return 1
}

prepare_xdg_test_home() {
  local test_home=$1
  mkdir -p "$test_home"/{data,config,cache,documents,runtime}
  chmod 700 "$test_home/runtime"
  printf 'XDG_DOCUMENTS_DIR="%s/documents"\n' "$test_home" > "$test_home/config/user-dirs.dirs"
}

build_hook_env() {
  local -n _out=$1
  export FVM_CACHE_PATH="${FVM_CACHE_PATH:-$HOME/fvm}"
  export PUB_CACHE="${PUB_CACHE:-$HOME/.pub-cache}"
  export RUSTUP_HOME="${RUSTUP_HOME:-$HOME/.rustup}"
  export CARGO_HOME="${CARGO_HOME:-$HOME/.cargo}"
  if ! command -v cargo >/dev/null 2>&1 && [[ -d "$CARGO_HOME/bin" ]]; then
    export PATH="$CARGO_HOME/bin:$PATH"
  fi
  _out=(
    "HOME=$HOME"
    "PATH=$PATH"
    "FVM_CACHE_PATH=$FVM_CACHE_PATH"
    "PUB_CACHE=$PUB_CACHE"
    "RUSTUP_HOME=$RUSTUP_HOME"
    "CARGO_HOME=$CARGO_HOME"
    "RUSTUP_AUTO_INSTALL=${RUSTUP_AUTO_INSTALL:-0}"
  )
  local var
  for var in \
    TMPDIR TEMP TMP PROTOC RUSTUP_TOOLCHAIN LIBCLANG_PATH \
    ANDROID_HOME ANDROID_SDK_ROOT ANDROID_NDK_HOME ANDROID_NDK_ROOT \
    HTTP_PROXY HTTPS_PROXY ALL_PROXY NO_PROXY \
    http_proxy https_proxy all_proxy no_proxy; do
    if [[ ${!var+set} == set ]]; then
      _out+=("$var=${!var}")
    fi
  done
}

run_isolated_flutter_test() {
  local test_home=$1
  shift
  local -a extra_env=()
  while [[ $# -gt 0 && $1 != -- ]]; do
    extra_env+=("$1")
    shift
  done
  [[ ${1:-} == -- ]] || {
    echo "run_isolated_flutter_test: expected '--' before command" >&2
    return 2
  }
  shift

  local -a hook_env=()
  build_hook_env hook_env
  prepare_xdg_test_home "$test_home"

  # Preserve host HOME/PATH and hook toolchain variables across sudo/unshare,
  # while isolating app/keyring state strictly through XDG directories.
  net_exec env -u GNOME_KEYRING_CONTROL -u GNOME_KEYRING_PID \
    "${hook_env[@]}" \
    "${extra_env[@]}" \
    XDG_DOCUMENTS_DIR="$test_home/documents" \
    XDG_DATA_HOME="$test_home/data" \
    XDG_CONFIG_HOME="$test_home/config" \
    XDG_CACHE_HOME="$test_home/cache" \
    XDG_RUNTIME_DIR="$test_home/runtime" \
    xvfb-run -a dbus-run-session -- bash -c '
      set -euo pipefail
      echo -n ci | gnome-keyring-daemon --unlock --daemonize --components=secrets >/dev/null
      status=0
      "$@" || status=$?
      doc="${XDG_RUNTIME_DIR:-}/doc"
      if [[ -d $doc ]] && command -v mountpoint >/dev/null 2>&1 && mountpoint -q "$doc"; then
        for _ in 1 2 3 4 5; do
          fusermount -u "$doc" >/dev/null 2>&1 || true
          mountpoint -q "$doc" || break
          sleep 0.1
        done
      fi
      exit "$status"
    ' _ "$@"
}
