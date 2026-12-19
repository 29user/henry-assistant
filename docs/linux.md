# Linux notes (experimental)

Henry was built and used on macOS. On Linux `install.sh` writes systemd user units instead of launchd agents. The unit generation is tested, running them on a real Linux machine is not: expect to adjust things, and please report what you find.

## What is different

| | macOS | Linux |
| --- | --- | --- |
| Scheduler | launchd agents `local.<slug>.*` in `~/Library/LaunchAgents` | systemd user units `<slug>-*.service` / `.timer` in `~/.config/systemd/user` |
| Keep awake | `caffeinate` | not needed on a server; on a laptop configure sleep yourself |
| Voice | `mlx-whisper` (Apple Silicon) | `faster-whisper` (CPU; set `STT_MODEL` to trade speed for accuracy) |
| Chrome | `ENABLE_CHROME=1` works with Chrome on the desktop | needs a desktop session with Chrome; not for headless servers |

## Units

`./install.sh` creates and enables:

- `<slug>-assistant.timer`: runs `bin/start.sh` 30 seconds after the user manager starts (login, or boot with lingering) and every 5 minutes
- `<slug>-sweep.timer`, `<slug>-brief.timer`, `<slug>-evening.timer`: run `bin/send-prompt.sh <kind>` on the schedule from `config.env`

Use `./install.sh --no-load` to only write the files, then enable them yourself:

```sh
systemctl --user daemon-reload
systemctl --user enable --now henry-assistant.timer henry-sweep.timer henry-brief.timer henry-evening.timer
systemctl --user list-timers
```

## Things to check

- **Lingering.** User units stop when you log out unless lingering is on: `sudo loginctl enable-linger "$USER"`.
- **tmux outliving the unit.** `start.sh` starts a detached tmux server from a oneshot service. The service uses `KillMode=process` so that systemd leaves tmux alive. If your distribution kills user processes on logout (`KillUserProcesses=yes` in `logind.conf`), lingering is required as well.
- **PATH.** `bin/lib.sh` adds `~/.local/bin`, `~/.npm-global/bin`, `~/.bun/bin` and the usual system directories. If `claude`, `bun` or `tmux` live elsewhere, extend `PATH` at the top of `bin/lib.sh`.
- **Login.** `claude` must be logged in for the same user that runs the units. Do the first start attached: `bin/start.sh && tmux attach -t henry`.
- **Timezone.** `OnCalendar` follows the system timezone (`timedatectl`).
- **Logs.** `~/Claude/henry/logs/` and `journalctl --user -u henry-assistant`.
