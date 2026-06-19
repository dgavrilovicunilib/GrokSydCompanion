#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h}"
APP="$ROOT/GrokSydCompanion-v2.app"
MACOS="$APP/Contents/MacOS"
SOURCE="$MACOS/GrokSyd.swift"
DIST="$ROOT/dist"
BUILD_DIR="$(mktemp -d /tmp/groksyd-v2-release.XXXXXX)"

cleanup() {
  rm -rf "$BUILD_DIR"
}
trap cleanup EXIT

swiftc -O -target x86_64-apple-macos12.0 \
  -framework Cocoa -framework Foundation \
  "$SOURCE" -o "$BUILD_DIR/GrokSyd-x86_64"

swiftc -O -target arm64-apple-macos12.0 \
  -framework Cocoa -framework Foundation \
  "$SOURCE" -o "$BUILD_DIR/GrokSyd-arm64"

lipo -create \
  "$BUILD_DIR/GrokSyd-x86_64" \
  "$BUILD_DIR/GrokSyd-arm64" \
  -output "$BUILD_DIR/GrokSyd"

cp "$BUILD_DIR/GrokSyd-x86_64" "$MACOS/GrokSyd-x86_64"
cp "$BUILD_DIR/GrokSyd-arm64" "$MACOS/GrokSyd-arm64"
cp "$BUILD_DIR/GrokSyd" "$MACOS/GrokSyd"

codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

mkdir -p "$DIST"
rm -f "$DIST/GrokSydCompanion-v2-macOS-universal.zip"
ditto -c -k --sequesterRsrc --keepParent \
  "$APP" "$DIST/GrokSydCompanion-v2-macOS-universal.zip"

echo "Created: $DIST/GrokSydCompanion-v2-macOS-universal.zip"

