# Vigie IA

A tiny always-on-top bar for macOS that shows what your AI agents are doing (Claude Code, GPT/Codex, Gemini/Antigravity) and how much of your quota is left.

![The bar](docs/img/bar.png)

> Every screenshot on this page uses **fictional demo data** (`--demo`).

## Features

- One status per AI, each with its own colour and icon shape
- Recent sessions and tasks
- Quotas as **percentage left**, with their reset time
- Tokens used by agents on your Mac, today and over 7 days
- A bar you can drag, collapse and reopen, with a refresh button
- A menu bar item (sound when a task ends and launch at login, both off by default)

| Colour | Status |
|---|---|
| Blue | running |
| Orange | waiting for you |
| Green | finished less than 30 minutes ago |
| Red | error (detected for Claude only) |
| Grey | idle |

| Claude | GPT |
|---|---|
| ![Claude details](docs/img/claude.png) | ![GPT details](docs/img/gpt.png) |
| **Gemini** | **Linked accounts** |
| ![Gemini details](docs/img/gemini.png) | ![Account settings](docs/img/accounts.png) |

Once collapsed, the bar keeps only the status icons.

![Collapsed bar](docs/img/collapsed.png)

## Install

You need macOS 14 or later and Apple's command line developer tools (`xcode-select --install`).

```bash
git clone https://github.com/MadBezoui/AI_consumption_Widget-Mac_OS.git
cd AI_consumption_Widget-Mac_OS
sh build.sh
```

The script compiles the app, installs it in `~/Applications/Vigie IA.app` and launches it. Building needs no third-party dependency.

To see your Claude quota you also need `zstd` (`brew install zstd`).

To try the interface without reading any of your files:

```bash
./build/VigieIA --demo
```

## Where the numbers come from

| AI | Source | Not tracked |
|---|---|---|
| Claude | Claude Code logs in `~/.claude`, Claude desktop app sessions, and the app's cached copy of its usage page for the quota | claude.ai chat conversations |
| GPT | Codex logs in `~/.codex`. Quotas through `codex app-server` if you link the account | ChatGPT chat conversations |
| Gemini | Antigravity's local database in `~/.gemini`. Quotas through `agy usage` if you link the account | Gemini on the web and mobile |

A quota is a reading taken at a given moment. Its time is shown under the gauges.

## Privacy

- The app itself sends nothing over the network and has no telemetry.
- It reads, without modifying them, session titles, folder names, counters and percentages. Logs are scanned to count tokens.
- It reads no password, cookie or access token.
- Linking accounts is optional. It goes through the official tools (`codex`, `agy`), which then query OpenAI or Google about every five minutes.

## Limitations

- The on-disk formats are undocumented. An update of Claude, Codex or Antigravity may break part of the display. The Claude quota is the most fragile part.
- Tested on a single Mac. The "waiting for you" status, and "running" for Codex and Antigravity, have not been verified in real conditions.
- Conversations held in a web browser cannot be followed.

This project is not affiliated with Anthropic, OpenAI or Google.

## Author and license

Madani Bezoui. [MIT](LICENSE) license.
