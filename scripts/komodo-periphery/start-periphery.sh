#!/bin/bash
# Runs inside the virtual machine. Usage: start-periphery.sh SERVER_NAME
# Asks for a Komodo onboarding key, joins, then removes the key again.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
NAME="${1:?server name missing}"
[[ "$NAME" =~ ^[a-z0-9-]+$ ]] || { echo "Bad server name."; exit 1; }
CORE="$(sed -n 's/^PERIPHERY_CORE_ADDRESS=//p' periphery.env.template)"
dc() { docker compose -p periphery -f compose.yaml "$@"; }
plain() { sed "s/__SERVER_NAME__/$NAME/" periphery.env.template > periphery.env; }
healthy() {
  local id
  for _ in $(seq 1 24); do
    id="$(dc ps -q periphery)"
    [ -n "$id" ] && [ "$(docker inspect -f '{{.State.Health.Status}}' "$id")" = healthy ] && return 0
    sleep 5
  done
  return 1
}
echo "Checking the path to Komodo at $CORE"
code="$(curl -s -m 15 -o /dev/null -w '%{http_code}' "$CORE" || true)"
[ "$code" = 200 ] || { echo "Cannot reach Komodo from this virtual machine (result: $code). Nothing was started."; exit 1; }
echo "Reached it."
[ "${CHECK_ONLY:-0}" = 1 ] && { plain; dc config -q; rm -f periphery.env; echo "CHECKS PASSED"; exit 0; }
plain
dc pull -q
read -rsp "Paste the onboarding key from Komodo, then press Return: " KEY; echo
[[ "$KEY" =~ ^[A-Za-z0-9+/=_.:-]{16,}$ ]] || { rm -f periphery.env; echo "That doesn't look like a key. Nothing was started."; exit 1; }
trap plain EXIT   # whatever happens, take the key back out of the file
printf 'PERIPHERY_ONBOARDING_KEY=%s\n' "$KEY" >> periphery.env
unset KEY
dc up -d
echo "Waiting for $NAME to join (up to two minutes)..."
if ! healthy; then
  echo "It did not connect. Recent messages:"; dc logs --tail 15 --no-color periphery
  dc down; exit 1
fi
plain; trap - EXIT
dc up -d   # restart without the key
healthy || { echo "It joined, but did not reconnect without the key."; dc logs --tail 15 --no-color periphery; exit 1; }
echo "AIR CONNECTED: $NAME"
