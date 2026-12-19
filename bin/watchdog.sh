#!/usr/bin/env bash
# "The assistant is not responding" watchdog. Called from start.sh every 5 minutes.
# Messages the owner directly through the Bot API (once per incident) when:
#   a) send-prompt.sh typed a prompt more than WATCHDOG_STALE_MINUTES ago and the
#      session transcript has not changed since;
#   b) the terminal shows a Claude login/authentication error.
# It never presses keys and never restarts anything.

# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
mkdir -p "$LOG_DIR"

sent_file="$LOG_DIR/.last-prompt-sent"
alerted_file="$LOG_DIR/.watchdog-alerted"
transcript="$(transcript_file || true)"

reason=""
pane="$(pane_tail 15)"
if printf '%s\n' "$pane" | grep -qiE 'please run /login|not logged in|oauth token (has )?expired|authentication_error|invalid api key|API Error: 401'; then
  reason="$(msg auth)"
elif [ -f "$sent_file" ] && [ -n "$transcript" ] && [ -f "$transcript" ]; then
  now="$(date +%s)"
  sent="$(mtime "$sent_file")"
  last="$(mtime "$transcript")"
  if [ $((now - sent)) -gt $((WATCHDOG_STALE_MINUTES * 60)) ] && [ "$last" -lt "$sent" ]; then
    reason="$(msg stale $(( (now - sent) / 60 )))"
  fi
fi

if [ -z "$reason" ]; then
  rm -f "$alerted_file"
  exit 0
fi
[ -f "$alerted_file" ] && exit 0

text="$(msg stuck "$reason")
$(msg screen)
$(printf '%s\n' "$pane" | tail -n 8)"
if notify_owner "$text"; then
  touch "$alerted_file"
  log "watchdog alert: $reason"
fi
