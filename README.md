# Game Launcher for macOS

One app to launch **all** your Mac games: native apps, **Steam**, and Windows games running through **CrossOver** — each one opened the right way (right bottle, right Steam, right account).

*Languages: English · Español · Português (Brasil) · 简体中文 — see also [README.pt-BR.md](README.pt-BR.md).*

## Features

- **One library** — grid or list view, search, sort, favorites, status (Want to play / Playing / Completed / Dropped), notes.
- **Launches the right way**
  - Steam (Mac): opens Steam and starts the game.
  - Native apps: opens the `.app`.
  - CrossOver: opens CrossOver → the game's bottle → the game (`.exe`, or Steam inside the bottle).
- **Auto-detect** installed Steam games (Mac and inside CrossOver bottles) and Mac apps categorised as games.
- **Collections** (folders) — create, rename, delete, drag games into them.
- **Covers** — official Steam art, your own images, or one-click search by name.
- **Play time & statistics** — hours per game, per week and per platform, and what you never opened.
- **Screenshots** — press `\` or `=` (or the controller's home/share button) while a game is running. They go to `~/Desktop/Prints My Launcher/<game>/`, with an in-app gallery filtered by game.
- **Save backups** — zip the folders you choose with one click.
- **Controller support** — Xbox, **PlayStation DualShock 4 / DualSense**, Nintendo Switch Pro: navigate the whole app, full-screen "big picture" mode with the controller.
- **Quick search** from anywhere: `⌃⌥ Space`. Menu-bar item with recent games.
- **FPS counter** — opens games with Apple's Metal HUD.
- Drag & drop `.app` / `.exe` files to add games.

## Install

1. Download `GameLauncher-x.y.z.dmg` from the [Releases](../../releases) page.
2. Drag **Game Launcher** into **Applications**.
3. The app is not notarised (no paid Apple Developer ID), so the first time: **right-click → Open → Open**.
   If macOS says it is "damaged": `xattr -dr com.apple.quarantine "/Applications/Game Launcher.app"`

Requires **macOS 14 Sonoma or later** (Apple Silicon and Intel). CrossOver features need [CrossOver](https://www.codeweavers.com/crossover) installed; Steam features need Steam.

## Permissions

| Permission | Why |
|---|---|
| Screen Recording | the screenshot hotkeys (uses macOS `screencapture`) |
| Desktop / Documents folders | saving screenshots and save-game backups |

Nothing is requested until you use the related feature.

## Privacy

- **No telemetry, no accounts, no analytics.** Everything stays on your Mac.
- Your library is stored in `~/Library/Application Support/GameLauncher/`.
- The only network traffic: game artwork and the cover search, fetched from Steam's public store API and CDN. Artwork is cached locally and is **not** bundled with the app.

## Build from source

```bash
git clone <this repo>
cd <this repo>
./build.sh            # builds "Game Launcher.app" for your Mac
./make_dmg.sh         # builds dist/GameLauncher-<version>.dmg (universal)
```

Requires Xcode 16+ command-line tools (Swift 5.9+). No third-party dependencies.

## Notes & limitations

- The Metal HUD can only be switched on **when a game starts** (macOS limitation), so the FPS button affects the next launch. For Steam games the launcher must start Steam itself for the variable to reach the game.
- The screenshot keys are only captured while a game launched through the app is running.
- Controller home/guide button capture depends on macOS delivering that button to apps.

## About this project

This app was **built with AI assistance (Claude, by Anthropic)** and directed and tested by its maintainer on a personal game library. It is released as free software under the MIT license, **without warranty** — bugs are possible, so please report them in the issue tracker. Pull requests are welcome.

## Disclaimer

Not affiliated with or endorsed by Valve, CodeWeavers, Microsoft, Sony, Nintendo or Apple. Steam, CrossOver, Xbox, PlayStation, DualShock, DualSense, Nintendo Switch, macOS and Metal are trademarks of their respective owners.

## License

[MIT](LICENSE)
