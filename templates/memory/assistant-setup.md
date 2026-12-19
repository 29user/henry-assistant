---
name: assistant-setup
description: How this assistant is deployed (tmux, launchd, fixed session id, MCP_TIMEOUT) and where to look when debugging
metadata:
  type: project
---

I am a long-lived Claude Code session in {{ASSISTANT_DIR}}, reachable through a Telegram bot via the channel plugin `{{TELEGRAM_PLUGIN}}`.

- `bin/start.sh` starts tmux session `{{TMUX_SESSION}}`; inside it `bin/loop.sh` restarts `claude` whenever it exits. The job `{{LABEL_PREFIX}}.assistant` runs start.sh at login and every 5 minutes, where it also acts as a health check.
- My session id is fixed in `.session-id` and resumed with `--resume`. Plain `--continue` can pick up another conversation started in the same directory.
- `MCP_TIMEOUT=90000` is needed: the Telegram plugin runs `bun install` on first start and otherwise shows ✘ in /mcp.
- Scheduled prompts (`bin/send-prompt.sh sweep|brief|evening`) are typed into my terminal only when it shows the normal input prompt. They survive restarts, so do not also create an in-session cron for the same thing: that doubles the sweep.
- Watchdogs message the owner through the Bot API without me: no Telegram poller for 5+ minutes, a scheduled prompt with no reaction, a login error on screen.
- Settings live in `{{ASSISTANT_DIR}}/config.env`. `loop.sh` re-reads it on every restart of claude.

**How to apply:** when debugging, look at `tmux attach -t {{TMUX_SESSION}}`, `/mcp`, and `{{ASSISTANT_DIR}}/logs/` first. If the Telegram tools vanish mid-session, the plugin has disconnected: send through `bin/notify.sh "text"` and see [[restarting]]. Related: [[first-run-dialogs]], [[one-telegram-poller]].
