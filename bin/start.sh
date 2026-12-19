#!/usr/bin/env bash
# Starts the assistant in a tmux session if it is not running yet.
# Run by launchd/systemd at login and every 5 minutes, so it doubles as a health check:
#   - session missing            -> start it
#   - session up, poller missing -> alert the owner through the Bot API (once per incident)
#   - then run watchdog.sh       -> stale prompt / login error alerts
# Look at the assistant: tmux attach -t <session>   (detach: Ctrl-b d)
#
# The Telegram plugin should be DISABLED in your user settings and is enabled only for
# this session through bin/settings.json. A bot token allows one getUpdates poller, so any
# other Claude Code session that loads the plugin (desktop app, `claude --bg` workers)
# would steal the assistant's messages.

# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
mkdir -p "$LOG_DIR"

for tool in tmux claude; do
  have "$tool" || { log "start: '$tool' not found in PATH"; exit 1; }
done

if [ -z "$(tg_token)" ]; then
  log "start: no Telegram bot token in $TELEGRAM_STATE_DIR/.env yet. Configure the plugin first (see README, Quickstart)."
  exit 0
fi

if session_exists; then
  # Alive but deaf: the session runs, the channel server does not. Usually an interactive
  # dialog is open in the terminal and the MCP servers never started. Two misses in a row
  # (>= 5 min) -> tell the owner. We never press keys ourselves.
  miss_file="$LOG_DIR/.poller-miss"
  if pgrep -f "$POLLER_PATTERN" >/dev/null; then
    rm -f "$miss_file" "$miss_file.alerted"
  else
    misses=$(( $(cat "$miss_file" 2>/dev/null || echo 0) + 1 ))
    echo "$misses" > "$miss_file"
    if [ "$misses" -ge 2 ] && [ ! -f "$miss_file.alerted" ]; then
      text="$(msg poller)
$(msg screen)
$(pane_tail 12)"
      if notify_owner "$text"; then
        touch "$miss_file.alerted"
        log "alert sent: poller missing"
      fi
    fi
  fi
  bash "$ASSISTANT_DIR/bin/watchdog.sh"
  exit 0
fi

# The assistant keeps one fixed session id, so a restart continues the same conversation.
# (`claude --continue` can pick up another conversation started in the same directory.)
if [ ! -s "$SESSION_ID_FILE" ]; then
  if have uuidgen; then
    uuidgen | tr '[:upper:]' '[:lower:]' > "$SESSION_ID_FILE"
  else
    python3 -c 'import uuid; print(uuid.uuid4())' > "$SESSION_ID_FILE"
  fi
fi

tmux new-session -d -s "$TMUX_SESSION" -c "$ASSISTANT_DIR" "bash '$ASSISTANT_DIR/bin/loop.sh'"

# macOS: keep the machine awake while the tmux server is alive.
if [ "$KEEP_AWAKE" = "1" ] && have caffeinate; then
  tmux_pid="$(tmux display-message -p -t "$TMUX_SESSION" '#{pid}')"
  if ! pgrep -f "caffeinate -ims -w $tmux_pid" >/dev/null; then
    nohup caffeinate -ims -w "$tmux_pid" >/dev/null 2>&1 &
  fi
fi

log "$ASSISTANT_NAME started. Look: tmux attach -t $TMUX_SESSION"
