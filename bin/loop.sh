#!/usr/bin/env bash
# Runs inside the tmux session: keeps `claude` alive, restarting it after a crash or exit.
# config.env is re-read on every iteration, so a changed flag applies at the next restart
# of claude (kill the claude process; no need to kill the tmux session).

# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
cd "$ASSISTANT_DIR" || exit 1

while true; do
  load_config
  sid="$(cat "$SESSION_ID_FILE")"

  flags=(--settings "$ASSISTANT_DIR/bin/settings.json"
         --channels "plugin:$TELEGRAM_PLUGIN"
         --permission-mode "$PERMISSION_MODE")
  [ "$ENABLE_REMOTE_CONTROL" = "1" ] && flags+=(--remote-control "$ASSISTANT_NAME")
  [ "$ENABLE_CHROME" = "1" ] && flags+=(--chrome)
  if [ -n "$EXTRA_CLAUDE_FLAGS" ]; then
    # shellcheck disable=SC2206  # intentional word splitting
    flags+=($EXTRA_CLAUDE_FLAGS)
  fi

  # Resume the assistant's own conversation; on the very first start create it.
  claude --resume "$sid" "${flags[@]}" 2>/dev/null || claude --session-id "$sid" "${flags[@]}"

  echo
  msg stopped "$RESTART_DELAY"
  echo
  sleep "$RESTART_DELAY"
done
