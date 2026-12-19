---
name: thinking-time-footer
description: Every Telegram reply ends with the time from the owner's message to the reply; for worker results also the worker's run time
metadata:
  type: feedback
---

Every Telegram reply to the owner ends with a line "⏱ thought for N", where N is the time from the owner's message `ts` to my reply. For results from workers or agents add their run time too. Proactive messages (sweep, brief, recap) show the time spent on that run.

**Why:** it shows how much work is really behind an answer. A five-minute pass and an hour-long study look the same in a chat unless the time is stated.

**How to apply:** compute it from `date -u` against the channel `ts`. Be honest and never round up. Related: [[keep-owner-informed]].
