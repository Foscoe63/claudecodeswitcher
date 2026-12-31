# Claude Code Switcher

A macOS menu bar app that switches Claude Code between settings profiles and launches
Claude Code, or apps configured in Claude Code Router, in your terminal.

## Commands

```sh
./test.sh              # ProfileStore tests, fake data only
./build.sh             # build/Claude Code Switcher.app
./build.sh --install   # also replace the copy in /Applications
```

Needs Xcode command line tools and Apple silicon. The app is ad-hoc signed and not notarized.

## Layout

| Path | Contents |
| --- | --- |
| `Sources/ProfileStore.swift` | Profiles, `settings.json` switching, Router database reads |
| `Sources/ClaudeCodeSwitcherApp.swift` | Menu bar UI and launching |
| `Tests/` | Test program and fake profile fixtures |
| `Resources/Info.plist` | Bundle metadata |

## Files the app uses

| Path | Access |
| --- | --- |
| `~/.claude/profiles/settings.<id>.json` | Read; written by "Add / Update provider" |
| `~/.claude/settings.json` | Replaced when you switch profile |
| `~/.claude/profiles/Launch Claude Code.command` | Run by "Launch Claude Code". Not created by this project |
| `~/.claude/switcher/launchers/` | Generated launch scripts for Router apps |
| `~/.claude-code-router/config.sqlite` | Read only |

## Known issues

1. **Router providers and apps can disappear from the menu.** The database is in WAL mode
   and opened read-only. When it has no `-wal` file, the read fails silently and the menu
   says no providers are configured.
2. **Switching discards settings changes.** `settings.json` is overwritten with the profile,
   with no backup, so anything Claude Code wrote there since is lost.
3. **The menu title reads "Custom" after any such change,** because the active profile is
   found by exact JSON equality.
4. **"Update <provider> key" changes more than the key.** It also resets the base URL and
   every model variable to the provider's first model. The tests expect this.
5. **Updating a profile does not update `settings.json`,** even if that profile is active.
   Switch to it again to apply.

## Origin

Copied from `~/.claude/switcher`. The app installed on 2026-12-29 has code and string
sections identical to a rebuild of those sources with the original flags. `build.sh` now
targets macOS 13.0, matching `Info.plist`; the original build required 27.3.
