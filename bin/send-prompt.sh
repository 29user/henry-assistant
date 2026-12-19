#!/usr/bin/env bash
# Types a one-line prompt into the assistant's tmux session. The line only points at a
# prompt file in prompts/, so the real instructions stay editable without touching launchd.
#
# Usage: send-prompt.sh [sweep|brief|evening]      (default: sweep)
#
# Safety: keys are sent only when the pane shows the normal input prompt, so an open
# dialog (permission request, login, onboarding) never receives a stray Enter.

# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
mkdir -p "$LOG_DIR"

kind="${1:-sweep}"
case "$kind" in
  sweep|brief|evening) ;;
  *) log "send-prompt: unknown prompt '$kind'"; exit 1 ;;
esac

if [ ! -f "$ASSISTANT_DIR/prompts/$kind-prompt.md" ]; then
  log "send-prompt: $ASSISTANT_DIR/prompts/$kind-prompt.md is missing"
  exit 1
fi

if ! session_exists; then
  log "$kind: no tmux session '$TMUX_SESSION'"
  exit 0
fi

if ! pane_ready; then
  if [ "$kind" = "sweep" ]; then
    # The next sweep is an hour away; skipping one is fine.
    log "$kind skipped: no input prompt (busy or a dialog is open)"
    exit 0
  fi
  # brief/evening run once a day and must not be lost: retry for up to 20 minutes.
  tries=0
  until pane_ready; do
    tries=$((tries + 1))
    if [ "$tries" -gt 20 ]; then
      log "$kind skipped: busy for 20 min"
      exit 0
    fi
    sleep 60
  done
fi

tmux send-keys -t "$TMUX_SESSION" -l "$(msg "$kind")"
sleep 1
tmux send-keys -t "$TMUX_SESSION" Enter
touch "$LOG_DIR/.last-prompt-sent"
log "$kind sent"
