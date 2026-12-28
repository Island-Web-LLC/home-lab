#!/bin/bash
# Check from an Air that Komodo on the mini answers, and tell Slack when it stops or recovers.
#
#   ./check-mini.sh --install --dry-run    show the install steps, change nothing
#   ./check-mini.sh --install              install on this Air, from its administrator account
#   check-mini.sh                          one check; macOS runs this every 5 minutes as lab
#
# Three failures in a row send one alert. The next good check sends one recovery message.
# Messages wait in a file until Slack accepts them, so none are lost if Slack or the internet is down.
# The Slack webhook is a secret. It is kept only in a file that lab alone can read, never in Git.
# --install needs local.home-lab.check-mini.plist in the same folder. Safe to run again.
#
# Remove it, from the administrator account:
#   sudo launchctl bootout system/local.home-lab.check-mini
#   sudo rm /Library/LaunchDaemons/local.home-lab.check-mini.plist /usr/local/bin/check-mini.sh
#   sudo rm -r /Users/lab/.check-mini
set -uo pipefail

URL="${CHECK_MINI_URL:-https://mac-mini.tail57ceb8.ts.net:8443}"
DIR="${CHECK_MINI_DIR:-${HOME:-/Users/lab}/.check-mini}"
WEBHOOK_FILE="${CHECK_MINI_WEBHOOK_FILE:-$DIR/webhook}"
LIMIT=3   # failures in a row before an alert

log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1"; }

# ---------- Install ----------

install_it() {
  set -e
  local label=local.home-lab.check-mini here plist dry=0 webhook="" i
  local home=/Users/lab/.check-mini
  here="$(cd "$(dirname "$0")" && pwd)"
  plist="/Library/LaunchDaemons/$label.plist"
  [ "${1:-}" = "--dry-run" ] && dry=1
  run() { if [ "$dry" = 1 ]; then printf '    would run: %s\n' "$*"; else "$@"; fi; }
  trap 'printf "\nSTOPPED: the step above failed. Fix it, then run this script again.\n"' ERR

  printf '\n==> 1/3 Checks\n'
  [ "$(id -u)" != 0 ] || { echo "Run this from the administrator account, not as root."; exit 1; }
  plutil -lint "$here/$label.plist"
  if [ "$dry" = 0 ]; then
    id lab >/dev/null 2>&1 || { echo "There is no lab account. Run setup-air.sh first."; exit 1; }
    sudo -v
  fi

  printf '\n==> 2/3 Slack webhook\n'
  if [ "$dry" = 1 ]; then echo "    would ask for the webhook, hidden, and save it in $home/webhook"
  else
    if sudo test -s "$home/webhook"; then echo "One is already saved. Press Return to keep it."; fi
    read -rsp "Paste the Slack webhook (it stays hidden): " webhook; echo
    if [ -n "$webhook" ]; then
      case "$webhook" in
        *[!A-Za-z0-9:/._-]*) echo "That has characters a webhook never has."; exit 1 ;;
        https://hooks.slack.com/*) ;;
        *) echo "That isn't a Slack webhook. It starts with https://hooks.slack.com/"; exit 1 ;;
      esac
    elif ! sudo test -s "$home/webhook"; then echo "A webhook is needed."; exit 1
    fi
    sudo -u lab /bin/bash -c 'cd / && umask 077 && mkdir -p "$1" && chmod 700 "$1"' _ "$home"
    # printf is part of bash, so the webhook never shows in the list of running programs.
    if [ -n "$webhook" ]; then
      printf '%s\n' "$webhook" | sudo -u lab /bin/bash -c \
        'cd / && umask 077 && cat > "$1.new" && chmod 600 "$1.new" && mv -f "$1.new" "$1"' _ "$home/webhook"
    fi
    webhook=""
  fi

  printf '\n==> 3/3 Start with the Mac, then check every 5 minutes\n'
  run sudo install -d -o root -g wheel -m 755 /usr/local/bin
  run sudo install -o root -g wheel -m 755 "$here/check-mini.sh" /usr/local/bin/check-mini.sh
  run sudo install -o root -g wheel -m 644 "$here/$label.plist" "$plist"
  if [ "$dry" = 0 ] && sudo launchctl print "system/$label" >/dev/null 2>&1; then
    sudo launchctl bootout "system/$label" || true
    for i in 1 2 3 4 5 6 7 8 9 10; do
      sudo launchctl print "system/$label" >/dev/null 2>&1 || break
      sleep 1
    done
  fi
  run sudo launchctl bootstrap system "$plist"

  if [ "$dry" = 1 ]; then printf '\nDRY RUN FINISHED. Nothing was changed.\n'
  else printf '\nCHECK INSTALLED. Its log is %s/check-mini.log\n' "$home"; fi
}

