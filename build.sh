#!/bin/zsh
# Builds "build/Claude Code Switcher.app". Pass --install to also copy it to /Applications.
set -euo pipefail
ROOT="${0:A:h}"
APP_NAME="Claude Code Switcher"
APP_DIR="$ROOT/build/$APP_NAME.app"
CONTENTS="$APP_DIR/Contents"

rm -rf "$APP_DIR"
mkdir -p "$CONTENTS/MacOS"
cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"

swiftc -O -swift-version 5 -parse-as-library \
  -target arm64-apple-macos13.0 \
  -framework SwiftUI -framework AppKit -lsqlite3 \
  "$ROOT"/Sources/*.swift \
  -o "$CONTENTS/MacOS/$APP_NAME"

codesign --force --sign - "$APP_DIR"
echo "Built $APP_DIR"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf "/Applications/$APP_NAME.app"
  ditto "$APP_DIR" "/Applications/$APP_NAME.app"
  echo "Installed /Applications/$APP_NAME.app"
fi
