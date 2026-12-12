#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="CleanMac"
CONFIG="release"
BUILD_DIR="build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
BIN_DIR="$(swift build -c "$CONFIG" --product "$APP_NAME" --show-bin-path)"
BIN_PATH="$BIN_DIR/$APP_NAME"

echo "▸ Build $APP_NAME ($CONFIG)…"
swift build -c "$CONFIG" --product "$APP_NAME"

echo "▸ Menyiapkan bundle…"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP_DIR/Contents/Info.plist"

# Icon (opsional): dibuat dari Resources/AppIconSource.jpg lalu dipakai ulang.
if [ ! -f Resources/AppIcon.icns ] && [ -f Resources/AppIconSource.jpg ] && [ -f Tools/GenerateIcon.swift ]; then
    echo "▸ Membuat ikon…"
    if swift Tools/GenerateIcon.swift Resources/AppIconSource.jpg "$BUILD_DIR/icon-1024.png" >/dev/null 2>&1; then
        ICONSET="$BUILD_DIR/AppIcon.iconset"
        rm -rf "$ICONSET"
        mkdir -p "$ICONSET"
        for size in 16 32 128 256 512; do
            sips -z "$size" "$size" "$BUILD_DIR/icon-1024.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
            sips -z "$((size * 2))" "$((size * 2))" "$BUILD_DIR/icon-1024.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
        done
        iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
        rm -rf "$ICONSET"
    fi
fi
if [ -f Resources/AppIcon.icns ]; then
    cp Resources/AppIcon.icns "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

# Ad-hoc signature so macOS treats the bundle as a stable app.
codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true

echo "▸ Selesai: $APP_DIR"

case "${1:-}" in
    run)
        open "$APP_DIR"
        ;;
    install)
        pkill -x "$APP_NAME" 2>/dev/null || true
        rm -rf "/Applications/$APP_NAME.app"
        cp -R "$APP_DIR" /Applications/
        open "/Applications/$APP_NAME.app"
        echo "▸ Terpasang di /Applications/$APP_NAME.app"
        echo "  Aktifkan \"Jalankan saat login\" dari dalam app."
        ;;
    *)
        echo "  Jalankan: ./build.sh run"
        echo "  Pasang  : ./build.sh install"
        ;;
esac
