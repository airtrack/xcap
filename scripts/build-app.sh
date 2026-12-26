#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="xcap"
BUNDLE_ID="com.xcap.app"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

SWIFT_SCRIPT_FLAGS=()
SWIFT_BUILD_FLAGS=()
if [[ -n "${XCAP_SANDBOX_CACHE:-}" ]]; then
    SWIFT_SCRIPT_FLAGS+=(-module-cache-path "${XCAP_SANDBOX_CACHE}/swift-mc")
    SWIFT_BUILD_FLAGS+=(--disable-sandbox)
fi

echo "==> Building release binary..."
swift build --package-path "$ROOT_DIR" -c release "${SWIFT_BUILD_FLAGS[@]}" --product "$APP_NAME"
BIN_PATH="$(swift build --package-path "$ROOT_DIR" -c release "${SWIFT_BUILD_FLAGS[@]}" --show-bin-path)/$APP_NAME"

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Packaging/Info.plist" "$CONTENTS_DIR/Info.plist"
cp -R "$ROOT_DIR/Packaging/Resources/"* "$RESOURCES_DIR/"
printf 'APPL????' > "$CONTENTS_DIR/PkgInfo"

echo "==> Generating AppIcon.icns from AppIcon.svg..."
swift "${SWIFT_SCRIPT_FLAGS[@]}" "$ROOT_DIR/scripts/generate-icon.swift" \
    "$ROOT_DIR/Packaging/AppIcon.svg" \
    "$RESOURCES_DIR/AppIcon.icns"

SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    echo "==> Ad-hoc code signing $APP_BUNDLE (stable identifier requirement)..."
    codesign --force --deep --sign - \
        --identifier "$BUNDLE_ID" \
        -r="designated => identifier \"$BUNDLE_ID\"" \
        "$APP_BUNDLE"
else
    echo "==> Code signing $APP_BUNDLE with identity '$SIGN_IDENTITY'..."
    codesign --force --deep --sign "$SIGN_IDENTITY" \
        --identifier "$BUNDLE_ID" \
        "$APP_BUNDLE"
fi

echo "==> Built: $APP_BUNDLE"
