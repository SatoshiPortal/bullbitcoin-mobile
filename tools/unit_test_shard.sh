#!/usr/bin/env bash
# Runs the unit tests of the current workspace member, or one shard of them.
#
# Usage: unit_test_shard.sh flutter|dart [test args...]
#
# With TEST_TOTAL_SHARDS > 1, the member's test files are dealt round-robin across the shards and TEST_SHARD_INDEX picks one.
# Sharding by file compiles each file once in total, whereas the runners' own --total-shards splits tests and so loads and compiles every file in every shard.
# The deal starts at an offset derived from the member name so that small members do not all land on shard 0.
set -euo pipefail

runner=$1
shift
total=${TEST_TOTAL_SHARDS:-1}
index=${TEST_SHARD_INDEX:-0}

# Match the PATH seen before the outer FVM/Melos invocation so every member runs with one FVM layer.
if [[ -n ${UNIT_TEST_HOST_PATH:-} ]]; then
  export PATH="$UNIT_TEST_HOST_PATH"
fi

# Hook-owning members declare codegen dev_dependencies (e.g. ffigen) that are
# absent from the root workspace hook graph. Running them from the workspace
# root keeps hooks_runner's input.json identical to build_runner/prepare-x64 so
# the packed Native Assets libraries are reused instead of recompiled.
root_real=""
rel_pkg=""
if [[ -n ${UNIT_TEST_WORKSPACE_ROOT:-} && -n ${UNIT_TEST_ROOT_PACKAGES:-} && -n ${MELOS_PACKAGE_NAME:-} ]]; then
  case ",$UNIT_TEST_ROOT_PACKAGES," in
    *",$MELOS_PACKAGE_NAME,"*)
      root_real=$(cd "$UNIT_TEST_WORKSPACE_ROOT" && pwd -P)
      pkg_real=$(pwd -P)
      if [[ "$pkg_real" == "$root_real/"* ]]; then
        rel_pkg="${pkg_real#"$root_real"/}"
      fi
      ;;
  esac
fi

trace_access_tests() {
  # Keep the original invocation and opt in to filtered verbose diagnostics in CI.
  # Emit only fixed labels and numeric values, never environment or arguments.
  local start=$SECONDS status=0
  echo "Access shard trace: start"
  if [[ ${TRACE_ACCESS_HOOKS:-0} == 1 ]]; then
    python3 "$(dirname "${BASH_SOURCE[0]}")/trace_access_hooks.py" \
      fvm "$runner" test "$@" -v || status=$?
  else
    fvm "$runner" test "$@" || status=$?
  fi
  echo "Access shard trace: end (elapsed $((SECONDS - start))s, exit $status)"
  return "$status"
}

if [[ "$total" -le 1 ]]; then
  if [[ ${TRACE_ACCESS_SHARD:-0} == 1 && $runner == flutter && ${MELOS_PACKAGE_NAME:-} == access ]]; then
    trace_access_tests "$@"
    exit $?
  fi
  if [[ -n $rel_pkg ]]; then
    cd "$root_real"
    exec fvm "$runner" test "$@" "$rel_pkg/test"
  fi
  exec fvm "$runner" test "$@"
fi
if [[ "$index" -lt 0 || "$index" -ge "$total" ]]; then
  echo "TEST_SHARD_INDEX must be in [0, $total), got $index" >&2
  exit 2
fi

pkg_name="${MELOS_PACKAGE_NAME:-$(basename "$PWD")}"
offset=$(( $(printf %s "$pkg_name" | cksum | cut -d' ' -f1) % total ))
mapfile -t files < <(
  find test -name '*_test.dart' -type f | LC_ALL=C sort |
    awk -v n="$total" -v i="$index" -v o="$offset" '(NR - 1 + o) % n == i'
)

if [[ ${#files[@]} -eq 0 ]]; then
  echo "No test files in shard $index of $total."
  exit 0
fi

priority_file=${UNIT_TEST_PRIORITY_FILE:-$(dirname "${BASH_SOURCE[0]}")/slow_unit_test_files.txt}
if [[ -r "$priority_file" ]]; then
  declare -A _assigned=()
  declare -A _seen=()
  for f in "${files[@]}"; do
    _assigned["$f"]=1
  done
  ordered=()
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="${line%"${line##*[![:space:]]}"}"
    line="${line#"${line%%[![:space:]]*}"}"
    [[ -n "$line" ]] || continue
    case "$line" in
      "$pkg_name:"*)
        rel="${line#"$pkg_name:"}"
        if [[ -n ${_assigned["$rel"]+set} && -z ${_seen["$rel"]+set} ]]; then
          ordered+=("$rel")
          _seen["$rel"]=1
        fi
        ;;
    esac
  done < "$priority_file"
  for f in "${files[@]}"; do
    if [[ -z ${_seen["$f"]+set} ]]; then
      ordered+=("$f")
    fi
  done
  files=("${ordered[@]}")
fi

if [[ -n $rel_pkg ]]; then
  for i in "${!files[@]}"; do
    files[i]="$rel_pkg/${files[i]}"
  done
  cd "$root_real"
fi
echo "Shard $index of $total: ${#files[@]} test files."
if [[ ${TRACE_ACCESS_SHARD:-0} == 1 && $runner == flutter && ${MELOS_PACKAGE_NAME:-} == access ]]; then
  trace_access_tests "$@" "${files[@]}"
  exit $?
fi
exec fvm "$runner" test "$@" "${files[@]}"
