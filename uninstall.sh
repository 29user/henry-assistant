#!/usr/bin/env bash
# Removes the scheduled jobs and stops the assistant.
# Your data (CLAUDE.md, prompts, tracking files, logs, memory, Telegram plugin state) is kept.
#
# Usage: ./uninstall.sh [--dry-run] [--keep-session] [--purge] [--config FILE]
#   --dry-run       print what would be done, change nothing
#   --keep-session  do not kill the running tmux session
#   --purge         also remove the installed code: ASSISTANT_DIR/bin and ASSISTANT_DIR/.venv
#   --config F      use F instead of ./config.env

set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
DRY=0
KEEP_SESSION=0
PURGE=0
CONFIG=""

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --keep-session) KEEP_SESSION=1 ;;
    --purge) PURGE=1 ;;
    --config) CONFIG="${2:?--config needs a file}"; shift ;;
    -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1 (see --help)" >&2; exit 2 ;;
  esac
  shift
done

say() { printf '%s\n' "$*"; }
run() { if [ "$DRY" = 1 ]; then printf '[dry-run] %s\n' "$*"; else "$@"; fi; }

if [ -z "$CONFIG" ]; then
  CONFIG="$REPO/config.env"
  [ -f "$CONFIG" ] || CONFIG="$REPO/config.env.example"
fi
[ -f "$CONFIG" ] || { echo "ERROR: config file not found: $CONFIG" >&2; exit 1; }

ASSISTANT_ROOT="$REPO"
HENRY_CONFIG="$CONFIG"
# shellcheck source=bin/lib.sh
. "$REPO/bin/lib.sh"

[ "$ASSISTANT_DIR" != "$REPO" ] || { echo "ERROR: ASSISTANT_DIR is this checkout; refusing." >&2; exit 1; }
[ "$DRY" = 1 ] && say "DRY RUN: nothing will be changed."
say "Uninstalling $ASSISTANT_NAME ($ASSISTANT_DIR)"

case "$(uname -s)" in
  Darwin)
    domain="gui/$(id -u)"
    for name in assistant sweep brief evening; do
      label="$LABEL_PREFIX.$name"
      file="$HOME/Library/LaunchAgents/$label.plist"
      if [ -f "$file" ]; then
        if [ "$DRY" = 1 ]; then
          say "[dry-run] launchctl bootout $domain/$label"
        else
          launchctl bootout "$domain/$label" 2>/dev/null || launchctl unload "$file" 2>/dev/null || true
        fi
        run rm -f "$file"
        say "removed  $label"
      fi
    done
    ;;
  Linux)
    dir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
    for name in assistant sweep brief evening; do
      unit="$ASSISTANT_SLUG-$name"
      if [ -f "$dir/$unit.timer" ] || [ -f "$dir/$unit.service" ]; then
        if [ "$DRY" = 1 ]; then
          say "[dry-run] systemctl --user disable --now $unit.timer"
        else
          systemctl --user disable --now "$unit.timer" 2>/dev/null || true
        fi
        run rm -f "$dir/$unit.timer" "$dir/$unit.service"
        say "removed  $unit"
      fi
    done
    [ "$DRY" = 1 ] || systemctl --user daemon-reload 2>/dev/null || true
    ;;
esac

if [ "$KEEP_SESSION" = 1 ]; then
  say "kept     tmux session $TMUX_SESSION (--keep-session)"
elif have tmux && session_exists; then
  run tmux kill-session -t "$TMUX_SESSION"
  say "stopped  tmux session $TMUX_SESSION"
fi

if [ "$PURGE" = 1 ]; then
  for target in "$ASSISTANT_DIR/bin" "$ASSISTANT_DIR/.venv"; do
    if [ -d "$target" ]; then
      run rm -rf "$target"
      say "removed  $target"
    fi
  done
fi

cat <<EOF

Kept (remove by hand if you really want them gone):
  $ASSISTANT_DIR                       CLAUDE.md, prompts, tracking files, logs, config.env
  $(project_state_dir)   transcripts and memory
  $TELEGRAM_STATE_DIR                  bot token and allowlist
To stop the bot for good, revoke its token in @BotFather (/revoke).
EOF
[ "$DRY" = 1 ] && say "DRY RUN finished: nothing was changed."
exit 0
