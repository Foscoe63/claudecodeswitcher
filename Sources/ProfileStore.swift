import Foundation
import SQLite3

struct Profile: Identifiable, Hashable {
    let id: String
    let name: String
    let shortName: String
    let file: URL
}

struct CCRApp: Identifiable, Hashable {
    let id: String
    let name: String
    let agent: String
    let wrapper: URL
}

struct CCRProvider: Identifiable, Hashable {
    let id: String
    let name: String
    let anthropicBaseURL: String
    let apiKey: String
    let models: [String]
}

struct ProfileStore {
    let claudeDir: URL
    let ccrConfigURL: URL

    init(claudeDir: URL, ccrConfigURL: URL? = nil) {
        self.claudeDir = claudeDir
        self.ccrConfigURL = ccrConfigURL ?? claudeDir.deletingLastPathComponent().appendingPathComponent(".claude-code-router/config.sqlite")
    }

    var profilesDir: URL { claudeDir.appendingPathComponent("profiles", isDirectory: true) }
    var settingsURL: URL { claudeDir.appendingPathComponent("settings.json") }
    var launcherURL: URL { profilesDir.appendingPathComponent("Launch Claude Code.command") }
    var settingsBackupURL: URL { claudeDir.appendingPathComponent("settings.json.switcher-backup") }

    // MARK: - Claude Code Router apps

    var ccrBinDir: URL { ccrConfigURL.deletingLastPathComponent().appendingPathComponent("bin", isDirectory: true) }

