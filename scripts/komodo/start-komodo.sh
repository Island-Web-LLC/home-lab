#!/bin/bash
# Run inside the lab VM. Asks for two passwords, saves them only in core.env, starts Komodo.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
ask() { # label, variable
  local a b
  while true; do
    read -rsp "$1: " a; echo
    if [[ ! $a =~ ^[A-Za-z0-9_-]{16,}$ ]]; then echo "  Use 16 or more letters, digits, - or _"; continue; fi
    read -rsp "  Again: " b; echo
    [[ $a == "$b" ]] && break; echo "  They don't match"
  done
  printf -v "$2" %s "$a"
}
if grep -q '=__[A-Z_]*__$' core.env; then
  echo "Create both passwords in the shared vault first, then paste them here."
  ask "Komodo database password" DB; ask "Komodo admin password" ADMIN
  t=$(<core.env); t=${t/__DB_PASSWORD__/"$DB"}; t=${t/__ADMIN_PASSWORD__/"$ADMIN"}
  printf '%s\n' "$t" > core.env.new; mv core.env.new core.env
  unset DB ADMIN t; echo "Saved."
else echo "Passwords are already set; keeping them."; fi
chmod 600 core.env
docker compose -p komodo -f mongo.compose.yaml --env-file core.env --env-file periphery.env up -d
echo "KOMODO STARTED"
