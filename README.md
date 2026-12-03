# VibeAlive

A small menu bar app that keeps your MacBook running **with the lid closed, on battery** — e.g. so Claude Code keeps working while you move between places or during a power cut. The screen turns off when you close the lid (VibeAlive switches it off within ~2 s, because macOS keeps it lit once sleep is disabled); only the computer stays awake.

## Build & run

```bash
./scripts/build-app.sh
open build/VibeAlive.app        # or copy it to /Applications first
```

Requires Xcode / Swift 6 and macOS 14+. Run tests with `swift test`.

## First-time setup

Click the cup icon in the menu bar → **Set up (one-time)…** and enter your password once.
This installs `/etc/sudoers.d/vibealive`, which lets your user run exactly these two commands without a password — nothing else:

```
/usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -a disablesleep 1
```

(macOS ignores normal "keep awake" requests when the lid is closed on battery; `pmset disablesleep` is the only switch that works, and it needs root.)

## What it does

- **Keep awake now** / **Keep awake for 30 min · 1 h · 2 h**
- **Turn on when charger unplugged** (default on) — covers power cuts automatically. When the charger comes back it turns itself off again (manual mode stays on).
- **Turn off at battery 5/10/15/20 %** (default 10 %) — lets the Mac sleep before the battery runs flat.
- Normal sleep is restored when you quit. If the app crashes while on, it cleans up the next time it starts — turn on **Start at login** so that happens automatically.
- Unplugging while the Mac is already asleep (lid closed on the charger, then into the bag) does **not** wake it up and keep it awake.
- If something else (e.g. Amphetamine, or a manual `pmset`) already disabled sleep, the menu says so and VibeAlive leaves it alone.

## Terminal control (works over SSH)

```bash
ln -sf "$PWD/scripts/vibealive" ~/.local/bin/vibealive   # once

vibealive screen on    # keep the screen on with the lid closed — use before connecting with Parsec
vibealive screen off   # screen off when the lid is closed — enough for SSH (default)
vibealive status       # screen setting, lid, sleep state, app running?
```

The same setting is in the menu as **Turn screen off when lid closes**.

⚠️ Don't leave a running Mac in a closed bag for long — it can get hot.

## Uninstall

Menu → **Remove helper…**, quit, then delete the app. Check with `pmset -g | grep SleepDisabled` (should be `0`).
