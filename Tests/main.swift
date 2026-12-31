import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let ccrDB = URL(fileURLWithPath: CommandLine.arguments[2])
let store = ProfileStore(claudeDir: root, ccrConfigURL: ccrDB)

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
    check(a == b, "settings.json content equals \(id) profile")
}

try! "{\"custom\":true}".write(to: store.settingsURL, atomically: true, encoding: .utf8)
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

print("ALL PASS")
