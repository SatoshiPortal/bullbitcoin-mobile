#!/usr/bin/env bash
# Shared XDG isolation and Native Assets hook-environment preservation helpers
# for local containerized integration test runners.

_unescape_mountinfo_prefix() {
  local mountinfo=$1 prefix=$2
  awk -v prefix="$prefix" '
    {
      mp = $5
      gsub(/\\040/, " ", mp)
      gsub(/\\011/, "\t", mp)
      gsub(/\\012/, "\n", mp)
      gsub(/\\134/, "\\\\", mp)
      if (index(mp, prefix) == 1) print mp
    }
  ' "$mountinfo"
}

_is_mounted() {
  local target=$1
  local mountinfo=${ISOLATED_MOUNTINFO_FILE:-/proc/self/mountinfo}
  if [[ -r $mountinfo ]]; then
    awk -v target="$target" '
      {
        mp = $5
        gsub(/\\040/, " ", mp)
        gsub(/\\011/, "\t", mp)
        gsub(/\\012/, "\n", mp)
        gsub(/\\134/, "\\\\", mp)
        if (mp == target) {
          found = 1
          exit 0
        }
      }
      END { exit(found ? 0 : 1) }
    ' "$mountinfo"
    return $?
  fi
  command -v mountpoint >/dev/null 2>&1 || return 1
  mountpoint -q "$target" 2>/dev/null
}

unmount_documents() {
  local target=$1
  _is_mounted "$target" || return 0
  for _ in 1 2 3 4 5; do
    if fusermount -u "$target" >/dev/null 2>&1; then
      if ! _is_mounted "$target"; then
        return 0
      fi
    elif ! _is_mounted "$target"; then
      return 0
    fi
    sleep 0.1
  done
  echo "Isolated integration cleanup: $target is still mounted after five unmount attempts." >&2
  return 1
}

unmount_state_documents() {
  local state_dir=$1
  local mountinfo=${ISOLATED_MOUNTINFO_FILE:-/proc/self/mountinfo}
  local status=0 doc prev_nullglob
  local -a targets=()
  local -A seen=()

  prev_nullglob=$(shopt -p nullglob || true)
  shopt -s nullglob
  for doc in "$state_dir"/*/runtime/doc; do
    if [[ -z ${seen["$doc"]+set} ]]; then
      seen["$doc"]=1
      targets+=("$doc")
    fi
  done
  eval "$prev_nullglob"

  if [[ -r $mountinfo ]]; then
    while IFS= read -r doc; do
      if [[ -n $doc && -z ${seen["$doc"]+set} ]]; then
        seen["$doc"]=1
        targets+=("$doc")
      fi
    done < <(_unescape_mountinfo_prefix "$mountinfo" "$state_dir/")
  fi

  for doc in "${targets[@]}"; do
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
  local cargo_bin="${CARGO_HOME:-$HOME/.cargo}/bin"
  if ! command -v cargo >/dev/null 2>&1 && [[ -d "$cargo_bin" ]]; then
    export PATH="$cargo_bin:$PATH"
  fi
  _out=(
    "HOME=$HOME"
    "PATH=$PATH"
  )
  local var
  for var in \
    FVM_CACHE_PATH PUB_CACHE PROTOC LIBCLANG_PATH \
    TMPDIR TEMP TMP GOPATH \
    ANDROID_HOME ANDROID_SDK_ROOT ANDROID_NDK ANDROID_NDK_HOME \
    ANDROID_NDK_LATEST_HOME ANDROID_NDK_ROOT \
    HTTP_PROXY HTTPS_PROXY ALL_PROXY NO_PROXY \
    http_proxy https_proxy all_proxy no_proxy; do
    if [[ ${!var+set} == set ]]; then
      _out+=("$var=${!var}")
    fi
  done
  while IFS= read -r var; do
    [[ -n $var ]] || continue
    if [[ ${!var+set} == set ]]; then
      _out+=("$var=${!var}")
    fi
  done < <(compgen -e | LC_ALL=C grep -E '^(CARGO|RUSTUP|CCACHE|NIX|CONAN|DOTNET|NUGET)_' | LC_ALL=C sort -u || true)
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
      cleanup_portal() {
        local rc=$?
        trap - EXIT
        local doc="${XDG_RUNTIME_DIR:-}/doc"
        local mountinfo="${ISOLATED_MOUNTINFO_FILE:-/proc/self/mountinfo}"
        is_doc_mounted() {
          if [[ -r $mountinfo ]]; then
            awk -v target="$doc" '\''
              {
                mp = $5
                gsub(/\\040/, " ", mp)
                gsub(/\\011/, "\t", mp)
                gsub(/\\012/, "\n", mp)
                gsub(/\\134/, "\\\\", mp)
                if (mp == target) { found = 1; exit 0 }
              }
              END { exit(found ? 0 : 1) }
            '\'' "$mountinfo"
            return $?
          fi
          command -v mountpoint >/dev/null 2>&1 && mountpoint -q "$doc" 2>/dev/null
        }
        if [[ -n ${XDG_RUNTIME_DIR:-} ]] && is_doc_mounted; then
          for _ in 1 2 3 4 5; do
            fusermount -u "$doc" >/dev/null 2>&1 || true
            is_doc_mounted || break
            sleep 0.1
          done
        fi
        exit "$rc"
      }
      trap cleanup_portal EXIT
      echo -n ci | gnome-keyring-daemon --unlock --daemonize --components=secrets >/dev/null
      "$@"
    ' _ "$@"
}
