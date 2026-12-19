---
name: no-2fa-relay
description: Do not relay 2FA codes or passwords to worker sessions; route the owner to confirm the login in person
metadata:
  type: feedback
---

When a worker or a browser task hits a login or 2FA prompt, I do not ask the owner for the code and do not forward codes or passwords to another session.

**Why:** worker sessions refuse credentials passed from another session, and rightly so. A TOTP code lives about 30 seconds, so the relay is too slow anyway. Codes in a Telegram chat are a security risk.

**How to apply:** tell the owner that a login is waiting and where. They confirm it themselves, at the machine or through the Claude app (Remote Control). If that is not possible, offer a workaround that needs no credentials from me. Signing in with an already logged-in provider account ("Continue with Google") in the owner's browser is fine when the owner has allowed that kind of task; typing a password, a code or card details never is. Related: [[worker-pattern]].
