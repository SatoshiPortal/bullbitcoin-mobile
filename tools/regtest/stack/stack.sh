#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
root=$(pwd -P)
project=${COMPOSE_PROJECT_NAME:-bull-mobile-regtest}
services=(bitcoin elements electrs-btc electrs-liquid automine-btc automine-liquid
          faucet boltz-postgres boltz-lnd boltz-lnd-peer boltz boltz-ws)

die() { printf '%s\n' "$*" >&2; exit 1; }
usage() {
    cat <<'EOF'
Usage: stack.sh init | up | down [-v] | ps | logs [compose options/services]
                restart [services] | exec [-T] SERVICE COMMAND [args...]
                health | smoke | mine [count] | fund ADDRESS [btc|liquid] [amount]
                defines [host]

Set CONTAINER_ENGINE=docker or podman-compose to override auto-detection.
Set COMPOSE_PROJECT_NAME to isolate the resources of another checkout.
EOF
}

random_hex() {
    LC_ALL=C od -An -v -tx1 -N "$1" /dev/urandom | tr -d '[:space:]'
}

init() {
    if [[ -f .env ]]; then
        echo 'Keeping existing .env.'
        return
    fi
    local btc_user btc_password liquid_user liquid_password
    btc_user=$(random_hex 12)
    btc_password=$(random_hex 32)
    liquid_user=$(random_hex 12)
    liquid_password=$(random_hex 32)
    (
        umask 077
        set -C
        while IFS= read -r line; do
            case "$line" in
                BTC_RPC_USER=) line+="$btc_user" ;;
                BTC_RPC_PASSWORD=) line+="$btc_password" ;;
                LIQUID_RPC_USER=) line+="$liquid_user" ;;
                LIQUID_RPC_PASSWORD=) line+="$liquid_password" ;;
            esac
            printf '%s\n' "$line"
        done < .env.example > .env
    )
    echo 'Created .env with random RPC credentials.'
}

defines() {
    local host=${1:-${REGTEST_HOST:-}}
    if [[ -z "$host" && -f .env ]]; then
        host=$(sed -n 's/^REGTEST_HOST=//p' .env)
    fi
    host=${host:-127.0.0.1}
    [[ "$host" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ || "$host" =~ ^\[[a-fA-F0-9:]+\]$ ]] ||
        die 'Specify a bare host (no scheme, port, path or credentials).'
    printf '%s\n' "--dart-define=BULL_REGTEST_HOST=$host"
}

select_engine() {
    case "${CONTAINER_ENGINE:-auto}" in
        auto)
            if docker compose version >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
                compose_command=(docker compose)
            elif command -v podman-compose >/dev/null && command -v podman >/dev/null; then
                compose_command=(podman-compose)
            else
                die 'Start Docker with the Compose plugin or install Podman and podman-compose.'
            fi
            ;;
        docker|"docker compose")
            docker compose version >/dev/null || die 'Docker Compose is unavailable.'
            compose_command=(docker compose)
            ;;
        podman|podman-compose)
            command -v podman-compose >/dev/null && command -v podman >/dev/null ||
                die 'Podman and podman-compose are required.'
            compose_command=(podman-compose)
            ;;
        *) die 'CONTAINER_ENGINE must be docker or podman-compose.' ;;
    esac
    export CONTAINER_ENGINE=${compose_command[0]}
}

compose() { "${compose_command[@]}" -p "$project" -f compose.yaml "$@"; }

service_exec() {
    local tty=-T
    if [[ "${1:-}" == -T ]]; then
        shift
    elif [[ -t 0 && -t 1 ]]; then
        tty=
    fi
    (( $# >= 2 )) || die 'Usage: stack.sh exec [-T] SERVICE COMMAND [args...]'
    if [[ "$CONTAINER_ENGINE" == docker ]]; then
        compose exec ${tty:+-T} "$@"
        return
    fi

    # podman-compose 1.0.3 discards the exit status of exec. Resolve the
    # Compose service by label, then use the engine's native exec status.
    local engine=(podman) container
    container=$("${engine[@]}" ps --filter "label=com.docker.compose.project=$project" \
        --filter "label=com.docker.compose.project.working_dir=$root" \
        --filter "label=com.docker.compose.service=$1" --format '{{.ID}}') || return
    if [[ ! "$container" =~ ^[0-9a-f]+$ ]]; then
        printf 'Expected one running service in %s: %s\n' "$project" "$1" >&2
        return 1
    fi
    shift
    local flags=(-i)
    [[ -n "$tty" ]] || flags+=(-t)
    "${engine[@]}" exec "${flags[@]}" "$container" "$@"
}

health() {
    local service failed=0
    for service in "${services[@]}"; do
        service_exec -T "$service" sh -c 'kill -0 1' >/dev/null || failed=1
    done
    service_exec -T boltz-postgres pg_isready -q -U boltz -d boltz || failed=1
    service_exec -T faucet python3 /app/probe.py health || failed=1
    if (( failed )); then
        echo 'health: failed; inspect stack.sh ps and logs.' >&2
        return 1
    fi
    printf 'health: %s core services ready\n' "${#services[@]}"
}

smoke() {
    service_exec -T faucet python3 /app/probe.py smoke || return
    echo 'smoke: all core protocol checks passed'
}

up() {
    compose up -d
    local chain
    for chain in btc liquid; do
        service_exec -T "automine-$chain" python3 /app/faucet.py init "$chain"
    done
    bash "$root/scripts/boltz-init.sh" "$root/stack.sh"
    local deadline=$((SECONDS + 120))
    until health >/dev/null 2>&1 && smoke >/dev/null 2>&1; do
        if (( SECONDS >= deadline )); then
            health && smoke
            return 1
        fi
        sleep 2
    done
    echo 'Core regtest stack is ready.'
}

command=${1:-help}
if (( $# )); then shift; fi
case "$command" in
    help|-h|--help) usage; exit 0 ;;
    init) init; exit 0 ;;
    defines) defines "$@"; exit 0 ;;
    up|down|ps|logs|restart|exec|health|smoke|mine|fund) ;;
    *) usage >&2; exit 2 ;;
esac

[[ "$project" =~ ^[a-z0-9][a-z0-9_-]*$ ]] || die 'Invalid COMPOSE_PROJECT_NAME.'
select_engine
if [[ "$command" == up ]]; then init; fi
[[ -f .env ]] || die 'Run stack.sh init or make regtest-up first.'

case "$command" in
    up) up ;;
    down) compose down "$@" ;;
    ps|logs|restart) compose "$command" "$@" ;;
    exec) service_exec "$@" ;;
    health) health ;;
    smoke) smoke ;;
    mine)
        count=${1:-1}
        [[ $# -le 1 && "$count" =~ ^[1-9][0-9]{0,3}$ ]] && (( count <= 1000 )) ||
            die 'Usage: stack.sh mine [count between 1 and 1000]'
        for chain in btc liquid; do
            service_exec -T "automine-$chain" python3 /app/faucet.py mine "$chain" "$count"
        done
        ;;
    fund)
        (( $# >= 1 && $# <= 3 )) || die 'Usage: stack.sh fund ADDRESS [btc|liquid] [amount]'
        service_exec -T faucet python3 /app/faucet.py fund "${2:-btc}" "$1" "${3:-1}"
        ;;
esac
