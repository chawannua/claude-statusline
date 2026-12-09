# Claude Statusline

[![Release](https://img.shields.io/github/v/release/chawannua/claude-statusline?color=cc785c&label=version&style=flat-square)](https://github.com/chawannua/claude-statusline/releases)
![License](https://img.shields.io/github/license/chawannua/claude-statusline?style=flat-square)
![Platform](https://img.shields.io/badge/platform-Windows%20%7C%20Linux%20%7C%20macOS-blue?style=flat-square)
![Stars](https://img.shields.io/github/stars/chawannua/claude-statusline?style=flat-square)

High-contrast statusline for Claude Code CLI with live context gauges, token reset countdowns, and quota telemetry.

## Preview

![Claude Statusline Preview](assets/preview.png)

## Features

- **Vivid High-Contrast Palette**: Saturated cyan, blue, orange, yellow, green and red on dark backgrounds — no pastels.
- **Context Telemetry**: Real-time context window usage gauge with exact input token count.
- **Quota & Reset Countdowns**: Live 5-hour and 7-day rate-limit tracking with exact target reset time and relative countdown.
- **Git Integration**: Current working directory, branch, dirty status indicator, ahead/behind upstream (`↑2 ↓1`), and local fallback. Git info is cached for 3 seconds per directory in `$XDG_CACHE_HOME/claude-statusline` (default `~/.cache/claude-statusline`; one tiny file per folder; set `CLAUDE_STATUSLINE_GIT_TTL`, `0` disables). *(ahead/behind and caching: bash version)*
- **Session Time & Burn Rate**: Elapsed session time and cost per hour (`⏱ 43m · $6.17/h`, rate shown after 5 minutes). *(bash version)*
- **Clear Warnings**: A `⚠` marker in front of the 7-day quota when it reaches 85%. *(bash version)*
- **Version Badge**: Claude Code version at the end of line 2.
- **Ultra Fast**: Lightweight, non-blocking execution with zero external runtime dependencies (the bash version needs `jq`).

## Quick Install

### Windows (PowerShell)

```powershell
New-Item -ItemType Directory -Force "$HOME\.claude" | Out-Null
Invoke-WebRequest -Uri "https://raw.githubusercontent.com/chawannua/claude-statusline/main/statusline.ps1" -OutFile "$HOME\.claude\statusline.ps1"
```

### macOS / Linux (bash)

Requires `jq` (`brew install jq` on macOS, `sudo apt install jq` or `sudo dnf install jq` on Linux).

```bash
curl -fsSL --create-dirs https://raw.githubusercontent.com/chawannua/claude-statusline/main/statusline.sh -o ~/.claude/statusline.sh
chmod +x ~/.claude/statusline.sh
```

## Configuration

Configure the statusline hook in your Claude settings (`~/.claude/settings.json`).

macOS / Linux:

```json
{
  "statusLine": {
    "type": "command",
    "command": "~/.claude/statusline.sh"
  }
}
```

Windows (replace `<you>` with your Windows user name):

```json
{
  "statusLine": {
    "type": "command",
    "command": "powershell -ExecutionPolicy Bypass -File C:\\Users\\<you>\\.claude\\statusline.ps1"
  }
}
```

## Versioning

This project strictly follows [Semantic Versioning](https://semver.org/) (`Major.Minor.Patch`):

- **Major** (`X.0.0`): Breaking changes (e.g. `BREAKING CHANGE` or `feat!:`, `refactor!:`)
- **Minor** (`0.X.0`): New features (e.g. `feat:`, `feat(...):`)
- **Patch** (`0.0.X`): Bug fixes, refactors, docs, style, etc. (e.g. `fix:`, `refactor:`, `perf:`, `docs:`, `chore:`)
