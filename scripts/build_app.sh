#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="DataStock"
APP_DIR="$ROOT_DIR/build/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
LAUNCH_AGENTS_DIR="$CONTENTS_DIR/Library/LaunchAgents"
SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk"

mkdir -p "$ROOT_DIR/.build/module-cache" "$ROOT_DIR/.build/swiftpm-cache"

if [[ -d "$SDK_PATH" ]]; then
    export SDKROOT="$SDK_PATH"
fi
export CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/module-cache"

swift build \
    -c release \
    --disable-sandbox \
    --cache-path "$ROOT_DIR/.build/swiftpm-cache"

BIN_DIR="$(swift build -c release --disable-sandbox --cache-path "$ROOT_DIR/.build/swiftpm-cache" --show-bin-path)"

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$LAUNCH_AGENTS_DIR"
cp "$BIN_DIR/$APP_NAME" "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
cp "$ROOT_DIR/Resources/DataStockIcon.png" "$RESOURCES_DIR/DataStockIcon.png"
cp "$ROOT_DIR/Resources/LaunchAgents/com.maximejansen.DataStock.LaunchAtLogin.plist" "$LAUNCH_AGENTS_DIR/com.maximejansen.DataStock.LaunchAtLogin.plist"
chmod +x "$MACOS_DIR/$APP_NAME"

if command -v codesign >/dev/null 2>&1; then
    codesign --force --deep --sign - "$APP_DIR" >/dev/null
fi

echo "$APP_DIR"
