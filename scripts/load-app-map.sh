#!/bin/bash
# Set up Komodo from the app map (machines/apps.toml on GitHub), without a browser.
#   ./load-app-map.sh                  add or change servers from the map, such as a new Air
#   ./load-app-map.sh --automatic      one-time setup, so apps and schedules merged on GitHub go live by themselves
#   ./load-app-map.sh --off            switch automatic updates off
#   ./load-app-map.sh --slack-webhook  save the Slack webhook in Komodo as a secret
# Signs in as admin, or add --user NAME. Asks for the password each time and stores nothing.
# Don't run the sync home-lab from Komodo's own page: that would unlock apps from their approved versions.
case $- in *[xav]*) set +xav; echo "Run this without bash -x, -v or -a: they can expose your password." >&2; exit 1;; esac
set -euo pipefail
unset PASSWORD TOKEN HOOK BODY # also stops an inherited variable passing these to other programs
URL=https://mac-mini.tail57ceb8.ts.net:8443
SYNC=home-lab REPO=Island-Web-LLC/home-lab MAP=machines/apps.toml
ACTION=update-from-github MEMORY=HOME_LAB_DEPLOYED ALERTER=slack-alerts APP=appointment-checker
ACCOUNT=admin RUNNING="" WAIT=300

fail() { printf '\n%s\n' "$*" >&2; exit 1; }
finish() { unset PASSWORD TOKEN HOOK BODY; if [ -t 0 ]; then stty echo; fi; }
trap finish EXIT
trap 'echo; if [ -n "$RUNNING" ]; then echo "Stopped waiting. Komodo may still be working: check $RUNNING in Komodo."; else echo "Stopped. Rerun the script to continue."; fi >&2; exit 130' INT TERM HUP
jq() { /usr/bin/jq "$@"; }

