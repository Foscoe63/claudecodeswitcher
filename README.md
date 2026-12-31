<div align="center">

# 🔀 Claude Code Switcher

**Switch Claude Code between providers from your Mac's menu bar.**

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-000000?logo=apple&logoColor=white)
![Apple silicon](https://img.shields.io/badge/Apple%20silicon-arm64-555555)
![Swift](https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-blue)

[✨ Features](#-features) · [🚀 Quick start](#-quick-start) · [🧭 Using the menu](#-using-the-menu) · [🔁 Switching](#-how-switching-works) · [📁 Files](#-files-the-app-touches) · [🐞 Known issues](#-known-issues)

</div>

---

## ✨ Features

| | Feature | What it does |
| :---: | --- | --- |
| 🔀 | **One-click switching** | Change Claude Code's provider by picking a settings profile |
| 👀 | **Active profile at a glance** | The menu bar shows its name, or `Custom` if none matches |
| 📥 | **Router import** | Turn a Claude Code Router provider into a profile |
| 🚀 | **Launchers** | Start Claude Code, or a CLI app set up in the Router, in your terminal |
| 🛟 | **Backup** | The previous `settings.json` is saved before each switch |
| 🔒 | **Private files** | Settings and profiles it writes are readable only by you (`0600`) |

## 🚀 Quick start

**📋 You need**

- 🍎 macOS 13 or later on Apple silicon
- 🛠️ Xcode command line tools (`xcode-select --install`)
- 🧩 [Claude Code](https://docs.claude.com/en/docs/claude-code/overview)
- 🔌 Claude Code Router (optional, for provider import and app launchers)

**📦 Install**

```sh
git clone https://github.com/Foscoe63/claudecodeswitcher.git
cd claudecodeswitcher
./build.sh --install   # builds and copies the app to /Applications
```

> [!NOTE]
> 🔏 The app is ad-hoc signed and not notarized.

**👤 Add your profiles**

Each profile is a Claude Code settings file named `~/.claude/profiles/settings.<id>.json`.
To start, copy your current settings:

```sh
mkdir -p ~/.claude/profiles
cp ~/.claude/settings.json ~/.claude/profiles/settings.default.json
```

| File | Shown in the menu as |
| --- | --- |
| `settings.default.json` | 🏠 Default Claude Code |
| `settings.lmstudio.json` | 💻 LM Studio |
| `settings.openrouter.json` | 🌐 OpenRouter |
| `settings.ccr.json` | 🔌 Claude Code Router |
| `settings.my-provider.json` | 🏷️ My Provider |

## 🧭 Using the menu

| Menu item | Action |
| --- | --- |
| ✅ A profile name | Switches to that profile; a check marks the active one |
| ➕ **Add Provider from Claude Code Router** | Creates a profile, or updates one that exists |
| ▶️ **Launch Claude Code** | Runs your `Launch Claude Code.command` script |
| 🚀 **Launch _app_** | Starts an app configured in the Router |
| 📂 **Reveal Profiles Folder** | Opens `~/.claude/profiles` |
| ⏻ **Quit** | Closes the switcher (`⌘Q`) |

🤖 **Router apps supported:** OpenCode, Codex, Grok, Kimi, Pi, Kilo, Workbuddy and ZCode.

> [!IMPORTANT]
> ▶️ **Launch Claude Code** needs a script at `~/.claude/profiles/Launch Claude Code.command`.
> This project does not create it.

## 🔁 How switching works

```mermaid
flowchart LR
    A["👤 Pick a profile"] --> B["🛟 Back up settings.json"]
    B --> C["🧬 Merge the profile"]
    C --> D["✅ Write settings.json"]
```

- 🔄 The profile supplies `env`, `apiKeyHelper` and `model`.
- 🧷 Your other settings are kept. The profile only fills in ones that are missing.
- ✏️ To vary another setting by profile, change it after switching.

> [!WARNING]
> An `env` variable added to `settings.json` by hand is dropped at the next switch.
> Put it in the profile instead.

## 📁 Files the app touches

| Path | Access |
| --- | --- |
| 👤 `~/.claude/profiles/settings.<id>.json` | Read; written by **Add / Update provider** |
| ⚙️ `~/.claude/settings.json` | Rewritten when you switch profile |
| 🛟 `~/.claude/settings.json.switcher-backup` | The settings from before the last switch |
| ▶️ `~/.claude/profiles/Launch Claude Code.command` | Run by **Launch Claude Code** |
| 📜 `~/.claude/switcher/launchers/` | Generated launch scripts for Router apps |
| 🗄️ `~/.claude-code-router/config.sqlite` | 🔒 Read only |

## 🧑‍💻 Development

```sh
./test.sh              # 🧪 ProfileStore tests, fake data only
./build.sh             # 🔨 build/Claude Code Switcher.app
./build.sh --install   # 📦 also replace the copy in /Applications
```

```text
📦 claudecodeswitcher
├── 📂 Sources
│   ├── 🧠 ProfileStore.swift             profiles, switching, Router database reads
│   └── 🖥️ ClaudeCodeSwitcherApp.swift    menu bar UI and launching
├── 🧪 Tests                              test program and fake profiles
├── 📂 Resources
│   └── 🏷️ Info.plist                     bundle metadata
├── 🔨 build.sh
└── ✅ test.sh
```

## 🐞 Known issues

1. 🔑 **"Update _provider_ key" changes more than the key.** It also resets the base URL and
   every model variable to the provider's first model. The tests expect this.
2. ♻️ **Updating a profile does not update `settings.json`,** even if that profile is active.
   Switch to it again to apply.

## 📜 Origin

Copied from `~/.claude/switcher`. The app installed on 2026-12-29 has code and string
sections identical to a rebuild of those sources with the original flags. `build.sh` now
targets macOS 13.0, matching `Info.plist`; the original build required 27.3.

## ⚖️ License

Released under the [MIT License](LICENSE).
