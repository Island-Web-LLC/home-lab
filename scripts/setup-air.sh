#!/bin/bash
# Set up an Air as a home lab worker. Run on the Air, from its administrator account:
#   ./setup-air.sh --dry-run    show the steps, change nothing
#   ./setup-air.sh              do them
# Safe to run again: finished steps are skipped. It never saves a password.
# Needs io.lima-vm.daemon.lab.plist in the same folder.
set -euo pipefail

MEMORY=1.5   # GB for the virtual machine
DISK=30      # GB
CPUS=2
BREW=/opt/homebrew/bin/brew
LIMA=/opt/homebrew/bin/limactl
LABEL=io.lima-vm.daemon.lab
PLIST=/Library/LaunchDaemons/$LABEL.plist
HERE="$(cd "$(dirname "$0")" && pwd)"
DRY=0; [ "${1:-}" = "--dry-run" ] && DRY=1

step() { printf '\n==> %s\n' "$1"; }
run()  { if [ "$DRY" = 1 ]; then printf '    would run: %s\n' "$*"; else "$@"; fi; }
as_lab() { sudo -iu lab "$@"; }
trap 'printf "\nSTOPPED: the step above failed. Fix it, then run this script again.\n"' ERR

step "1/7 Checks"
[ "$(uname -m)" = arm64 ] || { echo "This script is for Apple silicon Macs only."; exit 1; }
[ "$(id -u)" != 0 ] || { echo "Run this from the administrator account, not as root."; exit 1; }
id -Gn | tr ' ' '\n' | grep -qx admin || { echo "This account is not an administrator."; exit 1; }
plutil -lint "$HERE/$LABEL.plist"

step "2/7 Stay awake while plugged in"
run sudo pmset -c sleep 0

step "3/7 Homebrew"
if [ -x "$BREW" ]; then echo "Already installed."
elif [ "$DRY" = 1 ]; then echo "    would run: the official Homebrew installer"
else
  tmp="$(mktemp -d)"
  curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh -o "$tmp/install.sh"
  /bin/bash "$tmp/install.sh"
  rm -rf "$tmp"
fi

step "4/7 Lima and Docker tools"
run "$BREW" install lima docker docker-compose

step "5/7 Standard account: lab"
if id lab >/dev/null 2>&1; then echo "Already exists."
else
  echo "Choose a password for lab when asked, and save it in the vault."
  run sudo sysadminctl -addUser lab -fullName lab -shell /bin/zsh -password -
  [ "$DRY" = 1 ] || id lab >/dev/null
fi
if [ "$DRY" = 0 ]; then
  if id -Gn lab | tr ' ' '\n' | grep -qx admin; then echo "lab must not be an administrator."; exit 1; fi
  [ -d /Users/lab ] || sudo createhomedir -c -u lab
fi

step "6/7 Virtual machine, tested with hello-world"
if [ "$DRY" = 0 ] && sudo test -f "$PLIST"; then echo "Startup file already installed; skipping."
else
  if [ "$DRY" = 1 ] || ! sudo test -d /Users/lab/.lima/lab; then
    run as_lab "$LIMA" create --tty=false --name=lab --cpus=$CPUS --memory=$MEMORY --disk=$DISK --mount-none template:docker-rootful
  fi
  run as_lab "$LIMA" start --tty=false lab
  run as_lab "$LIMA" shell --workdir / lab docker run --rm hello-world
  run as_lab "$LIMA" stop lab
fi

step "7/7 Start with the Mac"
if [ "$DRY" = 0 ] && sudo test -f "$PLIST"; then echo "Already installed."
else
  run sudo install -o root -g wheel -m 644 "$HERE/$LABEL.plist" "$PLIST"
  run sudo launchctl bootstrap system "$PLIST"
fi

if [ "$DRY" = 1 ]; then printf '\nDRY RUN FINISHED. Nothing was changed.\n'
else
  echo "Waiting for the virtual machine to start again..."
  for _ in $(seq 1 30); do
    if as_lab "$LIMA" shell --workdir / lab docker info >/dev/null 2>&1; then
      printf '\nAIR SETUP FINISHED\n'; exit 0
    fi
    sleep 5
  done
  echo "The virtual machine did not come back. See /Users/lab/.lima/lab/launchd.stderr.log"; exit 1
fi