# Send the JSON on stdin to Komodo and print the reply. Secrets only travel through pipes,
# never as arguments. (No <<< or << here: this bash writes those to temporary files.)
# Returns 4 for "not found", 9 for "already exists", 1 for anything else.
api() {
  local reply code
  reply=$(/usr/bin/curl -q -sS -m 90 -w '\n%{http_code}' -H 'Content-Type: application/json' \
    -H @<([ -z "${TOKEN:-}" ] || printf 'Authorization: Bearer %s\n' "$TOKEN") --data-binary @- "$URL$1") ||
    fail "Can't reach Komodo. Check that Tailscale is connected and $URL opens, then try again."
  code=${reply##*$'\n'} reply=${reply%$'\n'*}
  case "$1:$code" in
    *:200) printf '%s' "$reply" ;;
    /auth/*:401) fail "Komodo didn't accept the password for $ACCOUNT. Copy it again from the password manager and rerun." ;;
    *:429) fail "Too many failed sign-ins. Wait a minute, then try again." ;;
    *:401 | *:403) fail "This account isn't allowed to do that. Run the script again and sign in as a Komodo admin." ;;
    *:404) return 4 ;;
    *:409) return 9 ;;
    *) fail "Komodo answered with an error (code $code) at $1. Nothing more was done. Check that Komodo is healthy, then try again." ;;
  esac
}

sign_in() {
  local reply
  read -rs -p "Komodo password for $ACCOUNT (hidden): " PASSWORD || fail "No password given. Run the script again."
  echo
  reply=$(printf '%s\n%s' "$ACCOUNT" "$PASSWORD" |
    jq -Rs 'index("\n") as $i | {username: .[:$i], password: .[$i+1:]}' | api /auth/login/LoginLocalUser)
  unset PASSWORD
  case "$(printf '%s' "$reply" | jq -r .type)" in
    Jwt) TOKEN=$(printf '%s' "$reply" | jq -er .data.jwt) ;;
    Totp | Passkey) fail "This account uses two-factor sign-in, which this script can't do. Use Komodo in the browser instead." ;;
    *) fail "Komodo's sign-in reply wasn't understood. Its version may have changed: use the browser instead." ;;
  esac
}

save_webhook() {
  local code=0 saved
  read -rs -p 'Slack webhook URL (hidden): ' HOOK || fail "No webhook given. Run the script again."
  echo
  [[ "$HOOK" =~ ^https://hooks\.slack\.com/[A-Za-z0-9/_-]+$ ]] ||
    fail "That isn't a Slack webhook: it must start with https://hooks.slack.com/. Nothing was saved. Copy it again from Slack and rerun."
  # Replies contain the value, so only its name and secret flag are kept.
  saved=$(printf '%s' "$HOOK" | jq -Rs '{name: "SLACK_WEBHOOK", value: ., is_secret: true}' |
    api /write/CreateVariable | jq -c '[.name, .is_secret]') || code=$?
  if [ "$code" = 9 ]; then # Already there: make sure it's secret before the new value goes in.
    echo '{"name":"SLACK_WEBHOOK","is_secret":true}' | api /write/UpdateVariableIsSecret > /dev/null ||
      fail "Couldn't mark SLACK_WEBHOOK as secret. The webhook wasn't saved. Try again."
    code=0
    saved=$(printf '%s' "$HOOK" | jq -Rs '{name: "SLACK_WEBHOOK", value: .}' |
      api /write/UpdateVariableValue | jq -c '[.name, .is_secret]') || code=$?
  fi
  [ "$code" = 0 ] && [ "$saved" = '["SLACK_WEBHOOK",true]' ] ||
    fail "Couldn't confirm the webhook was saved as a secret. Check Settings > Variables in Komodo."
  echo "Saved SLACK_WEBHOOK in Komodo as a secret. Running apps get it the next time they start or update."
}

# Turns a sync's pending server changes into {hash, count, stop: [reasons], lines: [preview]}.
# Apps and schedules are left to automatic updates.
CLEAN='def clean: gsub("<[^>]*>"; "") | gsub("[[:cntrl:]]+"; " ");
def safe: gsub("(?i)\\S*(hooks\\.|webhook/|services/T)\\S*"; "[removed]") | clean;'
PREVIEW="$CLEAN"'
# Komodo describes each resource as TOML, leaving out settings at their default.
def fields: reduce split("\n")[] as $l ({f: {}, k: null, end: "", bad: false};
  if .k then .f[.k] += "\n" + $l | .end as $e | if ($l | endswith($e)) then .k = null else . end
  elif $l == "" or ($l | test("^\\[")) then .
  elif ($l | test("^[A-Za-z0-9_.]+ = ")) then
    ($l | capture("^(?<k>[A-Za-z0-9_.]+) = (?<v>.*)$")) as $m | .f[$m.k] = $m.v
    | if $m.v == "\"\"\"" then .k = $m.k | .end = "\"\"\"" elif $m.v == "[" then .k = $m.k | .end = "]" else . end
  else .bad = true end) | if .k then .bad = true else . end;
def show($k): if . == null then "(default)"
  elif test("\n|://") or ($k | test("env|secret|token|pass|key|args|contents|command"; "i")) then "(text not shown)"
  else clean end;
[.info.resource_updates[]? | select(.target.type == "Server") | .target.type as $type | .data.type as $do
  | (.data.data.current // "" | fields) as $old | (.data.data.proposed // "" | fields) as $new
  | ($new.f.name // $old.f.name // "?" | clean | ltrimstr("\"") | rtrimstr("\"")) as $name
  | [($old.f + $new.f) | keys_unsorted[] | select($old.f[.] != $new.f[.])] as $keys
  | "\($type) \($name)" as $what
  | {line: ("  \($do | ascii_upcase)  \($what)" + if $do == "Delete" then "" else
      ([$keys[] | select($do != "Create" or . != "name") | . as $k | "\n      \($k): "
        + (if $do == "Create" then "" else ($old.f[$k] | show($k)) + " -> " end) + ($new.f[$k] | show($k))] | add // "") end),
     stop: [
      (if $do == "Delete" then "it would delete \($what)" elif $do != "Create" and $do != "Update" then "it has an unknown kind of change to \($what)" else empty end),
      (if $old.bad or $new.bad or $name == "?" then "the change to \($what) could not be read safely" else empty end),
      (if $do == "Update" then
        (if any($keys[]; test("address|key|tls")) then "it changes the address or key settings of \($what)" else empty end),
        (if any($keys[]; . == "enabled") and $new.f.enabled != "true" then "it would disable \($what)" else empty end),
        (if [$old.f[], $new.f[]] | any(contains("\n") and contains("\"\"\"")) then "the change to \($what) has multi-line text to check by hand" else empty end)
       else empty end)]}] as $changes
| .info as $i
| {hash: $i.pending_hash, count: ($changes | length), lines: [$changes[].line],
   stop: ([$changes[].stop[]]
    + (if $i.pending_error then ["Komodo could not read the app map: \($i.pending_error | clean)"] else [] end)
    + (if $i.pending_hash then [] else ["Komodo did not say which Git commit it read"] end))}'

refresh() { # sets PLAN
  PLAN=$(echo "{\"sync\":\"$SYNC\"}" | api /write/RefreshResourceSyncPending | jq -c "$PREVIEW") ||
    fail "Couldn't get the pending changes from Komodo. No app map changes were applied. Try again."
}
plan() { printf '%s' "$PLAN" | jq -r "$1"; }
stop_if_unsafe() {
  [ "$(plan '.stop | length')" = 0 ] || fail "Stopped, and nothing was applied, because:
$(plan '.stop[] | "  - " + .')
Fix machines/apps.toml on GitHub, or review it in Komodo under Syncs > $SYNC."
}

# Start something in Komodo and wait for its result: run PLACE PATH JSON. Sets LOG to what an Action printed.
run() {
  local update id waited=0
  RUNNING=$1
  update=$(printf '%s' "$3" | api "$2" | jq -c '{id: ._id["$oid"], status}') ||
    fail "Couldn't confirm that it started. Check $1 in Komodo before trying again."
  id=$(printf '%s' "$update" | jq -r .id)
  while :; do
    update=$(jq -n --arg id "$id" '{id: $id}' | api /read/GetUpdate | jq -c "$CLEAN"'{status, success,
      log: [.logs[] | select(.stage == "Execute Action") | .stdout | split("\n")[] | select(test("\\S") and (test("Action completed") | not)) | "  " + safe],
      why: [.logs[] | select(.success | not) | "  \(.stage | clean): " + ((.stderr // "") | split("\n") | map(select(test("\\S"))) | .[:4] | join(" ") | safe | .[:400])]}') ||
      fail "Lost contact while waiting. Check $1 in Komodo before trying again."
    [ "$(printf '%s' "$update" | jq -r .status)" != Complete ] || break
    [ "$waited" -lt "$WAIT" ] || fail "Still not finished after $((WAIT / 60)) minutes. Check $1 in Komodo before trying again."
    sleep 2; waited=$((waited + 2))
  done
  RUNNING=""
  LOG=$(printf '%s' "$update" | jq -r '.log[]')
  [ "$(printf '%s' "$update" | jq -r .success)" = true ] || fail "Komodo reported that it FAILED. Some of it may have been done.
$LOG
$(printf '%s' "$update" | jq -r '.why[]')
Open $1 in Komodo for the full log, then run this script again."
}
confirm() { local answer; echo; read -r -p "$1" answer || answer=""; [ "$answer" = yes ]; }

show_states() {
  echo; echo "Servers in Komodo:"
  echo '{}' | api /read/ListServers | jq -r "$CLEAN"'.[] | "  \(.name | clean): "
    + ({"Ok": "connected", "NotOk": "NOT reachable", "Disabled": "disabled"}[.info.state] // "unknown")'
}

ensure_sync() {
  local code=0 found
  found=$(echo "{\"sync\":\"$SYNC\"}" | api /read/GetResourceSync) || code=$?
  if [ "$code" = 4 ]; then
    jq -n --arg n "$SYNC" --arg r "$REPO" --arg m "$MAP" '{name: $n, config: {repo: $r, branch: "main",
      resource_path: [$m], managed: false, delete: false, webhook_enabled: false}}' |
      api /write/CreateResourceSync > /dev/null || fail "Couldn't create the sync $SYNC in Komodo. Try again."
    echo "Created the sync $SYNC in Komodo."
  elif [ "$code" != 0 ]; then
    exit 1
  else
    printf '%s' "$found" | jq -e --arg r "$REPO" --arg m "$MAP" '.config | .repo == $r and .branch == "main"
      and .resource_path == [$m] and .managed == false and .delete == false and .git_provider == "github.com"
      and .linked_repo == "" and .commit == "" and .files_on_host == false and .file_contents == ""' > /dev/null ||
      fail "The sync $SYNC in Komodo has different settings. Nothing was applied.
In Komodo, open Syncs > $SYNC. It needs repo $REPO, branch main, path $MAP, no fixed commit, and Managed Mode and Delete off."
  fi
}

load_map() {
  local before last
  ensure_sync
  refresh
  echo; echo "Server changes from Git commit $(plan '.hash // "unknown"'):"
  plan 'if .count == 0 then "  none" else .lines[] end'
  stop_if_unsafe
  if [ "$(plan .count)" = 0 ]; then
    echo "Komodo already has these servers. Apps and schedules are handled by automatic updates."
    show_states
    return
  fi

  confirm 'Type yes to apply these changes: ' || { echo "Nothing was applied."; return; }
  before=$PLAN
  refresh
  [ "$(plan .hash)" = "$(printf '%s' "$before" | jq -r .hash)" ] ||
    fail "The app map changed on GitHub after this preview. Nothing was applied. Run the script again to see the new changes."
  stop_if_unsafe
  [ "$PLAN" = "$before" ] || fail "Komodo's settings changed after this preview. Nothing was applied. Run the script again."

  run "Syncs > $SYNC" /execute/RunSync "{\"sync\":\"$SYNC\",\"resource_type\":\"Server\"}"
  last=$(echo "{\"sync\":\"$SYNC\"}" | api /read/GetResourceSync | jq -r .info.last_sync_hash)
  [ "$last" = "$(plan .hash)" ] ||
    fail "The sync finished, but applied commit $last, not the one you previewed. Review the latest change on GitHub now."
  echo "Applied. Komodo confirms commit $last."
  show_states
}

# Create or update one resource, then read it back: put TYPE NAME CONFIG [EXTRA CONFIG WHEN NEW]. Prints its config as Komodo now has it.
put() {
  local type=$1 key id code=0 extra='{}'
  [ $# -lt 4 ] || extra=$4
  key=$(printf '%s' "$type" | tr '[:upper:]' '[:lower:]')
  id=$(jq -n --arg k "$key" --arg n "$2" '{($k): $n}' | api "/read/Get$type" | jq -r '._id["$oid"]') || code=$?
  case "$code" in
    0) printf '%s' "$3" | jq --arg id "$id" '{id: $id, config: .}' | api "/write/Update$type" > /dev/null ;;
    4) printf '%s' "$3" | jq --arg n "$2" --argjson e "$extra" '{name: $n, config: (. + $e)}' | api "/write/Create$type" > /dev/null ;;
    *) exit 1 ;;
  esac || fail "Couldn't save $2 in Komodo. Run the script again."
  jq -n --arg k "$key" --arg n "$2" '{($k): $n}' | api "/read/Get$type" | jq -c .config
}

automatic() {
  local file action alerter saved
  file=$(cd "$(dirname "$0")" && pwd)/$ACTION.ts
  [ -f "$file" ] || fail "$file is missing. Get the latest home-lab files, then try again."
  [ "$(echo '{"name":"SLACK_WEBHOOK"}' | api /read/GetVariable | jq '.is_secret and (.value | length > 0)')" = true ] ||
    fail "The Slack webhook isn't saved yet. Run ./load-app-map.sh --slack-webhook first."
  echo "
This sets up, in Komodo:
  - Action $ACTION: every 5 minutes, checks what was merged on GitHub ($REPO, main).
    It locks each approved app to that exact version, starts it on its Air, and sets its schedule.
    Apps removed from the map are stopped. It never changes servers, users, secrets, or itself.
  - Variable $MEMORY: remembers what was started, so nothing starts twice.
  - Alerter $ALERTER: posts updates and problems to Slack with the saved webhook.
After this, ANYTHING merged into main that passes its checks goes live without another question."
  confirm "Type yes to set these up: " || { echo "Nothing was set up."; return; }

  alerter='{"enabled":true,"endpoint":{"type":"Slack","params":{"url":"[[SLACK_WEBHOOK]]"}},"alert_types":["ProcedureFailed","Custom"],"resources":[],"except_resources":[],"maintenance_windows":[]}'
  saved=$(put Alerter "$ALERTER" "$alerter" | jq --argjson w "$alerter" '.enabled and .endpoint.type == "Slack" and .alert_types == $w.alert_types')
  [ "$saved" = true ] || fail "Komodo didn't save $ALERTER as expected. Run the script again."
  # A new Action starts switched off. Rerunning this never switches off one that's on.
  action=$(jq -Rs '{file_contents: ., schedule_format: "Cron", schedule: "0 */5 * * * ?", schedule_timezone: "Pacific/Honolulu",
    schedule_alert: false, failure_alert: false, webhook_enabled: false, run_at_startup: false, arguments: "", reload_deno_deps: false}' < "$file")
  saved=$(put Action "$ACTION" "$action" '{"schedule_enabled":false}' | jq --argjson w "$action" '. as $got
    | all($w | to_entries[]; .key as $k | .value as $v | $got[$k] | if type == "string" and ($v | type) == "string" then rtrimstr("\n") == ($v | rtrimstr("\n")) else . == $v end)')
  [ "$saved" = true ] || fail "Komodo didn't save $ACTION as expected. Run the script again."
  echo "Created and checked. Trying it without changing anything..."

  WAIT=1200
  run "Actions > $ACTION" /execute/RunAction "{\"action\":\"$ACTION\",\"args\":{\"check\":true}}"
  echo; echo "$LOG"
  confirm "Type yes to do this now and switch on automatic updates (posts an update to Slack): " ||
    { echo "Nothing was started. If automatic updates were on, they still are. Otherwise run this again to switch them on."; return; }
  run "Actions > $ACTION" /execute/RunAction "{\"action\":\"$ACTION\"}"
  echo; echo "$LOG"
  saved=$(put Action "$ACTION" '{"schedule_enabled":true}' | jq '.schedule_enabled')
  [ "$saved" = true ] || fail "Couldn't switch on automatic updates. Run the script again."
  echo "Automatic updates are ON."
  jq -n --arg n "$MEMORY" '{name: $n}' | api /read/GetVariable |
    jq -e --arg a "$APP" '.value | fromjson | .apps[$a] // "" | test("^[0-9a-f]{64}$")' > /dev/null ||
    fail "But $APP hasn't started: see the messages above."
  confirm "Type yes to run $APP once now. It posts to Slack, plus one test alert: " ||
    { echo "Not run. It will run at its next scheduled time."; return; }
  run "Alerters > $ALERTER" /execute/TestAlerter "{\"alerter\":\"$ALERTER\"}"
  echo "Test alert sent. Running $APP (about a minute)..."
  run "Procedures > $APP-schedule" /execute/RunProcedure "{\"procedure\":\"$APP-schedule\"}"
  echo "$APP ran and finished normally. Check Slack for its message. You're done: Komodo won't need your password for new apps."
}

