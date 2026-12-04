# Antigravity Buddy

A lightweight, native Swift/AppKit companion app for **Antigravity** on the MacBook Pro Touch Bar (inspired by [claude-buddy](https://github.com/SyedAliAsghar-512/claude-buddy) and [touchbar-claude](https://github.com/nokzon/touchbar-claude), MIT License).

## Features

- **Focus-aware Touch Bar**: Automatically appears when **Antigravity** is the frontmost app, and completely hides (`0%` CPU) when you switch away or quit Antigravity.
- **Always-on `esc` key**: Keeps an `esc` key on the far left of the Touch Bar (calibrated for 13" MacBook Pro Touch Bar layouts).
- **Animated Mascot & Live Status**: Shows thinking, reading, writing, terminal commands, web browsing, search, subagents, error alerts, and completion celebrations. Long-press for quick session details.
- **Slash Commands (`/`)**: Native Touch Bar scrubber with Antigravity built-in commands (`/plan`, `/compact`, `/goal`, `/schedule`, `/browser`, `/grill-me`, `/teamwork`, `/learn`, `/boost`) plus workspace, personal, and plugin skills.
- **Context & Token Stats**: Incremental transcript token tracking (`CONTEXT` gauge vs model limit and daily `TOKENS`), turns, tool calls, and active time.
- **Quick New Conversation (`+`)**: Sends `⌘⇧K` in Antigravity to open the project picker (including *Outside of Project*).

## Install

Requires macOS 13+ and Xcode Command Line Tools (`xcode-select --install`).

```bash
cd ~/Documents/antigravity-buddy
./install.sh          # Build, install to /Applications, deploy Antigravity plugin, and launch
./install.sh --login  # Same + launch automatically at login
```

> **Note on Accessibility**: Tapping `esc`, `+`, or `/` commands uses macOS keyboard events (`CGEvent`). macOS will prompt once for **System Settings → Privacy & Security → Accessibility**. Display-only features work without any permission.

## Uninstall

- From the menu bar icon → **Uninstall Cleanly…**
- Or via terminal:
  ```bash
  ~/Documents/antigravity-buddy/install.sh --uninstall
  ```

This cleanly removes `/Applications/AntigravityBuddy.app`, `~/.gemini/config/plugins/antigravity-buddy`, `~/Library/Application Support/AntigravityBuddy`, any login LaunchAgent, and app preferences.
