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
| `~/.claude/settings.json` | Rewritten when you switch profile |
| `~/.claude/settings.json.switcher-backup` | The settings from before the last switch |
| `~/.claude/profiles/Launch Claude Code.command` | Run by "Launch Claude Code". Not created by this project |
| `~/.claude/switcher/launchers/` | Generated launch scripts for Router apps |
| `~/.claude-code-router/config.sqlite` | Read only |

## Switching profiles

A profile supplies `env`, `apiKeyHelper` and `model`. All other settings in `settings.json`
are kept; the profile only fills in ones that are missing. To vary another setting by
profile, change it after switching. An `env` variable added by hand belongs in the profile,
or the next switch drops it.

## Known issues

1. **"Update <provider> key" changes more than the key.** It also resets the base URL and
   every model variable to the provider's first model. The tests expect this.
2. **Updating a profile does not update `settings.json`,** even if that profile is active.
   Switch to it again to apply.

## Origin

Copied from `~/.claude/switcher`. The app installed on 2026-12-29 has code and string
sections identical to a rebuild of those sources with the original flags. `build.sh` now
targets macOS 13.0, matching `Info.plist`; the original build required 27.3.
