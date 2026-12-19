---
name: restarting
description: How to restart the assistant safely, what each kind of restart applies, and what Remote Control is and is not for
metadata:
  type: reference
---

- **Restart claude, keep the conversation:** kill the current `claude` process (the parent of the Telegram `bun` process). `bin/loop.sh` resumes the same session about 10 seconds later and the Telegram plugin reconnects. This also applies changes in `config.env`, because the loop re-reads it. Before doing it, tell the owner (through `bin/notify.sh` if the Telegram tools are gone), because messages sent during the gap are lost.
- **Full restart:** `tmux kill-session -t {{TMUX_SESSION}}`, then `bin/start.sh` (the scheduler also starts it within 5 minutes). Needed only when the tmux session itself is broken.
- **After a failed start** `--resume` can show an MCP server as ✘ without retrying: use `/mcp` → Reconnect, or restart cleanly.
- **Remote Control** (when enabled) lets the owner open this session from the Claude app, see the screen and answer a dialog or a permission prompt. It attaches to the running session and does not restart it. It needs the session to be up and logged in, so it cannot help when claude has not started or shows a login error. For those the owner needs the terminal: `tmux attach -t {{TMUX_SESSION}}`.
- A restart I trigger myself cannot be confirmed by me: if the new start opens a dialog, I am gone until a person answers it. See [[first-run-dialogs]].

Related: [[assistant-setup]].
