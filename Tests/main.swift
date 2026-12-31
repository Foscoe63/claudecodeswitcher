import Foundation
import SQLite3

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let ccrDB = URL(fileURLWithPath: CommandLine.arguments[2])
let store = ProfileStore(claudeDir: root, ccrConfigURL: ccrDB)

func json(_ data: Data) -> NSDictionary {
    NSDictionary(dictionary: try! JSONSerialization.jsonObject(with: data) as! [String: Any])
}

func check(_ cond: Bool, _ msg: String) {
    if !cond { fputs("FAIL: \(msg)\n", stderr); exit(1) }
    print("PASS: \(msg)")
}

check(store.profiles.count == 4, "four profiles exist")
check(store.activeProfile()?.id == "ccr", "detects active ccr profile")

for id in ["lmstudio", "openrouter", "default", "ccr"] {
    guard let profile = store.profiles.first(where: { $0.id == id }) else {
        fputs("FAIL: missing profile \(id)\n", stderr); exit(1)
    }
    do {
        try store.activate(profile)
    } catch {
        fputs("FAIL: activate \(id): \(error)\n", stderr); exit(1)
    }
    check(store.activeProfile()?.id == id, "active profile is \(id) after switch")
    let attrs = try! FileManager.default.attributesOfItem(atPath: store.settingsURL.path)
    let perm = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
    check(perm == 0o600, "settings.json mode 600 after \(id) switch")
    let a = try! Data(contentsOf: store.settingsURL)
    let b = try! Data(contentsOf: profile.file)
    check(json(a).isEqual(json(b)), "settings.json content equals \(id) profile")
}

try! "{\"env\":{\"ANTHROPIC_BASE_URL\":\"http://elsewhere\"}}".write(to: store.settingsURL, atomically: true, encoding: .utf8)
check(store.activeProfile() == nil, "unknown settings.json -> no active profile")

try! store.activate(store.profiles[0])
check(store.activeProfile()?.id == "default", "can restore default after custom")

// CCR provider discovery
let providers = store.ccrProviders()
check(providers.count == 2, "reads two providers from CCR config")
check(providers[0].id == "testprov" && providers[0].name == "Test Provider", "first provider identity")
check(providers[0].anthropicBaseURL == "http://127.0.0.1:9999", "uses anthropic capability baseUrl")
check(providers[0].apiKey == "sk-test-key", "reads provider api key")
check(providers[0].models == ["test-model"], "reads provider models")
check(providers[1].anthropicBaseURL == "https://openrouter.ai/api", "openrouter anthropic baseUrl")

// Import new provider -> creates profile with key/base/model
let imported = try! store.importCCRProvider(providers[0])
check(imported.id == "testprov", "new provider profile id")
check(store.profiles.count == 5, "new profile appears in profile list")
let importedJSON = try! JSONSerialization.jsonObject(with: Data(contentsOf: imported.file)) as! [String: Any]
let importedEnv = importedJSON["env"] as! [String: Any]
check(importedEnv["ANTHROPIC_AUTH_TOKEN"] as? String == "sk-test-key", "new profile has provider key")
check(importedEnv["ANTHROPIC_BASE_URL"] as? String == "http://127.0.0.1:9999", "new profile has base url")
check(importedEnv["ANTHROPIC_MODEL"] as? String == "test-model", "new profile has model")
check(importedEnv["ANTHROPIC_DEFAULT_OPUS_MODEL"] as? String == "test-model", "new profile has opus model from CCR")
check(importedEnv["ANTHROPIC_DEFAULT_HAIKU_MODEL"] as? String == "test-model", "new profile has haiku model from CCR")
check(importedEnv["CLAUDE_CODE_SUBAGENT_MODEL"] as? String == "test-model", "new profile has subagent model from CCR")
check(importedJSON["enabledPlugins"] != nil, "new profile keeps plugin config from template")
let importedAttrs = try! FileManager.default.attributesOfItem(atPath: imported.file.path)
check((importedAttrs[.posixPermissions] as? NSNumber)?.intValue == 0o600, "new profile mode 600")
try! store.activate(imported)
check(store.activeProfile()?.id == "testprov", "can switch to imported profile")

// Update existing profile: key, base URL and model all come from CCR
let updated = try! store.importCCRProvider(providers[1])
let orAfter = try! JSONSerialization.jsonObject(with: Data(contentsOf: updated.file)) as! [String: Any]
let orEnvAfter = orAfter["env"] as! [String: Any]
check(orEnvAfter["ANTHROPIC_AUTH_TOKEN"] as? String == "sk-or-updated", "existing profile key updated from CCR")
check(orEnvAfter["ANTHROPIC_BASE_URL"] as? String == "https://openrouter.ai/api", "existing profile base URL updated from CCR")
check(orEnvAfter["ANTHROPIC_MODEL"] as? String == "some/model", "existing profile model updated from CCR")
check(orEnvAfter["ANTHROPIC_DEFAULT_OPUS_MODEL"] as? String == "some/model", "existing profile opus model updated from CCR")
check(orEnvAfter["ANTHROPIC_DEFAULT_SONNET_MODEL"] as? String == "some/model", "existing profile sonnet model updated from CCR")
check(orEnvAfter["ANTHROPIC_DEFAULT_HAIKU_MODEL"] as? String == "some/model", "existing profile haiku model updated from CCR")
check(orEnvAfter["CLAUDE_CODE_SUBAGENT_MODEL"] as? String == "some/model", "existing profile subagent model updated from CCR")
check(store.profiles.count == 5, "updating existing provider does not add duplicate profile")