switch_off() {
  local saved code=0
  saved=$(jq -n --arg n "$ACTION" '{action: $n}' | api /read/GetAction | jq -r ._id) || code=$?
  [ "$code" != 4 ] || { echo "Automatic updates were never set up, so there's nothing to switch off."; return; }
  [ "$code" = 0 ] || exit 1
  saved=$(put Action "$ACTION" '{"schedule_enabled":false}' | jq .schedule_enabled)
  [ "$saved" = false ] || fail "Couldn't confirm that. Check Actions > $ACTION in Komodo."
  echo "Automatic updates are OFF. Apps keep running and their schedules CONTINUE, at their last approved versions.
To stop an app instead, remove it from the app map on GitHub while automatic updates are on."
}

USAGE="Use: ./load-app-map.sh [--user NAME] [--automatic | --off | --slack-webhook]"
TASK=load_map
while [ $# -gt 0 ]; do
  case "$1" in
    --user) ACCOUNT=${2:-}; [ -n "$ACCOUNT" ] || fail "$USAGE"; shift 2 ;;
    --automatic) TASK=automatic; shift ;;
    --off) TASK=switch_off; shift ;;
    --slack-webhook) TASK=save_webhook; shift ;;
    *) fail "$USAGE" ;;
  esac
done
sign_in
$TASK
