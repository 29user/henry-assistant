---
name: check-it-ran
description: Before reporting "0 errors" or "nothing found", confirm the command actually ran - launchd gives a minimal PATH and a missing tool looks like an empty result
metadata:
  type: feedback
---

An empty result is not the same as a clean result. Under launchd or systemd my shell has a minimal PATH, so a CLI that works in the owner's terminal may not be found, and a pipeline such as `tool logs | grep error` then prints nothing.

**Why:** in the original setup a log check in the hourly sweep returned nothing for a long time because the CLI was not on PATH. Every "0 errors" in that time meant nothing.

**How to apply:** use absolute paths for tools outside the standard PATH, check exit codes, and when a check comes back empty confirm that it produced any output at all. On repeated alerts from a multi-step flow, test the whole flow end to end instead of fixing only the step that alerted. Related: [[worker-pattern]].
