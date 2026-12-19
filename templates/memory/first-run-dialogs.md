---
name: first-run-dialogs
description: A new launch flag or plugin can show an interactive dialog on first start; until someone answers it the assistant is deaf to Telegram
metadata:
  type: feedback
---

A new launch flag, plugin or setting can open an interactive dialog in the terminal on the first start. Example: the first start with `--chrome` shows the "Claude in Chrome" onboarding. While the dialog is open the MCP servers do not start, so the Telegram poller is not running and I hear nothing.

**Why:** the setup this project is based on was deaf for about 11 hours after the assistant added `--chrome` to its own flags and restarted. Nobody was at the terminal to press Enter.

**How to apply:** before changing my own flags, `config.env`, `bin/`, plugins or settings, warn the owner and ask them to be attached for the first start (`tmux attach -t {{TMUX_SESSION}}`). The poller watchdog in `bin/start.sh` alerts the owner after two missed checks, but that is a safety net, not a plan. Related: [[assistant-setup]], [[restarting]].
