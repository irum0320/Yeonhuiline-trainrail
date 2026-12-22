#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$SCRIPT_DIR/build"
OUT_XCFW="$ROOT_DIR/WireGuardBridge.xcframework"

rm -rf "$BUILD_DIR" "$OUT_XCFW"
mkdir -p "$BUILD_DIR/headers"

cd "$SCRIPT_DIR"
go mod tidy

SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
CLANG_BIN="$(xcrun --sdk iphoneos --find clang)"
export CGO_ENABLED=1
export GOOS=ios
export GOARCH=arm64
export CC="$CLANG_BIN -isysroot $SDK_PATH -arch arm64 -miphoneos-version-min=17.0"
export CGO_CFLAGS="-isysroot $SDK_PATH -arch arm64 -miphoneos-version-min=17.0"
export CGO_LDFLAGS="-isysroot $SDK_PATH -arch arm64 -miphoneos-version-min=17.0"

echo "Building Go c-archive for ios/arm64..."
go build -buildmode=c-archive -trimpath -ldflags="-s -w" -o "$BUILD_DIR/libwgbridge.a" .

cp "$BUILD_DIR/libwgbridge.h" "$BUILD_DIR/headers/WireGuardBridge.h"
cat > "$BUILD_DIR/headers/module.modulemap" << 'EOF'
module WireGuardBridge {
    header "WireGuardBridge.h"
    export *
}
EOF

echo "Creating WireGuardBridge.xcframework..."
xcodebuild -create-xcframework \
  -library "$BUILD_DIR/libwgbridge.a" \
  -headers "$BUILD_DIR/headers" \
  -output "$OUT_XCFW"

echo "Successfully built $OUT_XCFW"
