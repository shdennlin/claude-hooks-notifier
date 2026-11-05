#!/usr/bin/env bash
# Offline tests for the desktop-notification path of claude-notification-handler.sh.
#
# Nothing here can reach the real notifier: the handler runs with a PATH that holds only symlinks
# to the plain tools it needs plus stubs for terminal-notifier, osascript, uname, hc and
# herdr-app, so no notification is ever shown and Telegram is switched off.
#
# Usage: ./scripts/test-desktop-notifications.sh        (exit code 1 if any check fails)

set -uo pipefail

HANDLER="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/claude-notification-handler.sh"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/tools" "$T/data"

# Real tools the handler needs (resolved now, outside the restricted PATH)
for tool in bash jq sed grep head tail cat date basename dirname mkdir mv rm find tr cut git sort; do
    src="$(command -v "$tool" 2>/dev/null || true)"
    [[ -n "$src" ]] && ln -sf "$src" "$T/tools/$tool"
done

stub() { # stub NAME BODY...
    local name="$1"; shift
    printf '#!/bin/sh\n%s\n' "$*" > "$T/tools/$name"
    chmod +x "$T/tools/$name"
}
unstub() { rm -f "$T/tools/$1"; }

stub terminal-notifier 'printf "%s\n" "$@" > "$T_DIR/tn.args"; [ "$TN_MODE" = denied ] && echo "Could not request notification permission: Notifications are not allowed for this application"; exit 0'
stub osascript 'printf "%s\n" "$@" > "$T_DIR/osa.args"; exit 0'
stub uname 'echo "${FAKE_UNAME:-Darwin}"'
stub hc '[ "$1" = get ] && echo "{\"title\":\"improve-herdr\",\"labels\":{\"herdr.space\":\"sp1\",\"herdr.tab\":\"tb1\"}}"'
stub herdr-app 'exit 0'

PASS=0 FAIL=0
check() { # check "description" condition-exit-code
    if [[ "$2" -eq 0 ]]; then PASS=$((PASS + 1)); echo "  ok   $1"; else FAIL=$((FAIL + 1)); echo "  FAIL $1"; fi
}
has()  { grep -qF -- "$1" "$T/$2" 2>/dev/null; }

PAYLOAD='{"hook_event_name":"Stop","session_id":"t","cwd":"/tmp/proj","last_assistant_message":"all done"}'

run() { # run [ENV=VALUE ...]   -> fresh state, runs the handler, sets $RC
    rm -f "$T/tn.args" "$T/osa.args" "$T/data/notifier.log" "$T/stderr.txt"
    printf '%s' "$PAYLOAD" | env -i HOME="$T" PATH="$T/tools" T_DIR="$T" \
        CLAUDE_PLUGIN_DATA="$T/data" CLAUDE_NOTIFY_TELEGRAM=false "$@" \
        bash "$HANDLER" > /dev/null 2> "$T/stderr.txt"
    RC=$?
}

echo "isolation"
resolved="$(PATH="$T/tools" command -v osascript)"
check "osascript on the test PATH is the stub" "$([[ "$resolved" == "$T/tools/osascript" ]]; echo $?)"
resolved="$(PATH="$T/tools" command -v terminal-notifier)"
check "terminal-notifier on the test PATH is the stub" "$([[ "$resolved" == "$T/tools/terminal-notifier" ]]; echo $?)"

echo "macOS, no Herdr (iTerm)"
run TERM_PROGRAM=iTerm.app
check "exit 0" "$RC"
check "title is the project folder" "$(has "proj" tn.args; echo $?)"
check "click activates iTerm" "$(has "com.googlecode.iterm2" tn.args; echo $?)"
check "no -execute" "$([[ -z "$(grep -F -- '-execute' "$T/tn.args")" ]]; echo $?)"

echo "inside Herdr (HC_TERMINAL_ID + herdr-app)"
run HC_TERMINAL_ID=t1 TERM_PROGRAM=ghostty
check "title is the Herdr tab title" "$(has "improve-herdr" tn.args; echo $?)"
check "click activates Herdr" "$(has "dev.herdr.app" tn.args; echo $?)"
check "click selects its space and tab" "$(grep -F -A1 -e '-execute' "$T/tn.args" | grep -q 'space.select --id sp1 .*tab.select --id tb1'; echo $?)"

echo "HC_TERMINAL_ID set but no herdr-app (e.g. remote machine)"
hold="$(cat "$T/tools/herdr-app")"; unstub herdr-app
run HC_TERMINAL_ID=t1 TERM_PROGRAM=iTerm.app
check "title falls back to the project folder" "$(has "proj" tn.args; echo $?)"
check "click activates the terminal app, not Herdr" "$(has "com.googlecode.iterm2" tn.args; echo $?)"
check "Herdr bundle id not used" "$([[ -z "$(grep -F 'dev.herdr.app' "$T/tn.args")" ]]; echo $?)"
printf '%s\n' "$hold" > "$T/tools/herdr-app"; chmod +x "$T/tools/herdr-app"

echo "not macOS (uname = Linux), Herdr present"
run FAKE_UNAME=Linux HC_TERMINAL_ID=t1
check "exit 0" "$RC"
check "no terminal-notifier call" "$([[ ! -e "$T/tn.args" ]]; echo $?)"
check "no osascript call" "$([[ ! -e "$T/osa.args" ]]; echo $?)"
check "silent: empty stderr" "$([[ ! -s "$T/stderr.txt" ]]; echo $?)"
check "silent: no log file" "$([[ ! -e "$T/data/notifier.log" ]]; echo $?)"

echo "not macOS and no notifiers at all"
hold1="$(cat "$T/tools/terminal-notifier")"; hold2="$(cat "$T/tools/osascript")"; unstub terminal-notifier; unstub osascript
run FAKE_UNAME=Linux
check "silent: empty stderr" "$([[ ! -s "$T/stderr.txt" ]]; echo $?)"
check "silent: no log file" "$([[ ! -e "$T/data/notifier.log" ]]; echo $?)"

echo "macOS but no notifier installed"
run
check "exit 0" "$RC"
check "logged once, with a hint" "$(grep -q 'no desktop notifier available' "$T/data/notifier.log"; echo $?)"
printf '%s\n' "$hold1" > "$T/tools/terminal-notifier"; printf '%s\n' "$hold2" > "$T/tools/osascript"
chmod +x "$T/tools/terminal-notifier" "$T/tools/osascript"

echo "macOS, terminal-notifier not allowed by the system"
run TN_MODE=denied
check "falls back to osascript" "$([[ -e "$T/osa.args" ]]; echo $?)"
check "failure is logged" "$(grep -q 'Notifications are not allowed' "$T/data/notifier.log"; echo $?)"

echo
echo "$PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
