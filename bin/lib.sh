#!/usr/bin/env bash
# Shared helpers for the assistant scripts. Source it, do not run it.
# Compatible with bash 3.2 (the one macOS ships).
# shellcheck shell=bash

ASSISTANT_ROOT="${ASSISTANT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
CONFIG_FILE="${HENRY_CONFIG:-$ASSISTANT_ROOT/config.env}"

# launchd and systemd start jobs with a minimal PATH.
export PATH="$HOME/.local/bin:$HOME/.npm-global/bin:$HOME/.bun/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
export LANG="${LANG:-en_US.UTF-8}"

load_config() {
  # shellcheck disable=SC1090
  [ -f "$CONFIG_FILE" ] && . "$CONFIG_FILE"

  : "${ASSISTANT_NAME:=Henry}"
  : "${ASSISTANT_SLUG:=henry}"
  : "${ASSISTANT_DIR:=$ASSISTANT_ROOT}"
  : "${PROJECTS_DIR:=$(dirname "$ASSISTANT_DIR")}"
  : "${ASSISTANT_LANG:=en}"
  : "${OWNER_TIMEZONE:=}"
  : "${TMUX_SESSION:=$ASSISTANT_SLUG}"
  : "${LABEL_PREFIX:=local.$ASSISTANT_SLUG}"

  : "${TELEGRAM_PLUGIN:=telegram@claude-plugins-official}"
  : "${TELEGRAM_STATE_DIR:=$HOME/.claude/channels/telegram}"
  : "${TELEGRAM_CHAT_ID:=}"

  : "${PERMISSION_MODE:=bypassPermissions}"
  : "${ENABLE_REMOTE_CONTROL:=0}"
  : "${ENABLE_CHROME:=0}"
  : "${EXTRA_CLAUDE_FLAGS:=}"
  : "${MCP_TIMEOUT:=90000}"
  : "${KEEP_AWAKE:=1}"
  : "${RESTART_DELAY:=10}"

  : "${ENABLE_SWEEP:=1}"
  : "${SWEEP_DAY_FROM:=1}"
  : "${SWEEP_DAY_TO:=5}"
  : "${SWEEP_HOUR_FROM:=9}"
  : "${SWEEP_HOUR_TO:=21}"
  : "${SWEEP_MINUTE:=7}"
  : "${ENABLE_BRIEF:=1}"
  : "${BRIEF_HOUR:=9}"
  : "${BRIEF_MINUTE:=0}"
  : "${ENABLE_EVENING:=1}"
  : "${EVENING_HOUR:=20}"
  : "${EVENING_MINUTE:=0}"

  : "${ENABLE_STT:=1}"
  : "${STT_MODEL:=}"
  : "${THINKING_FOOTER:=1}"

  : "${WATCHDOG_STALE_MINUTES:=20}"
  : "${PROMPT_REGEX:=^❯}"
  : "${POLLER_PATTERN:=bun server.ts}"

  # shellcheck disable=SC2034  # used by the scripts that source this file
  LOG_DIR="$ASSISTANT_DIR/logs"
  SESSION_ID_FILE="$ASSISTANT_DIR/.session-id"
  export MCP_TIMEOUT
}
load_config

log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }

have() { command -v "$1" >/dev/null 2>&1; }

