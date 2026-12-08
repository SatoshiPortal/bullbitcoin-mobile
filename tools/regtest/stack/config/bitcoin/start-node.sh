#!/bin/sh
set -eu
umask 077

case "$1" in
    bitcoin)
        daemon=bitcoind
        network=regtest
        rpc_user=$BTC_RPC_USER
        rpc_password=$BTC_RPC_PASSWORD
        ;;
    elements)
        daemon=elementsd
        network=liquidregtest
        rpc_user=$LIQUID_RPC_USER
        rpc_password=$LIQUID_RPC_PASSWORD
        ;;
    *) exit 2 ;;
esac

for value in "$rpc_user" "$rpc_password"; do
    case "$value" in
        ""|*[!a-zA-Z0-9._-]*)
            echo "RPC credentials must use letters, digits, dot, underscore or hyphen." >&2
            exit 2
            ;;
    esac
done

mkdir -p "/rpc/$network"
# With explicit rpcpassword Core does not generate its own RPC cookie.
printf '%s:%s' "$rpc_user" "$rpc_password" > "/rpc/$network/.cookie.new"
mv "/rpc/$network/.cookie.new" "/rpc/$network/.cookie"
cat "/config/$1.conf" > /run/node/node.conf
printf '\nrpcuser=%s\nrpcpassword=%s\n' "$rpc_user" "$rpc_password" >> /run/node/node.conf
unset BTC_RPC_USER BTC_RPC_PASSWORD LIQUID_RPC_USER LIQUID_RPC_PASSWORD
exec "$daemon" -datadir=/data -conf=/run/node/node.conf
