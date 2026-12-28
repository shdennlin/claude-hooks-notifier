# Claude Code Telegram Notification Hooks

Enhanced Claude Code notification system that sends different Telegram messages based on notification type and context.

## Features

- **🔐 Tool Approval**: Alerts when Claude requests permission to use tools
- **🙋 Agent Needs Input**: Alerts when a background agent is waiting on you
- **📝 Input Requested**: Alerts when an MCP server asks you to fill in a form or open a URL
- **⚠️ Task Failed**: Alerts when a turn ends on an API error (Claude Code fires `StopFailure`, not `Stop`, for these)
- **✅ Task Completed**: Completion notification with Claude's reply (expandable in Telegram) and session duration
- **🏁 Session End**: Final notification when session closes, with total duration
- **💻 macOS Desktop Notifications**: Native notifications alongside Telegram alerts (macOS only)
- **🏷️ Project + Session Name**: Every notification shows the project folder and the session name, so parallel sessions are easy to tell apart. New sessions on a feature branch are auto-named after the branch

## Setup (Plugin — Recommended)

1. Create a Telegram bot with [@BotFather](https://t.me/botfather) (`/newbot`), send your bot any message, then get your chat ID from `https://api.telegram.org/bot<TOKEN>/getUpdates`.
2. Install the plugin:

```
/plugin marketplace add shdennlin/claude-hooks-notifier
/plugin install session-notifier@shdennlin-notifier
```

   For a local checkout, use the path instead: `/plugin marketplace add /path/to/claude-notification-handler`.
3. Claude Code prompts for the bot token (stored in your system keychain), chat ID, and the on/off toggles. No settings files to edit.

Change options later in `/config`, or run `/plugin configure session-notifier`.

To try it without installing: `claude --plugin-dir .`, then `/plugin configure session-notifier`.

### Bot token in a file

The token can also live in a file only you can read. When the file exists, it is used instead of the plugin option and `TELEGRAM_BOT_TOKEN`; the chat ID still comes from the option or `TELEGRAM_CHAT_ID`. This asks for the token without showing it (bash and zsh):

```bash
mkdir -p ~/.config/claude-notifier
printf 'Bot token: '; read -rs T; echo
(umask 077; printf 'url = "https://api.telegram.org/bot%s/sendMessage"\n' "$T" > ~/.config/claude-notifier/telegram.curl)
chmod 600 ~/.config/claude-notifier/telegram.curl; unset T
```

A file that group or others can access is refused, and the reason is written to the notifier log. Set `CLAUDE_NOTIFY_TELEGRAM_CONFIG` to use another path. The token never appears in curl's arguments, with or without the file.

### Upgrading from manual hooks

Remove the old `claude-notification-handler.sh` entries from `~/.claude/settings.json` (or `.claude/settings.json`), otherwise every event notifies twice. Existing `TELEGRAM_BOT_TOKEN` / `CLAUDE_NOTIFY_*` environment variables still work as a fallback; plugin options take precedence.

## Setup (Manual Hooks)

Use this if you don't want a plugin.

```bash
export TELEGRAM_BOT_TOKEN="your_bot_token_here"
export TELEGRAM_CHAT_ID="your_chat_id_here"
```

Add them to your shell profile to persist, then copy the `hooks` block from `hooks.json.example` into `~/.claude/settings.json` (global), `.claude/settings.json` (project), or `.claude/settings.local.json` (personal), using the absolute path to `scripts/claude-notification-handler.sh` and `chmod +x scripts/*.sh`.

## Testing

Test the notification system without waiting for actual Claude Code events:

```bash
# Run the test suite (automatically creates test environment)
./scripts/test-notifications.sh
```

You should receive 7 Telegram notifications: one for each of the six event types below, plus one generic notification.

The desktop path has its own offline tests. They run the handler against stubs only (no real notifier, no Telegram), so nothing pops up:

```bash
./scripts/test-desktop-notifications.sh
```

## Notification Types

| Event | Emoji | Trigger | Information Included |
|-------|-------|---------|---------------------|
| Tool Approval | 🔐 | Permission request | Project name, approval details |
| Agent Needs Input | 🙋 | Background agent waiting | Project name, agent message |
| Input Requested | 📝 | MCP elicitation (`elicitation_dialog`, `elicitation_url_dialog`) | Project name, request message |
| Task Failed | ⚠️ | Turn ended on an API error (`StopFailure`) | Project name, error |
| Task Complete | ✅ | Main task done | Project name, duration, expandable reply |
| Session End | 🏁 | Session closes | Project name, total duration |

### Message Format

Telegram:

```
<b>my-project</b> · <i>fix-auth-flow</i>
✅ Task Complete
⏱ 12m 40s
<blockquote expandable>Fixed the token refresh race in auth middleware
...full reply...</blockquote>
```

Desktop: the project is the title, the session name is the subtitle. Inside [Herdr](#herdr) the tab title is the title and the project the subtitle.

In Telegram, Claude's full final message (`last_assistant_message`) appears in a collapsed blockquote: the first few lines show, and you tap it to expand the rest. Inline-code backticks and `**` are stripped, and the text is capped at 3500 characters to stay under Telegram's message limit. The desktop notification shows only the first non-empty line, capped at 120 characters. The duration line appears only when the handler saw this session's SessionStart.

The session name is resolved in this order (omitted if none is found):

1. `session_title` from the hook input (SessionStart only — set via `--name`, `/rename`, or a hook's `sessionTitle`)
2. The latest `/rename` title in the session transcript (`custom-title` entry)
3. Claude's auto-generated title in the transcript (`ai-title` entry)

**Auto-naming**: on `SessionStart` with `source: startup`, when no title is set yet, the handler names the session after the current git branch (same effect as `/rename`). It skips `main`, `master`, detached HEAD and non-git folders, so Claude's own auto-generated title can take over there.

`SessionStart` sends no notification. The hook stays registered because it records the session's start time (the duration shown on Task Complete and Session Ended) and applies the auto-naming above.

Steps 2–3 read the transcript JSONL at `transcript_path`, an internal format that may change between Claude Code versions, and require `jq`. The project name is the basename of the hook's `cwd`.

## Improvements

This notification system includes several reliability and security enhancements:

- **Robust JSON Parsing**: Uses `jq` when available, with fallback to grep/sed
- **Safe Encoding**: HTML-escapes dynamic text and lets `curl --data-urlencode` handle UTF-8 (Chinese/emoji session names work)
- **Error Handling**: 3-attempt retry logic with 10-second timeout for network resilience
- **Duration Validation**: Sanity checks prevent invalid duration calculations (>24h)
- **Graceful Failures**: Never blocks Claude Code even if notifications fail
- **Unified Handler**: All hook types use the same well-tested script
- **macOS Desktop Notifications**: Native system notifications with platform detection and graceful fallback

## Customization

### Modify Notification Messages

Edit `scripts/claude-notification-handler.sh` to customize:

- Emoji icons
- Message format
- Included information
- Pattern matching for notification types

### Add New Notification Types

1. Add new case in `claude-notification-handler.sh`
2. Add corresponding hook event via `/hooks` command or settings file
3. Test with `test-notifications.sh`

### Disable Specific Notifications

Edit your Claude Code settings file and remove unwanted hook events:

```json
{
  "hooks": {
    "SessionStart": [...],
    // "StopFailure": [...],  // Remove or comment out to disable
    "Stop": [...]
  }
}
```

Or use `/hooks` command and delete specific hooks interactively.

## Troubleshooting

### No Notifications Received

1. **Check that the settings exist** (without printing the token):
   ```bash
   ls -l ~/.config/claude-notifier/telegram.curl   # -rw-------, if you use the file
   echo "${TELEGRAM_BOT_TOKEN:+token is set}"
   echo $TELEGRAM_CHAT_ID
   ```

2. **Verify the bot token** (with the file):
   ```bash
   sed 's/sendMessage/getMe/' ~/.config/claude-notifier/telegram.curl | curl --config -
   ```

3. **Test manually** (with the file):
   ```bash
   curl -X POST --config ~/.config/claude-notifier/telegram.curl \
     -d "chat_id=$TELEGRAM_CHAT_ID" \
     -d "text=Test message"
   ```

4. **Check script permissions:**
   ```bash
   ls -la scripts/claude-notification-handler.sh
   # Should show: -rwxr-xr-x (executable)
   ```

### Desktop Notification Does Not Appear

Desktop delivery problems are never silent: the handler writes them to stderr and to `notifier.log` (last 200 lines), in the plugin's data directory (`$CLAUDE_PLUGIN_DATA`, normally `~/.claude/plugins/data/session-notifier-shdennlin-notifier/`; `~/.claude/` when the script runs outside the plugin). No `notifier.log` means nothing has failed yet.

- `terminal-notifier failed: ... Notifications are not allowed for this application`: macOS has not allowed it to post notifications. Open **System Settings > Notifications > terminal-notifier** and allow them. Meanwhile the handler falls back to `osascript`, which works but has no click-to-activate.
- `osascript notification failed: ...`: macOS refused that too; check the same pane and any Focus mode.
- `no desktop notifier available`: macOS, but neither `terminal-notifier` nor `osascript` was found on the hook's `PATH`.
- Off macOS the desktop channel is skipped silently (Telegram is unaffected).

### Script Errors

Run the handler directly to see error messages:

```bash
echo '{"hook_event_name":"Stop"}' | ./scripts/claude-notification-handler.sh
```

### Hook Not Triggering

1. Verify hooks configuration location:
   - Run `/hooks` to check active hooks
   - Check `~/.claude/settings.json` for global hooks
   - Check `.claude/settings.json` for project hooks
2. Ensure script has executable permissions: `chmod +x scripts/claude-notification-handler.sh`
3. Verify script path is correct (use absolute paths for global config)
4. Check Claude Code output for hook errors
5. Restart Claude Code after configuration changes

## Advanced Usage

### Multiple Projects with Shared Scripts

1. Create shared script location:
```bash
mkdir -p ~/claude-hooks/scripts
cp scripts/claude-notification-handler.sh ~/claude-hooks/scripts/
chmod +x ~/claude-hooks/scripts/claude-notification-handler.sh
```

2. Configure global hooks with absolute path in `~/.claude/settings.json`:
```json
{
  "hooks": {
    "Notification": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "/Users/your-username/claude-hooks/scripts/claude-notification-handler.sh"
          }
        ]
      }
    ]
  }
}
```

3. Set environment variables in your shell profile (`~/.bashrc`, `~/.zshrc`):
```bash
export TELEGRAM_BOT_TOKEN="your_bot_token"
export TELEGRAM_CHAT_ID="your_chat_id"
```

### Desktop Notifications

macOS desktop notifications are **built-in and enabled by default**. They work alongside Telegram notifications and use `terminal-notifier` for enhanced functionality.

**Features:**
- **Click-to-activate:** Click any notification to bring Terminal to the front
- Automatic platform detection (macOS only)
- Event-specific messages with appropriate details
- Sound alerts for important events (Tool Approval, Task Complete, etc.)
- Graceful fallback to basic `osascript` if `terminal-notifier` not installed
- Never blocks hook execution on failure

#### Installing terminal-notifier (Recommended)

For clickable notifications that activate your terminal when clicked:

```bash
brew install terminal-notifier
```

**Benefits:**
- Click notifications to jump back to your terminal
- **Automatic terminal detection** - supports all major terminals via `$TERM_PROGRAM` with frontmost app fallback
- No additional configuration needed
- Works with all notification types
- Falls back to basic notifications if not installed

**Supported Terminals:**
- Terminal.app (default fallback)
- iTerm2
- Ghostty
- Alacritty
- kitty
- WezTerm
- Warp
- Hyper
- Tabby
- Rio
- VS Code integrated terminal
- Any other terminal (auto-detected via frontmost app fallback)

**Note:** Due to macOS terminal limitations, notifications bring the terminal app to the front but cannot navigate to a specific tab. You'll need to manually locate the correct tab after clicking. [Herdr](#herdr) is the exception.

**Permission:** the first time, macOS must allow `terminal-notifier` to post notifications (**System Settings > Notifications**). If it has not, see [Desktop Notification Does Not Appear](#desktop-notification-does-not-appear).

#### Herdr

Inside a [Herdr](https://herdr.dev) terminal the desktop notification is more specific. It applies only when `HC_TERMINAL_ID` is set (Herdr sets it) **and** `herdr-app` is on the hook's `PATH`; with no Herdr, or on a machine with no Herdr app, nothing here changes.

- **Title:** the terminal title Herdr shows in its tab bar, read with `hc get $HC_TERMINAL_ID` (needs `hc` and `jq`). The project folder moves to the subtitle. Herdr's own notification shows the space name and the tab number.
- **Click:** brings Herdr to the front (it reports `TERM_PROGRAM=ghostty`, so that variable is not used) and selects that terminal's space and tab with `herdr-app do space.select` / `tab.select`. If the ids cannot be read, the click only activates Herdr.

The plugin does not touch Herdr's built-in "finished" toast; that one comes from Herdr itself and can appear alongside this notification.

**Disabling Notifications:**

Use environment variables to toggle each notification channel:

```bash
# Disable desktop notifications only
export CLAUDE_NOTIFY_DESKTOP="false"

# Disable Telegram notifications only
export CLAUDE_NOTIFY_TELEGRAM="false"

# Disable all notifications
export CLAUDE_NOTIFY_DESKTOP="false"
export CLAUDE_NOTIFY_TELEGRAM="false"
```

Both default to `true` (enabled). Add to your shell profile to persist.

All toggles:

| Variable | Default | Effect when `false` |
|----------|---------|---------------------|
| `CLAUDE_NOTIFY_TELEGRAM` | `true` | No Telegram messages |
| `CLAUDE_NOTIFY_DESKTOP` | `true` | No macOS desktop notifications |
| `CLAUDE_NOTIFY_AUTO_TITLE` | `true` | Don't name new sessions after the git branch |
| `CLAUDE_NOTIFY_MESSAGE_PREVIEW` | `true` | Don't include Claude's reply (expandable full text in Telegram, first line on desktop). Note: when on, Claude's final reply is sent to Telegram |

### Log Notifications to File

Add logging to the handler:

```bash
# In claude-notification-handler.sh, add:
echo "$(date): $HOOK_EVENT - $TITLE" >> ~/.claude/notifications.log
```

## Resources

- [Claude Code Hooks Documentation](https://docs.claude.com/en/docs/claude-code/hooks)
- [Telegram Bot API](https://core.telegram.org/bots/api)
- [Claude Code GitHub](https://github.com/anthropics/claude-code)

## License

MIT - Feel free to modify and distribute
