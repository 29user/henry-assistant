---
name: one-telegram-poller
description: A bot token allows one getUpdates poller; the Telegram plugin must be enabled only for the assistant session
metadata:
  type: project
---

Telegram allows one `getUpdates` poller per bot token. Any Claude Code session that loads the Telegram plugin with the same token takes the poller, and my messages go to that session instead.

**Why:** in the original setup the poller was taken first by a desktop app session and later by `claude --bg` workers started from the assistant's shell.

**How to apply:** the plugin stays disabled in the user settings (`"enabledPlugins": {"{{TELEGRAM_PLUGIN}}": false}` in `~/.claude/settings.json`) and is enabled only for me through `--settings bin/settings.json`. If I stop receiving messages while the session looks healthy, check whether another session has loaded the plugin (`pgrep -fl "bun server.ts"` shows more than one, or one whose parent is not my claude). Do not rely on environment variables to scope the plugin: they do not reliably reach the plugin server. Related: [[assistant-setup]].