// Slug safety: reserved ids do not clobber default/ccr
let reserved = CCRProvider(id: "default", name: "Default", anthropicBaseURL: "https://example.com", apiKey: "k", models: [])
check(store.profileID(forCCRProvider: reserved) == "provider-default", "reserved id is remapped")

// CLI apps discovered from Claude Code Router profile.profiles
let apps = store.ccrApps()
check(apps.map { $0.name } == ["Codex", "OpenCode"], "discovers enabled non-Claude CCR apps")
check(apps.first?.agent == "codex", "first CCR app agent")
check(apps.first?.wrapper.lastPathComponent == "ccr-codex-cli-stdio-default-codex", "codex wrapper name")
check(apps.last?.wrapper.lastPathComponent == "ccr-opencode-wrapper-default-opencode", "opencode wrapper name")
check(apps.allSatisfy { FileManager.default.fileExists(atPath: $0.wrapper.path) }, "CCR app wrappers exist")
let appSlug = ProfileStore.ccrSlug("My OpenCode Profile!", lowercase: true)
check(appSlug == "my-opencode-profile", "ccr slug trims punctuation")

// Switching keeps settings that do not belong to a profile
func profile(_ id: String) -> Profile { store.profiles.first { $0.id == id }! }
func live() -> [String: Any] { json(try! Data(contentsOf: store.settingsURL)) as! [String: Any] }
func writeLive(_ dict: [String: Any]) { try! JSONSerialization.data(withJSONObject: dict).write(to: store.settingsURL) }

try! store.activate(profile("openrouter"))
var edited = live()
edited["agentPushNotifEnabled"] = true
edited["enabledPlugins"] = ["mine@here": true]
edited["model"] = "opus"
edited["apiKeyHelper"] = "helper"
writeLive(edited)
let beforeSwitch = try! Data(contentsOf: store.settingsURL)
try! store.activate(profile("lmstudio"))
let switched = live()
check(switched["agentPushNotifEnabled"] as? Bool == true, "switch keeps a setting no profile has")
check((switched["enabledPlugins"] as? [String: Bool]) == ["mine@here": true], "switch keeps a changed shared setting")
check((switched["env"] as? [String: String])?["ANTHROPIC_BASE_URL"] == "http://127.0.0.1:1234", "switch replaces env")
check((switched["env"] as? [String: String])?["ANTHROPIC_MODEL"] == nil, "switch drops the old profile's env keys")
check(switched["model"] == nil && switched["apiKeyHelper"] == nil, "switch drops model and apiKeyHelper")
check(store.activeProfile()?.id == "lmstudio", "extra settings do not hide the active profile")
var picked = live()
picked["model"] = "sonnet"
writeLive(picked)
check(store.activeProfile()?.id == "lmstudio", "/model does not hide the active profile")
writeLive(switched)
let backup = store.settingsBackupURL
check((try? Data(contentsOf: backup)) == beforeSwitch, "switch backs up the previous settings.json")
let backupPerm = (try! FileManager.default.attributesOfItem(atPath: backup.path)[.posixPermissions] as! NSNumber).intValue
check(backupPerm == 0o600, "backup mode 600")

try! "not json".write(to: store.settingsURL, atomically: true, encoding: .utf8)
try! store.activate(profile("default"))
check(store.activeProfile()?.id == "default", "can switch away from an unreadable settings.json")
check((try? String(contentsOf: backup, encoding: .utf8)) == "not json", "unreadable settings.json is backed up")

// Router database in WAL mode. The folder name checks URL escaping.
let walDir = root.appendingPathComponent("router db #1?", isDirectory: true)
try! FileManager.default.createDirectory(at: walDir, withIntermediateDirectories: true)
let walDB = walDir.appendingPathComponent("config.sqlite")
var writer: OpaquePointer?
check(sqlite3_open(walDB.path, &writer) == SQLITE_OK, "creates WAL database")
func run(_ sql: String) { check(sqlite3_exec(writer, sql, nil, nil, nil) == SQLITE_OK, "sql: \(sql.prefix(28))") }
run("PRAGMA journal_mode=WAL")
run("CREATE TABLE app_config (value_json TEXT)")
run("INSERT INTO app_config VALUES ('{\"Providers\":[{\"name\":\"One\"}]}')")
run("PRAGMA wal_checkpoint(TRUNCATE)")
sqlite3_close(writer)
for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: walDB.path + suffix) }
let walStore = ProfileStore(claudeDir: root, ccrConfigURL: walDB)
check(walStore.ccrProviders().map(\.name) == ["One"], "reads providers when there is no -wal file")
check(!FileManager.default.fileExists(atPath: walDB.path + "-wal"), "reading creates no -wal file")

check(sqlite3_open(walDB.path, &writer) == SQLITE_OK, "reopens WAL database")
run("INSERT INTO app_config VALUES ('{\"Providers\":[{\"name\":\"Two\"}]}')")
check(walStore.ccrProviders().map(\.name) == ["One", "Two"], "sees rows still in the -wal file")
sqlite3_close(writer)

print("ALL PASS")
