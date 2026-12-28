#!/usr/bin/env bash
# Checks that the bot token never reaches curl's arguments. Uses a fake curl, so it sends nothing.
set -euo pipefail

HANDLER="$(cd "$(dirname "$0")" && pwd)/claude-notification-handler.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/home/.claude"
cat > "$WORK/bin/curl" <<'SH'
#!/bin/bash
printf '%s\n' "$@" > "$OUT/args"
while [[ $# -gt 0 ]]; do [[ "$1" == "--config" ]] && cat "$2" > "$OUT/config"; shift; done
printf 200
SH
chmod +x "$WORK/bin/curl"
CONFIG="$WORK/telegram.curl"
FAILED=0

# run ENV_TOKEN: one Stop event through the handler; leaves args and config in $WORK
run() {
    rm -f "$WORK/args" "$WORK/config"
    echo '{"session_id":"token-test","cwd":"/tmp","hook_event_name":"Stop"}' \
        | env -u CLAUDE_PLUGIN_OPTION_TELEGRAM_BOT_TOKEN -u CLAUDE_PLUGIN_OPTION_TELEGRAM_CHAT_ID \
            -u CLAUDE_PLUGIN_OPTION_NOTIFY_TELEGRAM -u CLAUDE_PLUGIN_OPTION_NOTIFY_DESKTOP -u CLAUDE_PLUGIN_DATA \
            HOME="$WORK/home" OUT="$WORK" PATH="$WORK/bin:$PATH" TELEGRAM_BOT_TOKEN="$1" TELEGRAM_CHAT_ID=1 \
            CLAUDE_NOTIFY_TELEGRAM=true CLAUDE_NOTIFY_DESKTOP=false CLAUDE_NOTIFY_TELEGRAM_CONFIG="$CONFIG" \
            "$BASH" "$HANDLER" >/dev/null 2>&1
}
check() { if eval "$2"; then echo "✅ $1"; else echo "❌ $1"; FAILED=1; fi; }

run ENVTOKEN
check "no file: request is sent" '[[ -s "$WORK/args" ]]'
check "no file: token is not in the arguments" '! grep -q ENVTOKEN "$WORK/args"'
check "no file: token reaches curl through --config" 'grep -q "/botENVTOKEN/sendMessage" "$WORK/config"'

printf 'url = "https://api.telegram.org/botFILETOKEN/sendMessage"\n' > "$CONFIG"
chmod 600 "$CONFIG"
run ENVTOKEN
check "file: used instead of TELEGRAM_BOT_TOKEN" 'grep -q "/botFILETOKEN/sendMessage" "$WORK/config"'
check "file: no token in the arguments" '! grep -qE "FILETOKEN|ENVTOKEN" "$WORK/args"'
run ""
check "file: enough without TELEGRAM_BOT_TOKEN" 'grep -q FILETOKEN "$WORK/config"'

for mode in 640 604; do
    chmod "$mode" "$CONFIG"
    run ENVTOKEN
    check "file with mode $mode: refused, nothing sent" '[[ ! -e "$WORK/args" ]]'
done
check "refusal is logged" 'grep -q "mode 600" "$WORK/home/.claude/notifier.log"'

exit "$FAILED"
