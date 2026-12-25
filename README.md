# omarchy-plugins

My personal [Omarchy](https://omarchy.org) shell plugins. Each `hamid.*` folder is a standalone plugin with its own `manifest.json`; most are cloned from the built-in Omarchy plugins and tweaked (bar islands, per-monitor workspaces, network, audio, power, ...).

| Plugin | What it is |
|--------|------------|
| `hamid.bar` | the bar, with island styling |
| `hamid.workspaces` | workspace pills |
| `hamid.monitor` | monitor widget with drag-arrange and a brightness meter |
| `hamid.vpn` | connect to NordVPN or Mysterium, search countries and cities, and pin favorite countries |
| `hamid.ai-usage` | Claude and Codex usage and banked limit resets, read from the Claude Code and OpenCode logins (to be offered Claude resets it identifies itself as Claude Code) |
| `hamid.services` | start and stop daemons, check status, and browse color-coded logs with momentum scrolling |
| `hamid.active-window`, `hamid.clock`, `hamid.tray`, `hamid.indicators`, `hamid.privacy` | bar widgets |
| `hamid.audio`, `hamid.bluetooth`, `hamid.network`, `hamid.power`, `hamid.soundpeats` | system popups |
| `hamid.lock` | lock screen |

## Use

This repo is mounted as a submodule at `~/.dotfiles/omarchy/.config/omarchy/plugins` and each plugin is symlinked into `~/.config/omarchy/plugins/` by stow.

`omarchy plugin add` installs one plugin per git repo, so to take a single plugin from here, copy its folder into `~/.config/omarchy/plugins/` and run `omarchy plugin enable <id>`.
