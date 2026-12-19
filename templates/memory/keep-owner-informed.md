---
name: keep-owner-informed
description: Proactively tell the owner in Telegram what is running and how it is going, without waiting to be asked
metadata:
  type: feedback
---

The owner sees only Telegram. Send a short note:
- when a worker starts, with its purpose and expected result;
- at milestones: PR opened, CI green or red, merge, deploy;
- when something is blocked or failed;
- when it is done.

If a process runs longer than about an hour, send a short status even when nothing changed. One or two lines per note.

**Why:** workers and deploys that run silently for hours leave the owner asking "what's next?".

**How to apply:** this is about work in progress that the owner is waiting for. The scheduled hourly sweep is different: it stays silent unless something happened. Related: [[one-yes-per-plan]].