# Modification time in epoch seconds (BSD stat on macOS, GNU stat on Linux).
mtime() { stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" 2>/dev/null; }

# Claude Code keeps transcripts in ~/.claude/projects/<cwd with non-alphanumerics as '-'>/.
project_state_dir() {
  printf '%s/.claude/projects/%s\n' "$HOME" "$(printf '%s' "$ASSISTANT_DIR" | sed 's/[^A-Za-z0-9]/-/g')"
}

transcript_file() {
  local sid
  sid="$(cat "$SESSION_ID_FILE" 2>/dev/null)" || return 1
  [ -n "$sid" ] || return 1
  printf '%s/%s.jsonl\n' "$(project_state_dir)" "$sid"
}

session_exists() { tmux has-session -t "$TMUX_SESSION" 2>/dev/null; }

# Last N non-empty lines of the assistant's terminal.
pane_tail() {
  tmux capture-pane -p -t "$TMUX_SESSION" 2>/dev/null | grep -v '^[[:space:]]*$' | tail -n "${1:-12}"
}

# True when the pane shows the normal input prompt, i.e. no dialog is open
# and it is safe to type. Never send keys when this is false.
pane_ready() {
  tmux capture-pane -p -t "$TMUX_SESSION" 2>/dev/null | tail -n 6 | grep -q -- "$PROMPT_REGEX"
}

tg_token() {
  if [ -n "${TELEGRAM_BOT_TOKEN:-}" ]; then
    printf '%s\n' "$TELEGRAM_BOT_TOKEN"
  else
    sed -n 's/^TELEGRAM_BOT_TOKEN=//p' "$TELEGRAM_STATE_DIR/.env" 2>/dev/null | head -n 1 | tr -d "\"'"
  fi
}

# Owner chat: TELEGRAM_CHAT_ID from config, else the first allowlisted user of the plugin.
tg_chat() {
  if [ -n "$TELEGRAM_CHAT_ID" ]; then
    printf '%s\n' "$TELEGRAM_CHAT_ID"
  else
    python3 -c 'import json,sys
try:
    print(json.load(open(sys.argv[1]))["allowFrom"][0])
except Exception:
    pass' "$TELEGRAM_STATE_DIR/access.json" 2>/dev/null
  fi
}

# Message the owner directly through the Bot API. Works when the assistant
# itself is stuck. The token goes to curl on stdin, so it is not visible in `ps`.
notify_owner() {
  local token chat
  token="$(tg_token)"
  chat="$(tg_chat)"
  if [ -z "$token" ] || [ -z "$chat" ]; then
    log "notify: Telegram token or chat id is not available"
    return 1
  fi
  printf 'url = "https://api.telegram.org/bot%s/sendMessage"\n' "$token" |
    curl -fsS -m 20 -K - --data-urlencode "chat_id=$chat" --data-urlencode "text=$1" >/dev/null
}

# Localised strings for alerts and typed prompts: msg KEY [ARG]
msg() {
  local key="$1" arg="${2:-}"
  case "$ASSISTANT_LANG:$key" in
    ru:poller) printf '⚠️ %s не слушает Telegram уже 5+ минут (скорее всего ждёт ввода в терминале). Нужно: tmux attach -t %s' "$ASSISTANT_NAME" "$TMUX_SESSION" ;;
    *:poller) printf '⚠️ %s has not been listening to Telegram for 5+ minutes (probably waiting for input in the terminal). Run: tmux attach -t %s' "$ASSISTANT_NAME" "$TMUX_SESSION" ;;
    ru:stuck) printf '⚠️ %s не отвечает: %s. Посмотри: tmux attach -t %s (скорее всего нужен /login или висит окно).' "$ASSISTANT_NAME" "$arg" "$TMUX_SESSION" ;;
    *:stuck) printf '⚠️ %s is not responding: %s. Check: tmux attach -t %s (most likely /login is needed or a dialog is open).' "$ASSISTANT_NAME" "$arg" "$TMUX_SESSION" ;;
    ru:auth) printf 'на экране ошибка входа Claude' ;;
    *:auth) printf 'the terminal shows a Claude login error' ;;
    ru:stale) printf 'промпт отправлен %s мин назад, ответа нет' "$arg" ;;
    *:stale) printf 'a scheduled prompt was sent %s min ago and got no reaction' "$arg" ;;
    ru:screen) printf 'Экран:' ;;
    *:screen) printf 'Screen:' ;;
    ru:sweep) printf 'Почасовой обход: прочитай %s/prompts/sweep-prompt.md и выполни.' "$ASSISTANT_DIR" ;;
    *:sweep) printf 'Hourly sweep: read %s/prompts/sweep-prompt.md and do what it says.' "$ASSISTANT_DIR" ;;
    ru:brief) printf 'Утренний бриф: прочитай %s/prompts/brief-prompt.md и выполни.' "$ASSISTANT_DIR" ;;
    *:brief) printf 'Morning brief: read %s/prompts/brief-prompt.md and do what it says.' "$ASSISTANT_DIR" ;;
    ru:evening) printf 'Вечерний обход: прочитай %s/prompts/evening-prompt.md и выполни.' "$ASSISTANT_DIR" ;;
    *:evening) printf 'Evening recap: read %s/prompts/evening-prompt.md and do what it says.' "$ASSISTANT_DIR" ;;
    ru:stopped) printf '%s остановился, перезапуск через %s сек (Ctrl-C чтобы выйти)' "$ASSISTANT_NAME" "$arg" ;;
    *:stopped) printf '%s stopped, restarting in %s s (Ctrl-C to quit)' "$ASSISTANT_NAME" "$arg" ;;
  esac
}
