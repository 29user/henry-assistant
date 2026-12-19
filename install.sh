#!/usr/bin/env bash
# Installs the assistant from this checkout into ASSISTANT_DIR and registers the
# scheduled jobs (launchd on macOS, systemd user units on Linux).
#
# Idempotent: run it again after `git pull` or after editing config.env.
#   - code in bin/ is updated (a changed file is backed up as *.bak.<timestamp>)
#   - your files (CLAUDE.md, prompts/, tracking files, memory notes) are never overwritten
#   - job definitions are regenerated from config.env
#
# Usage: ./install.sh [--dry-run] [--no-load] [--skip-stt] [--config FILE]
#   --dry-run    print what would be done, change nothing
#   --no-load    write job definitions but do not load them into launchd/systemd
#   --skip-stt   do not create the python venv / install whisper now
#   --config F   use F instead of ./config.env

set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
DRY=0
LOAD=1
SKIP_STT=0
CONFIG=""

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --no-load) LOAD=0 ;;
    --skip-stt) SKIP_STT=1 ;;
    --config) CONFIG="${2:?--config needs a file}"; shift ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1 (see --help)" >&2; exit 2 ;;
  esac
  shift
done

say()  { printf '%s\n' "$*"; }
step() { printf '\n== %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
# Run a command, or only print it in dry-run mode.
run()  { if [ "$DRY" = 1 ]; then printf '[dry-run] %s\n' "$*"; else "$@"; fi; }

[ "$DRY" = 1 ] && say "DRY RUN: nothing will be changed."

# --- 1. Configuration ---------------------------------------------------------
step "Configuration"
if [ -z "$CONFIG" ]; then
  CONFIG="$REPO/config.env"
  if [ ! -f "$CONFIG" ]; then
    if [ "$DRY" = 1 ]; then
      say "config.env not found: using the defaults from config.env.example"
      CONFIG="$REPO/config.env.example"
    else
      cp "$REPO/config.env.example" "$CONFIG"
      chmod 600 "$CONFIG"
      say "Created config.env from config.env.example with the defaults."
      say "Edit it and run ./install.sh again whenever you want to change something."
    fi
  fi
fi
[ -f "$CONFIG" ] || die "config file not found: $CONFIG"

ASSISTANT_ROOT="$REPO"
HENRY_CONFIG="$CONFIG"
# shellcheck source=bin/lib.sh
. "$REPO/bin/lib.sh"

[ "$ASSISTANT_DIR" != "$REPO" ] || die "ASSISTANT_DIR must not be this checkout. Set ASSISTANT_DIR in config.env."
case "$ASSISTANT_DIR" in /*) ;; *) die "ASSISTANT_DIR must be an absolute path (got: $ASSISTANT_DIR)" ;; esac
grep -Eq '^[a-z0-9][a-z0-9-]*$' <<<"$ASSISTANT_SLUG" || die "ASSISTANT_SLUG must match [a-z0-9-]+ (got: $ASSISTANT_SLUG)"
[ -d "$REPO/templates/$ASSISTANT_LANG" ] || die "ASSISTANT_LANG=$ASSISTANT_LANG: no templates/$ASSISTANT_LANG (only en ships)"
for v in SWEEP_DAY_FROM SWEEP_DAY_TO SWEEP_HOUR_FROM SWEEP_HOUR_TO SWEEP_MINUTE BRIEF_HOUR BRIEF_MINUTE EVENING_HOUR EVENING_MINUTE WATCHDOG_STALE_MINUTES RESTART_DELAY; do
  grep -Eq '^[0-9]+$' <<<"${!v}" || die "$v must be a number (got: ${!v})"
done
[ "$SWEEP_DAY_FROM" -ge 1 ] && [ "$SWEEP_DAY_TO" -le 7 ] && [ "$SWEEP_DAY_FROM" -le "$SWEEP_DAY_TO" ] || die "SWEEP_DAY_FROM..SWEEP_DAY_TO must be within 1..7"
[ "$SWEEP_HOUR_TO" -le 23 ] && [ "$SWEEP_HOUR_FROM" -le "$SWEEP_HOUR_TO" ] || die "SWEEP_HOUR_FROM..SWEEP_HOUR_TO must be within 0..23"

OS="${HENRY_OS:-$(uname -s)}"   # HENRY_OS: override for testing the other branch
TEMPLATES="$REPO/templates/$ASSISTANT_LANG"
MEMORY_DIR="$(project_state_dir)/memory"
STAMP="$(date +%Y%m%d-%H%M%S)"

say "config:        $CONFIG"
say "assistant:     $ASSISTANT_NAME (slug: $ASSISTANT_SLUG, language: $ASSISTANT_LANG)"
say "directory:     $ASSISTANT_DIR"
say "projects:      $PROJECTS_DIR"
say "memory:        $MEMORY_DIR"
say "session flags: --permission-mode $PERMISSION_MODE$([ "$ENABLE_REMOTE_CONTROL" = 1 ] && printf ' --remote-control')$([ "$ENABLE_CHROME" = 1 ] && printf ' --chrome') $EXTRA_CLAUDE_FLAGS"

# --- 2. Prerequisites ---------------------------------------------------------
step "Prerequisites"
missing=0
need() { # need TOOL "hint"
  if have "$1"; then say "ok       $1"; else say "MISSING  $1: $2"; missing=$((missing + 1)); fi
}
want() { # optional tool
  if have "$1"; then say "ok       $1"; else say "optional $1 not found: $2"; fi
}
need claude  "install Claude Code: https://claude.com/claude-code"
need tmux    "macOS: brew install tmux; Debian/Ubuntu: apt install tmux"
need python3 "needed by the watchdog and voice transcription"
need curl    "needed for watchdog alerts"
want bun     "the Telegram plugin runs on Bun: https://bun.sh (or: npm i -g bun)"
want gh      "GitHub CLI, used by the default sweep prompt"
if [ "$missing" -gt 0 ]; then
  if [ "$DRY" = 1 ]; then
    warn "$missing required tool(s) missing; a real install would stop here."
  else
    die "$missing required tool(s) missing. Install them and run ./install.sh again."
  fi
fi

# --- helpers: rendering -------------------------------------------------------
sed_escape() { printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'; }

# Lines starting with [[TAG]] are kept (marker removed) when the feature is on, dropped otherwise.
cond_expr() { # cond_expr TAG 0|1
  if [ "$2" = 1 ]; then
    printf 's/^\\[\\[%s\\]\\] \\{0,1\\}//' "$1"
  else
    printf '/^\\[\\[%s\\]\\]/d' "$1"
  fi
}

render() { # render SRC  -> stdout
  local tz_on=0
  [ -n "$OWNER_TIMEZONE" ] && tz_on=1
  sed \
    -e "$(cond_expr FOOTER "$THINKING_FOOTER")" \
    -e "$(cond_expr STT "$ENABLE_STT")" \
    -e "$(cond_expr CHROME "$ENABLE_CHROME")" \
    -e "$(cond_expr TZ "$tz_on")" \
    -e "s|{{ASSISTANT_NAME}}|$(sed_escape "$ASSISTANT_NAME")|g" \
    -e "s|{{ASSISTANT_SLUG}}|$(sed_escape "$ASSISTANT_SLUG")|g" \
    -e "s|{{ASSISTANT_DIR}}|$(sed_escape "$ASSISTANT_DIR")|g" \
    -e "s|{{PROJECTS_DIR}}|$(sed_escape "$PROJECTS_DIR")|g" \
    -e "s|{{OWNER_TIMEZONE}}|$(sed_escape "$OWNER_TIMEZONE")|g" \
    -e "s|{{TMUX_SESSION}}|$(sed_escape "$TMUX_SESSION")|g" \
    -e "s|{{LABEL_PREFIX}}|$(sed_escape "$LABEL_PREFIX")|g" \
    -e "s|{{PERMISSION_MODE}}|$(sed_escape "$PERMISSION_MODE")|g" \
    -e "s|{{TELEGRAM_PLUGIN}}|$(sed_escape "$TELEGRAM_PLUGIN")|g" \
    -e "s|{{TELEGRAM_STATE_DIR}}|$(sed_escape "$TELEGRAM_STATE_DIR")|g" \
    "$1"
}

# A file that belongs to the user: rendered once, never overwritten.
install_user_file() { # SRC DST
  local src="$1" dst="$2" out
  out="$(render "$src")"
  if grep -Eq '\{\{[A-Z_]+\}\}|^\[\[[A-Z]+\]\]' <<<"$out"; then
    die "template $src has an unknown placeholder"
  fi
  if [ -e "$dst" ]; then
    say "keep     $dst (exists)"
  elif [ "$DRY" = 1 ]; then
    say "[dry-run] write $dst ($(printf '%s\n' "$out" | wc -l | tr -d ' ') lines from ${src#"$REPO"/})"
  else
    mkdir -p "$(dirname "$dst")"
    printf '%s\n' "$out" > "$dst"
    say "write    $dst"
  fi
}

# Code or generated config: always brought up to date, the old version is backed up.
install_managed() { # DST MODE  (content on stdin)
  local dst="$1" mode="$2" tmp
  tmp="$(mktemp)"
  cat > "$tmp"
  if [ -f "$dst" ] && cmp -s "$tmp" "$dst"; then
    say "same     $dst"
  elif [ "$DRY" = 1 ]; then
    if [ -f "$dst" ]; then say "[dry-run] update $dst (backup: $dst.bak.$STAMP)"; else say "[dry-run] write $dst"; fi
  else
    mkdir -p "$(dirname "$dst")"
    if [ -f "$dst" ]; then
      cp -p "$dst" "$dst.bak.$STAMP"
      say "update   $dst (backup: $dst.bak.$STAMP)"
    else
      say "write    $dst"
    fi
    cp "$tmp" "$dst"
    chmod "$mode" "$dst"
  fi
  rm -f "$tmp"
}

# --- 3. Files -----------------------------------------------------------------
step "Assistant directory"
run mkdir -p "$ASSISTANT_DIR/bin" "$ASSISTANT_DIR/prompts" "$ASSISTANT_DIR/logs" "$ASSISTANT_DIR/work"

for f in lib.sh start.sh loop.sh send-prompt.sh watchdog.sh notify.sh stt.py telegraph.py; do
  install_managed "$ASSISTANT_DIR/bin/$f" 755 < "$REPO/bin/$f"
done
printf '{ "enabledPlugins": { "%s": true } }\n' "$TELEGRAM_PLUGIN" | install_managed "$ASSISTANT_DIR/bin/settings.json" 644

# config.env travels with the assistant: the scripts read it at run time.
if [ "$CONFIG" != "$ASSISTANT_DIR/config.env" ]; then
  install_managed "$ASSISTANT_DIR/config.env" 600 < "$CONFIG"
fi

install_user_file "$TEMPLATES/CLAUDE.md.tmpl" "$ASSISTANT_DIR/CLAUDE.md"
for p in sweep brief evening; do
  install_user_file "$TEMPLATES/prompts/$p-prompt.md" "$ASSISTANT_DIR/prompts/$p-prompt.md"
done
for t in standing-jobs promises proactive-log; do
  install_user_file "$TEMPLATES/$t.md" "$ASSISTANT_DIR/$t.md"
done
# The assistant directory holds state and secrets; keep it out of any parent git repo.
if [ -e "$ASSISTANT_DIR/.gitignore" ]; then
  say "keep     $ASSISTANT_DIR/.gitignore (exists)"
else
  printf '*\n' | install_managed "$ASSISTANT_DIR/.gitignore" 644
fi

step "Memory starter notes"
for note in "$REPO"/templates/memory/*.md; do
  name="$(basename "$note")"
  [ "$name" = "MEMORY.md" ] && continue
  [ "$name" = "thinking-time-footer.md" ] && [ "$THINKING_FOOTER" != 1 ] && continue
  install_user_file "$note" "$MEMORY_DIR/$name"
done
if [ -e "$MEMORY_DIR/MEMORY.md" ]; then
  say "keep     $MEMORY_DIR/MEMORY.md (exists)"
elif [ "$DRY" = 1 ]; then
  say "[dry-run] write $MEMORY_DIR/MEMORY.md"
else
  mkdir -p "$MEMORY_DIR"
  cp "$REPO/templates/memory/MEMORY.md" "$MEMORY_DIR/MEMORY.md"
  if [ "$THINKING_FOOTER" = 1 ]; then
    printf '%s\n' '- [Thinking-time footer](thinking-time-footer.md) — every Telegram reply ends with the time it took, honestly measured' >> "$MEMORY_DIR/MEMORY.md"
  fi
  say "write    $MEMORY_DIR/MEMORY.md"
fi

# --- 4. Voice transcription ---------------------------------------------------
step "Voice transcription"
if [ "$ENABLE_STT" != 1 ]; then
  say "disabled (ENABLE_STT=0)"
elif [ "$SKIP_STT" = 1 ]; then
  say "skipped (--skip-stt). Run ./install.sh again without it to set up the venv."
else
  venv="$ASSISTANT_DIR/.venv"
  if [ "$OS" = "Darwin" ] && [ "$(uname -m)" = "arm64" ]; then
    stt_pkg="mlx-whisper"; stt_mod="mlx_whisper"
  else
    stt_pkg="faster-whisper"; stt_mod="faster_whisper"
  fi
  if [ -x "$venv/bin/python" ] && "$venv/bin/python" -c "import $stt_mod" 2>/dev/null; then
    say "ok       $stt_pkg is installed in $venv"
  elif [ "$DRY" = 1 ]; then
    say "[dry-run] python3 -m venv $venv"
    say "[dry-run] $venv/bin/pip install $stt_pkg"
  else
    [ -x "$venv/bin/python" ] || python3 -m venv "$venv"
    if "$venv/bin/pip" install --quiet --upgrade pip && "$venv/bin/pip" install --quiet "$stt_pkg"; then
      say "ok       installed $stt_pkg into $venv (the model downloads on first use)"
    else
      warn "could not install $stt_pkg. Voice messages will not be transcribed. Fix python/pip and run ./install.sh again, or set ENABLE_STT=0."
    fi
  fi
fi

# --- 5. Scheduled jobs --------------------------------------------------------
xml_escape() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

plist() { # plist LABEL LOGFILE SCHEDULE_XML ARG...
  local label="$1" logfile="$2" schedule="$3" a
  shift 3
  printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
    '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
    '<plist version="1.0">' '<dict>'
  printf '  <key>Label</key><string>%s</string>\n' "$(xml_escape "$label")"
  printf '  <key>ProgramArguments</key>\n  <array>\n'
  for a in "$@"; do printf '    <string>%s</string>\n' "$(xml_escape "$a")"; done
  printf '  </array>\n'
  printf '%s\n' "$schedule"
  printf '  <key>StandardOutPath</key><string>%s</string>\n' "$(xml_escape "$logfile")"
  printf '  <key>StandardErrorPath</key><string>%s</string>\n' "$(xml_escape "$logfile")"
  printf '%s\n' '</dict>' '</plist>'
}

calendar_daily() { # HOUR MINUTE
  printf '  <key>StartCalendarInterval</key>\n  <dict><key>Hour</key><integer>%d</integer><key>Minute</key><integer>%d</integer></dict>' "$1" "$2"
}

calendar_sweep() {
  local d h
  printf '  <key>StartCalendarInterval</key>\n  <array>\n'
  d="$SWEEP_DAY_FROM"
  while [ "$d" -le "$SWEEP_DAY_TO" ]; do
    h="$SWEEP_HOUR_FROM"
    while [ "$h" -le "$SWEEP_HOUR_TO" ]; do
      printf '    <dict><key>Weekday</key><integer>%d</integer><key>Hour</key><integer>%d</integer><key>Minute</key><integer>%d</integer></dict>\n' "$d" "$h" "$SWEEP_MINUTE"
      h=$((h + 1))
    done
    d=$((d + 1))
  done
  printf '  </array>'
}

launchd_job() { # NAME ENABLED LOGFILE SCHEDULE_XML ARG...
  local name="$1" enabled="$2" logfile="$3" schedule="$4" label file domain
  shift 4
  label="$LABEL_PREFIX.$name"
  file="$HOME/Library/LaunchAgents/$label.plist"
  domain="gui/$(id -u)"
  if [ "$enabled" != 1 ]; then
    if [ -f "$file" ]; then
      [ "$LOAD" = 1 ] && run launchctl bootout "$domain/$label" 2>/dev/null || true
      run rm -f "$file"
      say "removed  $label (disabled in config)"
    else
      say "off      $label (disabled in config)"
    fi
    return 0
  fi
  plist "$label" "$logfile" "$schedule" "$@" | install_managed "$file" 644
  if [ "$LOAD" = 1 ]; then
    if [ "$DRY" = 1 ]; then
      say "[dry-run] launchctl bootout $domain/$label; launchctl bootstrap $domain $file"
    else
      launchctl bootout "$domain/$label" 2>/dev/null || true
      launchctl bootstrap "$domain" "$file" 2>/dev/null || launchctl load -w "$file"
      say "loaded   $label"
    fi
  fi
}

DOW="Mon Tue Wed Thu Fri Sat Sun"
dow_name() { printf '%s' "$DOW" | cut -d' ' -f"$1"; }

systemd_job() { # NAME ENABLED TIMER_LINES ARG...
  local name="$1" enabled="$2" timer="$3" unit dir
  shift 3
  unit="$ASSISTANT_SLUG-$name"
  dir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
  if [ "$enabled" != 1 ]; then
    if [ -f "$dir/$unit.timer" ]; then
      [ "$LOAD" = 1 ] && run systemctl --user disable --now "$unit.timer" || true
      run rm -f "$dir/$unit.timer" "$dir/$unit.service"
      say "removed  $unit (disabled in config)"
    else
      say "off      $unit (disabled in config)"
    fi
    return 0
  fi
  {
    printf '[Unit]\nDescription=%s assistant: %s\n\n' "$ASSISTANT_NAME" "$name"
    # KillMode=process: the tmux server started by start.sh must outlive this oneshot unit.
    printf '[Service]\nType=oneshot\nKillMode=process\nExecStart=/usr/bin/env bash'
    printf ' "%s"' "$@"
    printf '\nStandardOutput=append:%s/logs/%s.log\nStandardError=append:%s/logs/%s.log\n' "$ASSISTANT_DIR" "$name" "$ASSISTANT_DIR" "$name"
  } | install_managed "$dir/$unit.service" 644
  printf '[Unit]\nDescription=%s assistant: %s timer\n\n[Timer]\n%s\nPersistent=false\n\n[Install]\nWantedBy=timers.target\n' \
    "$ASSISTANT_NAME" "$name" "$timer" | install_managed "$dir/$unit.timer" 644
  if [ "$LOAD" = 1 ]; then
    run systemctl --user daemon-reload
    run systemctl --user enable --now "$unit.timer"
  fi
}

step "Scheduled jobs"
case "$OS" in
  Darwin)
    launchd_job assistant 1 "$ASSISTANT_DIR/logs/launchd.log" \
      "  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>300</integer>" \
      /bin/bash "$ASSISTANT_DIR/bin/start.sh"
    launchd_job sweep "$ENABLE_SWEEP" "$ASSISTANT_DIR/logs/sweep.log" "$(calendar_sweep)" \
      /bin/bash "$ASSISTANT_DIR/bin/send-prompt.sh" sweep
    launchd_job brief "$ENABLE_BRIEF" "$ASSISTANT_DIR/logs/sweep.log" "$(calendar_daily "$BRIEF_HOUR" "$BRIEF_MINUTE")" \
      /bin/bash "$ASSISTANT_DIR/bin/send-prompt.sh" brief
    launchd_job evening "$ENABLE_EVENING" "$ASSISTANT_DIR/logs/sweep.log" "$(calendar_daily "$EVENING_HOUR" "$EVENING_MINUTE")" \
      /bin/bash "$ASSISTANT_DIR/bin/send-prompt.sh" evening
    ;;
  Linux)
    say "Linux support is experimental (systemd user units). See docs/linux.md."
    systemd_job assistant 1 "OnStartupSec=30
OnUnitActiveSec=300" "$ASSISTANT_DIR/bin/start.sh"
    systemd_job sweep "$ENABLE_SWEEP" \
      "$(printf 'OnCalendar=%s..%s *-*-* %02d..%02d:%02d:00' "$(dow_name "$SWEEP_DAY_FROM")" "$(dow_name "$SWEEP_DAY_TO")" "$SWEEP_HOUR_FROM" "$SWEEP_HOUR_TO" "$SWEEP_MINUTE")" \
      "$ASSISTANT_DIR/bin/send-prompt.sh" sweep
    systemd_job brief "$ENABLE_BRIEF" "$(printf 'OnCalendar=*-*-* %02d:%02d:00' "$BRIEF_HOUR" "$BRIEF_MINUTE")" \
      "$ASSISTANT_DIR/bin/send-prompt.sh" brief
    systemd_job evening "$ENABLE_EVENING" "$(printf 'OnCalendar=*-*-* %02d:%02d:00' "$EVENING_HOUR" "$EVENING_MINUTE")" \
      "$ASSISTANT_DIR/bin/send-prompt.sh" evening
    ;;
  *)
    warn "unsupported OS '$OS': no scheduled jobs were written. Run bin/start.sh and bin/send-prompt.sh from your own scheduler."
    ;;
esac
[ "$LOAD" = 1 ] || say "(--no-load: job definitions were written but not loaded)"

# --- 6. Next steps ------------------------------------------------------------
step "Next steps"
if [ -n "$(tg_token)" ]; then
  say "A Telegram bot token is already configured in $TELEGRAM_STATE_DIR."
  say "The assistant starts within 5 minutes, or now:  $ASSISTANT_DIR/bin/start.sh"
  say "Changed launch flags? Restart claude attached:  tmux attach -t $TMUX_SESSION"
else
  cat <<EOF
1. Create a bot: message @BotFather in Telegram, send /newbot, copy the token.
2. Install and configure the Telegram plugin (the token stays in $TELEGRAM_STATE_DIR/.env):
     cd "$ASSISTANT_DIR" && claude
     /plugin install $TELEGRAM_PLUGIN
     /telegram:configure <token>
     /exit
3. Disable the plugin for every OTHER session, so nothing steals the bot's poller.
   In ~/.claude/settings.json set:
     "enabledPlugins": { "$TELEGRAM_PLUGIN": false }
   (the assistant enables it for itself through bin/settings.json)
4. First start, attached, so you can answer any first-run dialog:
     "$ASSISTANT_DIR/bin/start.sh" && tmux attach -t $TMUX_SESSION
5. Pair: DM your bot, it replies with a code. In the tmux session:
     /telegram:access pair <code>
     /telegram:access policy allowlist
   Detach with Ctrl-b d. The assistant keeps running.
6. Test the watchdog channel:  "$ASSISTANT_DIR/bin/notify.sh" "hello from the watchdog"
EOF
fi
say ""
say "Yours to edit: $ASSISTANT_DIR/CLAUDE.md, prompts/*.md, standing-jobs.md, promises.md"
say "Logs: $ASSISTANT_DIR/logs/   Uninstall: ./uninstall.sh"
[ "$DRY" = 1 ] && say "DRY RUN finished: nothing was changed."
exit 0