    static func ccrSlug(_ raw: String, lowercase: Bool) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if lowercase { s = s.lowercased() }
        s = s.replacingOccurrences(of: "[^A-Za-z0-9_.-]+", with: "-", options: .regularExpression)
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return s
    }

    /// Reproduces CCR's wrapper file naming for each supported CLI agent.
    static func ccrWrapperName(for profile: [String: Any]) -> String? {
        func text(_ key: String) -> String {
            (profile[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func first(_ values: String...) -> String { values.first { !$0.isEmpty } ?? "" }
        let agent = text("agent")
        let id = text("id")
        let name = text("name")
        switch agent {
        case "opencode":
            let base = ccrSlug(first(id, name, agent), lowercase: true)
            return "ccr-opencode-wrapper-\(base.isEmpty ? "opencode" : base)"
        case "codex", "workbuddy", "zcode":
            let provider = text("providerId")
            let t = ccrSlug(provider.isEmpty ? "claude-code-router" : provider, lowercase: false)
            let base = ccrSlug(first(id, name, t, "codex"), lowercase: false)
            return "ccr-codex-cli-stdio-\(base.isEmpty ? "codex" : base)"
        case "claude-code":
            let base = ccrSlug(first(id, name, agent), lowercase: true)
            return "ccr-claude-code-wrapper-\(base.isEmpty ? "claude-code" : base)"
        case "grok":
            let base = ccrSlug(first(id, name, agent), lowercase: true)
            return "ccr-grok-cli-wrapper-\(base.isEmpty ? "grok" : base)"
        case "kimi":
            let base = ccrSlug(first(id, name, agent), lowercase: true)
            return "ccr-kimi-cli-wrapper-\(base.isEmpty ? "kimi" : base)"
        case "pi":
            let base = ccrSlug(first(id, name, agent), lowercase: true)
            return "ccr-pi-wrapper-\(base.isEmpty ? "pi" : base)"
        case "kilo":
            let base = ccrSlug(first(id, name, agent), lowercase: true)
            return "ccr-kilo-wrapper-\(base.isEmpty ? "kilo" : base)"
        default:
            return nil
        }
    }

    static func agentDisplayName(for agent: String) -> String {
        switch agent {
        case "opencode": return "OpenCode"
        case "codex": return "Codex"
        case "grok": return "Grok"
        case "kimi": return "Kimi"
        case "pi": return "Pi"
        case "kilo": return "Kilo"
        case "workbuddy": return "Workbuddy"
        case "zcode": return "ZCode"
        default: return agent.isEmpty ? "CLI App" : agent
        }
    }

    /// Enabled non-Claude CLI apps configured in Claude Code Router's profiles.
    func ccrApps() -> [CCRApp] {
        var result: [CCRApp] = []
        var seen = Set<String>()
        for json in ccrConfigValues() {
            guard let data = json.data(using: .utf8),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let profileRoot = root["profile"] as? [String: Any],
                  let profiles = profileRoot["profiles"] as? [[String: Any]] else { continue }
            for entry in profiles {
                let agent = (entry["agent"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                // Claude Code itself is launched through the switcher's settings profiles.
                guard agent != "claude-code", agent != "claude-design" else { continue }
                let enabled = (entry["enabled"] as? Bool) ?? true
                guard enabled else { continue }
                guard let wrapperName = Self.ccrWrapperName(for: entry) else { continue }
                let rawID = (entry["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let rawName = (entry["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let agentName = Self.agentDisplayName(for: agent)
                let name = rawName.isEmpty ? agentName : rawName
                let id = rawID.isEmpty ? (Self.ccrSlug(name, lowercase: true) + "-\(agent)") : rawID
                guard !seen.contains(id) else { continue }
                seen.insert(id)
                result.append(CCRApp(id: id, name: name, agent: agent, wrapper: ccrBinDir.appendingPathComponent(wrapperName)))
            }
        }
        return result
    }

    // MARK: - Claude Code Router database

    private func ccrConfigValues() -> [String] {
        let path = ccrConfigURL.path
        guard FileManager.default.fileExists(atPath: path) else { return [] }
        if let values = readConfigValues(path, flags: SQLITE_OPEN_READONLY) { return values }
        // A WAL database with no -wal file cannot be opened read-only. Everything is then in
        // the main file, so read it as immutable, which also creates nothing next to it.
        guard !FileManager.default.fileExists(atPath: path + "-wal") else { return [] }
        return readConfigValues(ccrConfigURL.absoluteString + "?immutable=1", flags: SQLITE_OPEN_READONLY | SQLITE_OPEN_URI) ?? []
    }

    /// nil means the database could not be read.
    private func readConfigValues(_ name: String, flags: Int32) -> [String]? {
        var db: OpaquePointer?
        // SQLite returns a handle even when opening fails, so always close it.
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(name, &db, flags | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(db, 2000)
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT value_json FROM app_config", -1, &stmt, nil) == SQLITE_OK else { return nil }
        var values: [String] = []
        var status = sqlite3_step(stmt)
        while status == SQLITE_ROW {
            if let text = sqlite3_column_text(stmt, 0) { values.append(String(cString: text)) }
            status = sqlite3_step(stmt)
        }
        return status == SQLITE_DONE ? values : nil
    }

    static func displayName(for id: String) -> (name: String, short: String) {
        switch id {
        case "default": return ("Default Claude Code", "Claude")
        case "lmstudio": return ("LM Studio", "LM Studio")
        case "openrouter": return ("OpenRouter", "OpenRouter")
        case "ccr": return ("Claude Code Router", "Router")
        default:
            let words = id.split(whereSeparator: { $0 == "-" || $0 == "_" }).map { part -> String in
                String(part.prefix(1)).uppercased() + String(part.dropFirst())
            }
            let pretty = words.isEmpty ? id : words.joined(separator: " ")
            return (pretty, pretty)
        }
    }

    var profiles: [Profile] {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: profilesDir, includingPropertiesForKeys: nil)) ?? []
        var found: [Profile] = []
        for url in files {
            let filename = url.lastPathComponent
            guard filename.hasPrefix("settings."), filename.hasSuffix(".json") else { continue }
            let id = String(filename.dropFirst("settings.".count).dropLast(".json".count))
            guard !id.isEmpty, !id.hasPrefix(".") else { continue }
            let names = Self.displayName(for: id)
            found.append(Profile(id: id, name: names.name, shortName: names.short, file: url))
        }
        let order = ["default", "lmstudio", "openrouter", "ccr"]
        found.sort { lhs, rhs in
            let li = order.firstIndex(of: lhs.id) ?? Int.max
            let ri = order.firstIndex(of: rhs.id) ?? Int.max
            if li != ri { return li < ri }
            return lhs.id.localizedCaseInsensitiveCompare(rhs.id) == .orderedAscending
        }
        return found
    }

    private func jsonObject(at url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dict = object as? [String: Any] else { return nil }
        return dict
    }

    /// Settings that say which provider Claude Code talks to. Switching takes them from the
    /// profile; everything else in settings.json stays as it is.
    static let profileKeys: Set<String> = ["env", "apiKeyHelper", "model"]

    /// What identifies the active profile. `model` is left out so that /model does not hide it.
    private func providerSettings(_ dict: [String: Any]) -> NSDictionary {
        let env = dict["env"] as? [String: Any] ?? [:]
        var subset: [String: Any] = ["env": env]
        subset["apiKeyHelper"] = dict["apiKeyHelper"]
        return NSDictionary(dictionary: subset)
    }

    func activeProfile() -> Profile? {
        guard let current = jsonObject(at: settingsURL) else { return nil }
        let wanted = providerSettings(current)
        return profiles.first { profile in
            guard let other = jsonObject(at: profile.file) else { return false }
            return wanted.isEqual(providerSettings(other))
        }
    }

    func activate(_ profile: Profile) throws {
        let data = try Data(contentsOf: profile.file)
        guard var next = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "ClaudeCodeSwitcher", code: 1, userInfo: [NSLocalizedDescriptionKey: "Profile is not a JSON object: \(profile.file.path)"])
        }
        let fm = FileManager.default
        try fm.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        if fm.fileExists(atPath: settingsURL.path) {
            // Back up first: if this fails, settings.json is left untouched.
            let previous = try Data(contentsOf: settingsURL)
            try writePrivate(previous, to: settingsBackupURL)
            if let current = (try? JSONSerialization.jsonObject(with: previous)) as? [String: Any] {
                for (key, value) in current where !Self.profileKeys.contains(key) {
                    next[key] = value
                }
            }
        }
        try writeJSON(next, to: settingsURL)
    }

    private func writePrivate(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    // MARK: - Claude Code Router providers

    static func slugify(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let mapped = lower.map { ch -> Character in
            (ch.isLetter || ch.isNumber || ch == "-" || ch == "_") ? ch : "-"
        }
        var slug = String(mapped).replacingOccurrences(of: "-+", with: "-", options: .regularExpression)
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        return slug
    }

    static func deriveAnthropicBase(_ base: String) -> String {
        var s = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasSuffix("/v1") { s.removeLast(3) }
        return s
    }

    func profileID(forCCRProvider provider: CCRProvider) -> String {
        var slug = Self.slugify(provider.id.isEmpty ? provider.name : provider.id)
        if slug.isEmpty { slug = "provider" }
        if slug == "default" || slug == "ccr" { slug = "provider-\(slug)" }
        return slug
    }

    func ccrProviders() -> [CCRProvider] {
        var result: [CCRProvider] = []
        var seen = Set<String>()
        for json in ccrConfigValues() {
            guard let data = json.data(using: .utf8),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let providers = root["Providers"] as? [[String: Any]] else { continue }
            for entry in providers {
                let name = (entry["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let rawID = (entry["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let id = rawID.isEmpty ? Self.slugify(name) : rawID
                guard !id.isEmpty, !seen.contains(id) else { continue }
                let baseFromCap = (entry["capabilities"] as? [[String: Any]])?
                    .first { ($0["type"] as? String) == "anthropic_messages" }?["baseUrl"] as? String
                let base = baseFromCap?.trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? Self.deriveAnthropicBase(entry["api_base_url"] as? String ?? "")
                let key = entry["api_key"] as? String ?? ""
                var models = (entry["models"] as? [String] ?? []).filter { !$0.isEmpty }
                if models.isEmpty, let known = entry["autoFetchKnownModels"] as? [String],
                   let first = known.first(where: { !$0.isEmpty }) {
                    models = [first]
                }
                seen.insert(id)
                result.append(CCRProvider(id: id, name: name.isEmpty ? id : name, anthropicBaseURL: base, apiKey: key, models: models))
            }
        }
        return result
    }

    private func defaultTemplate() -> [String: Any] {
        for url in [profilesDir.appendingPathComponent("settings.default.json"), settingsURL] {
            if let obj = jsonObject(at: url) {
                var copy = obj
                copy.removeValue(forKey: "apiKeyHelper")
                var env = copy["env"] as? [String: Any] ?? [:]
                env = ["CLAUDE_CODE_PLUGIN_DIRS": env["CLAUDE_CODE_PLUGIN_DIRS"] ?? claudeDir.appendingPathComponent("mods/mods").path]
                copy["env"] = env
                return copy
            }
        }
        return ["env": ["CLAUDE_CODE_PLUGIN_DIRS": claudeDir.appendingPathComponent("mods/mods").path]]
    }

    private func writeJSON(_ dict: [String: Any], to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writePrivate(data, to: url)
    }

    static func applyModel(_ model: String, to env: inout [String: Any]) {
        env["ANTHROPIC_MODEL"] = model
        env["ANTHROPIC_DEFAULT_FABLE_MODEL"] = model
        env["ANTHROPIC_DEFAULT_OPUS_MODEL"] = model
        env["ANTHROPIC_DEFAULT_SONNET_MODEL"] = model
        env["ANTHROPIC_DEFAULT_HAIKU_MODEL"] = model
        env["ANTHROPIC_SMALL_FAST_MODEL"] = model
        env["CLAUDE_CODE_SUBAGENT_MODEL"] = model
    }

    @discardableResult
    func importCCRProvider(_ provider: CCRProvider) throws -> Profile {
        let base = provider.anthropicBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else {
            throw NSError(domain: "ClaudeCodeSwitcher", code: 2, userInfo: [NSLocalizedDescriptionKey: "Provider \(provider.name) has no base URL"])
        }
        let pid = profileID(forCCRProvider: provider)
        let names = Self.displayName(for: pid)
        let fileURL = profilesDir.appendingPathComponent("settings.\(pid).json")
        var dict: [String: Any]
        if let existing = jsonObject(at: fileURL) {
            dict = existing
        } else {
            dict = defaultTemplate()
            var env = dict["env"] as? [String: Any] ?? [:]
            env["CLAUDE_CODE_PLUGIN_DIRS"] = env["CLAUDE_CODE_PLUGIN_DIRS"] ?? claudeDir.appendingPathComponent("mods/mods").path
            env["CLAUDE_CODE_DISABLE_UNKNOWN_MODEL_WINDOW_ENFORCEMENT"] = "1"
            if base.contains("127.0.0.1") || base.contains("localhost") {
                env["NO_PROXY"] = "127.0.0.1,localhost,::1"
                env["no_proxy"] = "127.0.0.1,localhost,::1"
            }
            dict["env"] = env
        }
        var env = dict["env"] as? [String: Any] ?? [:]
        if let model = provider.models.first(where: { !$0.isEmpty }) {
            Self.applyModel(model, to: &env)
        }
        env["ANTHROPIC_BASE_URL"] = base
        env["ANTHROPIC_AUTH_TOKEN"] = provider.apiKey
        env["ANTHROPIC_API_KEY"] = ""
        dict["env"] = env
        dict.removeValue(forKey: "apiKeyHelper")
        try writeJSON(dict, to: fileURL)
        return Profile(id: pid, name: names.name, shortName: names.short, file: fileURL)
    }
}
