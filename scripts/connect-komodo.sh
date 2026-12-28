#!/bin/bash
# Connect this Air to Komodo. Run on the Air, from its administrator account, after setup-air.sh:
#   ./connect-komodo.sh air-1
# Needs the komodo-periphery folder beside it.
set -euo pipefail
NAME="${1:?Give the server name, for example: ./connect-komodo.sh air-1}"
HERE="$(cd "$(dirname "$0")" && pwd)/komodo-periphery"
in_vm() { sudo -iu lab /opt/homebrew/bin/limactl shell --workdir / lab "$@"; }
in_vm mkdir -p -m 700 /home/lab.guest/komodo-periphery
for f in compose.yaml periphery.env.template start-periphery.sh; do
  in_vm tee "/home/lab.guest/komodo-periphery/$f" < "$HERE/$f" > /dev/null
done
in_vm bash /home/lab.guest/komodo-periphery/start-periphery.sh "$NAME"
