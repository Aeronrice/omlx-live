#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
MODE="${1:-run}"
NAME="OMLXLive"
IDENTIFIER="io.github.aeronrice.omlx-live"
VERSION="1.1.2"
CONFIGURATION=debug
OUTPUT="$ROOT/dist"
case "$MODE" in
  --package)
    [[ "$(uname -m)" == arm64 ]] || { echo "Package on Apple silicon." >&2; exit 1; }
    mkdir -p "$ROOT/work"
    OUTPUT="$(mktemp -d "$ROOT/work/package.XXXXXXXX")"
    trap 'rm -rf "$OUTPUT"' EXIT
    CONFIGURATION=release ;;
  --deliver) OUTPUT="$ROOT/outputs/v$VERSION"; CONFIGURATION=release ;;
  run|--debug|--logs|--telemetry|--verify) ;;
  *) echo "Usage: $0 [run|--debug|--logs|--telemetry|--verify|--deliver|--package]" >&2; exit 2 ;;
esac
APP="$OUTPUT/oMLX Live.app"
CONTENTS="$APP/Contents"
BINARY="$CONTENTS/MacOS/$NAME"
# Stop only an app launched from this checkout, never oMLX or a user's other CLI.
if [[ "$MODE" != --package ]]; then
    for pid in $(pgrep -x "$NAME" || true); do
        path=$(ps -p "$pid" -o comm= || true)
        if [[ "$path" == "$BINARY" ]]; then
            kill -TERM "$pid"
            for _ in {1..30}; do
                if ! kill -0 "$pid" 2>/dev/null; then break; fi
                sleep .1
            done
            if kill -0 "$pid" 2>/dev/null; then echo "App is still running. Quit it first." >&2; exit 1; fi
        fi
    done
fi
mkdir -p "$ROOT/work"
export CLANG_MODULE_CACHE_PATH="$ROOT/work/ModuleCache"
FLAGS=(-c "$CONFIGURATION" --scratch-path "$ROOT/work/build" --cache-path "$ROOT/work/swiftpm-cache")
if [[ "$CONFIGURATION" == release ]]; then
    FLAGS+=(-Xswiftc -gnone)
fi
swift build "${FLAGS[@]}" --product "$NAME"
BUILD="$(swift build "${FLAGS[@]}" --show-bin-path)"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
install -m 755 "$BUILD/$NAME" "$BINARY"
if [[ "$CONFIGURATION" == release ]]; then
    /usr/bin/strip -S -x "$BINARY"
fi
install -m 644 LICENSE Resources/AppIcon.icns Resources/omlx-live Sources/LiveCore/GradeRules.json "$CONTENTS/Resources/"
cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>oMLX Live</string>
    <key>CFBundleDisplayName</key><string>oMLX Live</string>
    <key>CFBundleExecutable</key><string>$NAME</string>
    <key>CFBundleIdentifier</key><string>$IDENTIFIER</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>4</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon.icns</string>
    <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
plutil -lint "$CONTENTS/Info.plist"
codesign --force --sign - --options runtime --timestamp=none "$APP"
codesign --verify --strict --verbose=2 "$APP"
if [[ "$MODE" == --package ]]; then
    python3 -I -B script/archive.py "$APP" "$ROOT/outputs/v$VERSION"
    exit 0
fi
if [[ "$MODE" == --debug ]]; then exec lldb -- "$BINARY"; fi
/usr/bin/open -n "$APP"
case "$MODE" in
  --logs) exec /usr/bin/log stream --info --style compact --predicate "process == \"$NAME\"" ;;
  --telemetry) exec /usr/bin/log stream --info --style compact --predicate "subsystem == \"$IDENTIFIER\"" ;;
  --verify|--deliver)
    sleep 2
    pgrep -x "$NAME" >/dev/null
    for pid in $(pgrep -x "$NAME"); do
        if [[ "$(ps -p "$pid" -o comm=)" == "$BINARY" ]]; then echo "Verified $APP (PID $pid)"; exit 0; fi
    done
    echo "Expected process path missing: $BINARY" >&2; exit 1 ;;
esac
