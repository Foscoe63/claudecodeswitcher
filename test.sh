#!/bin/zsh
# Runs the ProfileStore tests against fake fixtures in a temporary folder.
set -euo pipefail
ROOT="${0:A:h}"
TMP=$(mktemp -d "${TMPDIR:-/private/tmp}/ccswitcher-test.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

cp -R "$ROOT/Tests/Fixtures/profiles" "$TMP/profiles"
cp "$TMP/profiles/settings.ccr.json" "$TMP/settings.json"

python3 -I - "$TMP/ccr.sqlite" "$TMP/bin" <<'PY'
import json, os, sqlite3, sys
con = sqlite3.connect(sys.argv[1])
con.execute("CREATE TABLE app_config (key TEXT PRIMARY KEY, value_json TEXT NOT NULL, updated_at TEXT NOT NULL)")
config = {
    "Providers": [
        {
            "id": "testprov",
            "name": "Test Provider",
            "api_base_url": "http://127.0.0.1:9999/v1",
            "api_key": "sk-test-key",
            "models": ["test-model"],
            "capabilities": [{"type": "anthropic_messages", "baseUrl": "http://127.0.0.1:9999"}]
        },
        {
            "id": "openrouter",
            "name": "OpenRouter",
            "api_base_url": "https://openrouter.ai/api/v1",
            "api_key": "sk-or-updated",
            "models": ["some/model"],
            "capabilities": [{"type": "anthropic_messages", "baseUrl": "https://openrouter.ai/api"}]
        }
    ],
    "profile": {
        "profiles": [
            {"id": "default-claude-code", "name": "Claude Code", "agent": "claude-code", "enabled": True},
            {"id": "default-codex", "name": "Codex", "agent": "codex", "enabled": True, "providerId": "claude-code-router"},
            {"id": "default-opencode", "name": "OpenCode", "agent": "opencode", "enabled": True},
            {"id": "off-opencode", "name": "Off OpenCode", "agent": "opencode", "enabled": False}
        ]
    }
}
con.execute("INSERT INTO app_config VALUES ('default', ?, '2026-12-29T00:00:00Z')", (json.dumps(config),))
con.commit()
bin_dir = sys.argv[2]
os.makedirs(bin_dir, exist_ok=True)
for name in ("ccr-codex-cli-stdio-default-codex", "ccr-opencode-wrapper-default-opencode"):
    p = os.path.join(bin_dir, name)
    open(p, "w").write("#!/bin/sh\n")
    os.chmod(p, 0o700)
PY

swiftc -swift-version 5 -lsqlite3 -o "$TMP/switcher-test" "$ROOT/Sources/ProfileStore.swift" "$ROOT/Tests/main.swift"
"$TMP/switcher-test" "$TMP" "$TMP/ccr.sqlite"