# ---------- Slack ----------

# Send one message. The webhook goes to curl through stdin, so `ps` and the log never show it.
post() {
  set +x
  local webhook="" mode owner code
  if [ ! -f "$WEBHOOK_FILE" ] || [ ! -r "$WEBHOOK_FILE" ]; then log "Can't read the webhook file."; return 1; fi
  mode="$(/usr/bin/stat -L -f %Lp "$WEBHOOK_FILE")"
  owner="$(/usr/bin/stat -L -f %u "$WEBHOOK_FILE")"
  if [ "$mode" != 600 ] || [ "$owner" != "$(id -u)" ]; then
    log "Not using the webhook file: it must belong to this account with mode 600."; return 1
  fi
  IFS= read -r webhook < "$WEBHOOK_FILE" || [ -n "$webhook" ]
  case "$webhook" in
    *[!A-Za-z0-9:/._-]*) log "The webhook file has unexpected characters."; return 1 ;;
    https://*|http://127.0.0.1:*) ;;   # 127.0.0.1 is for testing
    *) log "The webhook file doesn't hold a web address."; return 1 ;;
  esac
  code="$(printf 'url = "%s"\n' "$webhook" | /usr/bin/curl -q --config - --silent \
    --connect-timeout 10 --max-time 20 --output /dev/null --write-out '%{http_code}' \
    --header 'Content-Type: application/json' --data "{\"text\":\"$1\"}" 2>/dev/null)" || code="000"
  [ "$code" = 200 ] && return 0
  log "Slack didn't accept the message (HTTP $code). It will be sent again next time."
  return 1
}

# Send waiting messages, oldest first. Stop at the first one that fails.
send_waiting() {
  local message
  while [ -s "$DIR/outbox" ]; do
    IFS= read -r message < "$DIR/outbox" || return 1
    post "$message" || return 1
    log "Sent to Slack: $message"
    { tail -n +2 "$DIR/outbox" > "$DIR/outbox.new" && mv -f "$DIR/outbox.new" "$DIR/outbox"; } || return 1
  done
}

# ---------- One check ----------

save_state() { printf '%s %s %s\n' "$fails" "$down" "$since" > "$DIR/state.new" && mv -f "$DIR/state.new" "$DIR/state"; }

check() {
  umask 077
  mkdir -p "$DIR" || exit 1
  local code now me message=""
  fails=0 down=0 since=0   # failures in a row; 1 after an alert; when the failures began
  [ -f "$DIR/state" ] && read -r fails down since < "$DIR/state"
  if ! [[ "$fails $down $since" =~ ^[0-9]+\ [01]\ [0-9]+$ ]]; then
    log "The saved state was damaged; starting again."; fails=0 down=0 since=0
  fi
  now="$(date +%s)"
  me="$(hostname -s | tr -cd 'A-Za-z0-9-')"

  code="$(/usr/bin/curl -q --silent --connect-timeout 10 --max-time 20 \
    --output /dev/null --write-out '%{http_code}' "$URL" 2>/dev/null)" || code="000"

  if [ "$code" = 200 ]; then
    [ "$fails" = 0 ] || log "The mini answered after $fails failed checks."
    if [ "$down" = 1 ]; then
      message="Mac mini: Komodo is answering again. It was unreachable from $(when "$since") to $(when "$now"). Checked from $me."
    fi
    fails=0 down=0 since=0
  else
    [ "$fails" != 0 ] || since="$now"
    fails=$((fails + 1))
    log "No good answer from the mini (HTTP $code), $fails in a row."
    if [ "$fails" -ge "$LIMIT" ] && [ "$down" = 0 ]; then
      message="Mac mini: Komodo has not answered $fails checks in a row, since $(when "$since"). Checked from $me. Look at the mini's power, whether it needs unlocking after a restart, Komodo, and $me's own Tailscale connection."
      down=1
    fi
  fi

  # Queue the message before saving the state: a crash between the two repeats a message, never loses one.
  if [ -n "$message" ]; then printf '%s\n' "$message" >> "$DIR/outbox" || exit 1; fi
  save_state || { log "Can't save to $DIR."; exit 1; }
  send_waiting
}

when() { date -r "$1" '+%b %d %H:%M %Z'; }

case "${1:-}" in
  --install) install_it "${2:-}" ;;
  "") check ;;
  *) echo "Use: check-mini.sh [--install [--dry-run]]"; exit 2 ;;
esac
