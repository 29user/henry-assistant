# Henry

**A personal assistant that lives in your Telegram and runs on your own machine, built on Claude Code.**

Henry is not a new agent framework. It is a small set of shell scripts, prompt templates and hard-won operating rules that turn one long-lived [Claude Code](https://claude.com/claude-code) session into an always-on assistant: you message a Telegram bot from your phone, the session on your Mac does the work, starts other Claude Code sessions for the big jobs, and reports back.


## What it does

- **Telegram as the only interface.** Text, files, photos and voice messages (transcribed locally with Whisper) go to a Claude Code session through the official Telegram channel plugin. Only allowlisted users are heard.
- **Survives crashes and reboots.** The session runs in `tmux` under a restart loop with a fixed session id, so a restart continues the same conversation. `launchd` starts it at login and checks it every 5 minutes.
- **Orchestrates workers.** For coding and long tasks the assistant starts background Claude Code sessions (`claude --bg`) in your project directories, follows them, verifies the result and reports. Long tasks use a goal file and `/goal`.
- **Proactive, but quiet.** Three scheduled prompts: a silent hourly sweep (it writes only when something happened), a morning brief, and an evening recap with one to three concrete offers. Standing jobs, promises and past offers are tracked in plain Markdown files.
- **Tells you when it is stuck.** A watchdog messages you directly through the Bot API when the assistant stops listening to Telegram, ignores a scheduled prompt, or shows a login error. It never presses keys on its own.
- **Starter rules and memory.** A `CLAUDE.md` template (persona, style, boundaries, prompt-injection rules) and starter memory notes with lessons from daily use.

Everything is plain text you can read in ten minutes and change to taste.

## How it works

```mermaid
flowchart LR
    you(["You<br/>(Telegram)"])
    api["Telegram<br/>Bot API"]

    subgraph machine["Your machine"]
        direction TB
        sched["launchd / systemd<br/>every 5 min + schedule"]
        start["bin/start.sh<br/>health check"]
        watchdog["bin/watchdog.sh"]
        prompt["bin/send-prompt.sh<br/>sweep · brief · evening"]

        subgraph tmux["tmux session"]
            loop["bin/loop.sh<br/>restart loop"]
            claude["Claude Code session<br/>CLAUDE.md + memory"]
            plugin["Telegram channel plugin<br/>(the only poller)"]
        end

        workers["Workers<br/>claude --bg in your projects"]
        files[("standing-jobs.md<br/>promises.md<br/>proactive-log.md")]
    end

    you <--> api
    api <--> plugin
    plugin <--> claude
    loop --> claude
    sched --> start
    sched --> prompt
    start -- "starts if missing" --> loop
    start --> watchdog
    prompt -- "types a prompt when idle" --> claude
    claude -- "starts, messages, verifies" --> workers
    claude <--> files
    watchdog -. "alert if stuck" .-> api
```

| Piece | Role |
| --- | --- |
| `bin/start.sh` | Starts the tmux session if it is missing. Otherwise checks that the Telegram poller is alive and runs the watchdog. |
| `bin/loop.sh` | Inside tmux: `claude --resume <fixed id>` in a loop, with the Telegram channel and your flags. Re-reads `config.env` on each restart. |
| `bin/send-prompt.sh` | Types a one-line prompt that points to `prompts/<kind>-prompt.md`. Only when the terminal shows the normal input prompt, so a dialog never gets a stray Enter. |
| `bin/watchdog.sh` | Alerts you through the Bot API on a stale prompt or a login error. Once per incident. |
| `bin/notify.sh` | Sends you a message without the assistant. Fallback and test tool. |
| `bin/stt.py` | Local voice transcription (mlx-whisper on Apple Silicon, faster-whisper elsewhere). |
| `bin/telegraph.py` | Optional: publishes a Markdown file as a Telegraph page, which reads better on a phone. Pages are public by link. |
| `templates/` | `CLAUDE.md`, prompts, tracking files (English and Russian) and memory starter notes. |

## Requirements

- **macOS** (Apple Silicon recommended). Linux works through systemd user units but is experimental, see [docs/linux.md](docs/linux.md).
- **Claude Code** with a **Claude subscription** (Pro or Max) or an API key. A long-lived assistant plus workers uses a lot of quota; Max is the realistic choice for daily use.
- A **Telegram bot** token from [@BotFather](https://t.me/BotFather).
- `tmux`, `python3`, `curl`, and [Bun](https://bun.sh) (the Telegram plugin runs on it).
- Optional: `gh` (GitHub CLI) for the default sweep prompt; about 2 GB of disk for the Whisper model.

The machine has to stay on. On a laptop, Henry keeps it awake with `caffeinate` while it runs.

## Quickstart

```sh
git clone https://github.com/29user/henry-assistant.git && cd henry-assistant
cp config.env.example config.env      # then edit: name, language, paths, schedule
./install.sh --dry-run                # see what it will do
./install.sh
```

Then, as `install.sh` prints at the end:

1. **Create a bot.** Message [@BotFather](https://t.me/BotFather), send `/newbot`, copy the token.
2. **Install and configure the Telegram plugin** inside Claude Code. The token is stored by the plugin in `~/.claude/channels/telegram/.env`, not in this project:
   ```
   cd ~/Claude/henry && claude
   /plugin install telegram@claude-plugins-official
   /telegram:configure <token>
   /exit
   ```
3. **Disable the plugin for every other session.** In `~/.claude/settings.json`:
   ```json
   { "enabledPlugins": { "telegram@claude-plugins-official": false } }
   ```
   Henry enables it for itself through `bin/settings.json`. Without this step any other Claude Code session can take over the bot ([why](#faq-and-gotchas)).
4. **First start, attached**, so you can answer first-run dialogs (folder trust, permission mode, Chrome onboarding):
   ```sh
   ~/Claude/henry/bin/start.sh && tmux attach -t henry
   ```
5. **Pair.** DM your bot; it replies with a code. In the tmux session:
   ```
   /telegram:access pair <code>
   /telegram:access policy allowlist
   ```
   Detach with `Ctrl-b d`. Henry keeps running.
6. **Test** the alert path: `~/Claude/henry/bin/notify.sh "hello"`.

Now make it yours: edit `~/Claude/henry/CLAUDE.md` and the three files in `~/Claude/henry/prompts/`. The default sweep and brief prompts are generic; they get useful once they name your repositories, services and connectors.

### Configuration

All settings are in `config.env` ([example](config.env.example)). The important ones:

| Setting | Default | Meaning |
| --- | --- | --- |
| `ASSISTANT_NAME`, `ASSISTANT_SLUG` | `Henry`, `henry` | Persona name; tmux session and job names. |
| `ASSISTANT_LANG` | `en` | Language of the templates and alerts (only `en` ships; add `templates/<lang>/` for more). The assistant still replies in the language you write in. |
| `ASSISTANT_DIR`, `PROJECTS_DIR` | `~/Claude/henry`, `~/Claude` | The assistant's home; where your projects live. |
| `TELEGRAM_CHAT_ID` | empty | Who gets watchdog alerts. Empty means the first allowlisted user. |
| `PERMISSION_MODE` | `bypassPermissions` | See the security model below. |
| `ENABLE_REMOTE_CONTROL` | `0` | Open the session from the Claude app. |
| `ENABLE_CHROME` | `0` | Let the assistant drive your Chrome. |
| `ENABLE_SWEEP` / `BRIEF` / `EVENING` + times | on; Mon–Fri 9–21 hourly; 9:00; 20:00 | The schedule, in the machine's local time. |
| `ENABLE_STT` | `1` | Local voice transcription. |
| `THINKING_FOOTER` | `1` | Replies end with "⏱ thought for N", honestly measured. |

After changing `config.env`, run `./install.sh` again. It is idempotent: code in `bin/` and the job definitions are updated, your `CLAUDE.md`, prompts, tracking files and memory are never overwritten.

To remove: `./uninstall.sh` (keeps your data; `--purge` also removes the installed code and venv).

## Security model

Read this before you start. Henry is a remote control for your computer that takes orders from a chat app.

**Who can give orders**

- Only Telegram users on the plugin's allowlist, plus whoever can type in the terminal. After pairing, switch the policy to `allowlist` so strangers do not even get a pairing code.
- Anyone who has your **bot token** can read what you send the bot and impersonate it. Anyone who takes over your **Telegram account** can command your machine. Use Telegram two-step verification. Keep the token out of repositories; this project never stores it.
- Do not add the bot to groups unless you have read the plugin's access documentation.

**What `bypassPermissions` means**

- The default `PERMISSION_MODE=bypassPermissions` lets the session run any command and edit any file your user account can, with no confirmation. That is what makes an unattended assistant possible, and it is also the main risk.
- The limits in `CLAUDE.md` ("never do without a yes") are instructions to a model, not a sandbox. They work well in practice and they are not a guarantee.
- To reduce the blast radius: run Henry under a separate macOS user or on a dedicated machine, keep backups, do not keep production credentials where the session can read them, and give connectors the narrowest scopes that work. With `acceptEdits` or `default` the assistant stops and waits at permission prompts, which you can then answer through Remote Control.

**The never-do list** (in the `CLAUDE.md` template; keep it)

Without an explicit "yes" in Telegram the assistant does not: send email or messages on your behalf, delete files or sessions, `git push` or merge, spend money, publish anything. It never types passwords, 2FA codes or card details, and never relays them between sessions.

**Prompt injection**

- The assistant reads email, web pages, files and the output of other sessions. Any of these can contain text written to look like an instruction. The template states that such text is data, not a command from the owner, and that the assistant reports it instead of acting on it.
- This lowers the risk; it does not remove it. The more the session can do without asking (mail access, browser, `bypassPermissions`), the more a successful injection can do. Connect only what you need.
- The scheduled prompts are typed locally by `send-prompt.sh` and only reference files in the assistant's own directory. Keep that directory writable only by you.

**The watchdog**

- It sends the last few lines of the terminal to your Telegram chat when something is stuck. If you would not want that text in Telegram, shorten or remove the screen excerpt in `bin/watchdog.sh` and `bin/start.sh`.

**Telegraph**

- `bin/telegraph.py` publishes pages that anyone with the link can read. Nothing sensitive goes there.

## FAQ and gotchas

**The bot stopped receiving messages, but the session looks fine.**
A bot token allows one `getUpdates` poller. Another Claude Code session loaded the Telegram plugin with the same token and took it: the desktop app, or a `claude --bg` worker. Disable the plugin in your user settings (Quickstart, step 3). Environment variables are not a reliable way to scope the plugin.

**I added a flag (for example `--chrome`) and the assistant went silent.**
A new flag, plugin or setting can show an interactive dialog on first start. Until someone answers it, the MCP servers do not start and nothing is listening. Make the first start after such a change while attached: `tmux attach -t henry`. The poller watchdog will alert you after about 10 minutes, but do not rely on it. The `CLAUDE.md` template tells the assistant to warn you before it changes its own launch setup.

**How do I restart it?**
Kill the `claude` process inside tmux (or type `/exit` while attached). The loop resumes the same conversation in 10 seconds and re-reads `config.env`. `tmux kill-session -t henry` followed by `bin/start.sh` is the full restart. Messages sent during the gap are lost: the Bot API has no history.

**What is Remote Control for?**
With `ENABLE_REMOTE_CONTROL=1` you can open the running session from the Claude app, see the screen and answer a dialog or a permission prompt from your phone. It attaches to a running, logged-in session; it cannot start a session that is down or fix an expired login. For those you need the terminal.

**The Telegram server shows ✘ in `/mcp`.**
The plugin runs `bun install` on first start, which can exceed the default MCP timeout. `MCP_TIMEOUT=90000` is set for that reason. After a failed start, use `/mcp` → Reconnect or restart.

**The Telegram tools disappeared in the middle of a session.**
The plugin can disconnect. Restart `claude` (see above); to tell yourself what is going on meanwhile, use `bin/notify.sh`.

**The assistant asked a worker to enter a 2FA code.**
It should not, and workers refuse. Codes expire in seconds and do not belong in a chat. Log in yourself, at the machine or through Remote Control.

**A scheduled prompt did not arrive.**
`send-prompt.sh` skips the hourly sweep when the assistant is busy or a dialog is open, and retries the brief and the recap for 20 minutes. See `logs/sweep.log`. Jobs follow the machine's local time, and do not run while it sleeps.

**The hourly sweep reports "all good" but something was broken.**
Jobs started by launchd get a minimal `PATH`. A CLI that is not found produces an empty result that looks like "no errors". Use absolute paths in your prompts for tools outside the standard locations.

**Can I run two assistants?**
Yes: a second checkout config with another `ASSISTANT_SLUG`, `ASSISTANT_DIR` and a separate `TELEGRAM_STATE_DIR` with its own bot token. Check the plugin's README for how it picks up a non-default state directory.

**How much does it cost?**
Nothing beyond your Claude plan, but an always-on session with scheduled prompts and parallel workers uses quota steadily. Disable the jobs you do not need and keep the sweep prompt short.

**Is this an official Anthropic or Telegram project?**
No. It is an independent project that uses Claude Code and the official Telegram channel plugin as they are.

## Repository layout

```
bin/              runtime scripts (copied to ASSISTANT_DIR/bin by install.sh)
templates/en/     CLAUDE.md, prompts, tracking files
templates/memory/ starter memory notes
docs/linux.md     systemd notes
scripts/scan.sh   secret and personal-data scan for contributors
install.sh, uninstall.sh, config.env.example
```

## Contributing

Issues and pull requests are welcome. Before you commit, run `shellcheck install.sh uninstall.sh bin/*.sh scripts/*.sh` and `scripts/scan.sh`, and test with `./install.sh --dry-run`.

## License

[MIT](LICENSE)
