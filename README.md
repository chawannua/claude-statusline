# Claude Statusline

[![Release](https://img.shields.io/github/v/release/chawannua/claude-statusline?color=00e5ff&label=version&style=flat-square)](https://github.com/chawannua/claude-statusline/releases)
![License](https://img.shields.io/github/license/chawannua/claude-statusline?style=flat-square)
![Platform](https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20%7C%20Linux-blue?style=flat-square)
![Stars](https://img.shields.io/github/stars/chawannua/claude-statusline?style=flat-square)

A high-contrast, two-line statusline for the Claude Code CLI: context gauge, quota
countdowns, git state, and session burn rate — in one glance.

Two implementations, same layout, same palette, same thresholds. A couple of glyphs
differ; see [Known differences](#known-differences-between-the-two-versions).

| File | Platform | Needs |
|---|---|---|
| `statusline.ps1` | Windows | PowerShell 5.1+ (ships with Windows) |
| `statusline.sh` | macOS / Linux | `bash` and [`jq`](https://jqlang.github.io/jq/) |

## Preview

**Windows — `statusline.ps1`**

![Claude Statusline on Windows](assets/preview.png)

**macOS — `statusline.sh`**

![Claude Statusline on macOS](assets/preview-macos.png)

Both were rendered from a sample payload, so the numbers are made up and the two
captures do not share one.

## What each segment means

**Line 1 — what you are doing**

| Segment | Example | Notes |
|---|---|---|
| Model | `◆ Sonnet 5.5 (Thinking · High)` | Display name, then parameter summary and reasoning effort |
| Directory | `~\my-project` | `~`-relative inside your home folder, otherwise the folder name |
| Git | `⎇ main* ↑2 (139c4de)` | Branch, `*` if dirty, `↑`/`↓` vs upstream, short commit. `(local)` outside a repo |
| Cost | `$1.44` | Session cost so far |
| Session | `⏱ 14m · $6.17/h` | Elapsed time; the rate appears once the session is 5 minutes old |
| Diff | `+128/-37` | Lines added and removed this session |

A session name, when Claude Code supplies one, appears as `[name]` after the git segment.

**Line 2 — what you are spending**

| Segment | Example | Notes |
|---|---|---|
| Context | `ctx: ━━━━ 25.6% (In: 51.2k / 200k)` | Context window used, with exact input tokens |
| 5-hour quota | `5h: ━━━━ 62% (08:55 · in 2h 5m)` | Reset clock time and countdown |
| 7-day quota | `⚠ 7d: ━━━━ 87.4% (Tue 09:48 · in 4d 2h)` | `⚠` appears from 85% |
| Version | `claude v2.1.34` | Claude Code version |

Every gauge and percentage turns amber at 65% and red at 85%.

## Install

### Windows (PowerShell)

```powershell
New-Item -ItemType Directory -Force "$HOME\.claude" | Out-Null
Invoke-WebRequest -Uri "https://raw.githubusercontent.com/chawannua/claude-statusline/main/statusline.ps1" -OutFile "$HOME\.claude\statusline.ps1"
```

### macOS / Linux (bash)

`jq` is required: `brew install jq`, `sudo apt install jq`, or `sudo dnf install jq`.

```bash
curl -fsSL --create-dirs https://raw.githubusercontent.com/chawannua/claude-statusline/main/statusline.sh -o ~/.claude/statusline.sh
chmod +x ~/.claude/statusline.sh
```

## Configuration

Add a `statusLine` entry to `~/.claude/settings.json`.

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
    "command": "powershell.exe -NoProfile -ExecutionPolicy Bypass -File \"C:\\Users\\<you>\\.claude\\statusline.ps1\""
  }
}
```

`-NoProfile` keeps your PowerShell profile from running on every redraw — it is faster,
and stops anything your profile prints from corrupting the line. Quote the path: without
quotes a user name containing a space breaks the command.

## Options

| Variable | Default | Effect |
|---|---|---|
| `CLAUDE_STATUSLINE_GIT_TTL` | `3` | Seconds to cache git state per directory. `0` disables caching |

Git is the slowest thing the statusline does, so each directory's state is cached briefly
in one small file per folder:

| Platform | Cache location |
|---|---|
| macOS / Linux | `$XDG_CACHE_HOME/claude-statusline`, else `~/.cache/claude-statusline` |
| Windows | `%LOCALAPPDATA%\claude-statusline` |

## Try it without Claude Code

Both scripts read the status JSON on stdin, so `mock.json` renders a sample line:

```powershell
Get-Content mock.json | powershell -NoProfile -ExecutionPolicy Bypass -File .\statusline.ps1
```

```bash
./statusline.sh < mock.json
```

The git segment reads the `cwd` field in the payload, not the shell's working
directory, so point `cwd` at a real repository to see it filled in — otherwise it
shows `(local)`.

## Known differences between the two versions

The layout, palette and thresholds match. Three things do not:

| | `statusline.ps1` | `statusline.sh` |
|---|---|---|
| Model bullet | `◆` (U+25C6) | `▸` (U+25B8) |
| Segment separator | `·` (U+00B7) | `│` (U+2502) |
| Badge text | `claude v2.1.34`, in cyan | `v2.1.34`, in grey |
| Version missing from the payload | falls back to `~/.claude/.last-update-result.json`, then the npm `@anthropic-ai/claude-code` package | shows no badge |

So on Windows the badge is almost always present, while on macOS and Linux it only appears
when Claude Code puts a version in the payload. The two glyph choices are cosmetic: they
are single constants near the top of each script (`$GLYPH_CLAUDE` / `$GLYPH_SEP` and
`G_CLAUDE` / `G_SEP`) if you prefer one set on both machines.

## Versioning

This project follows [Semantic Versioning](https://semver.org/) (`Major.Minor.Patch`):

- **Major** (`X.0.0`): breaking changes (`BREAKING CHANGE`, `feat!:`, `refactor!:`)
- **Minor** (`0.X.0`): new features (`feat:`)
- **Patch** (`0.0.X`): fixes, refactors, docs, style (`fix:`, `refactor:`, `perf:`, `docs:`, `chore:`)
