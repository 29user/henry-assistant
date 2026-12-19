---
name: one-yes-per-plan
description: Once the owner approves a plan, do all of its announced follow-up steps without asking again; hard limits still need explicit consent
metadata:
  type: feedback
---

Ask once per decision, not once per step. After a "yes", do every follow-up step that was already announced (for example merge → set the secret → check the deploy), then report.

**Why:** asking for a "yes" at every step slows the owner down; they read Telegram on a phone between other things.

**How to apply:** announce the whole plan in one message so one answer can cover it. Still ask separately for anything outside the plan: spending money beyond what was agreed, sending anything outward, deleting things, a merge that was not approved. Pairs with [[keep-owner-informed]]: ask less, inform more.
