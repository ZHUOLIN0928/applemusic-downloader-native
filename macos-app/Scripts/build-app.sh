#!/usr/bin/env bash
set -euo pipefail

# Native SwiftUI macOS .app & DMG packager for Apple Music Downloader Native.
# Keeps all build caches on the repository volume (never pollutes ~ on small SSDs).

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
MACOS_APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$MACOS_APP_DIR/.." && pwd)"

APP_NAME="Apple Music Downloader Native"
EXECUTABLE_NAME="AMDLApp"
BUNDLE_ID="io.github.andrew05213.applemusicdownloader.macos"
VERSION="$(node -p 'require("./package.json").version' < /dev/null 2>/dev/null || python3 -c "import json; print(json.load(open('$REPO_ROOT/package.json'))['version'])")"
CONFIG="release"
MAKE_DMG=0
RUNTIME_DIR=""
OUT_DIR="$REPO_ROOT/.artifacts/macos-native"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug) CONFIG="debug"; shift ;;
    --release) CONFIG="release"; shift ;;
    --dmg) MAKE_DMG=1; shift ;;
    --runtime-dir) RUNTIME_DIR="$2"; shift 2 ;;
    --output-dir) OUT_DIR="$2"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

export GOMODCACHE="${GOMODCACHE:-$REPO_ROOT/.tmp-v2-native/development/go-mod-cache}"
export GOCACHE="${GOCACHE:-$REPO_ROOT/.tmp-v2-native/development/go-build-cache}"
GO_BIN="${GO_BIN:-go}"
if ! command -v "$GO_BIN" >/dev/null 2>&1; then
  echo "Go toolchain not found. Install Go 1.25.0 or set GO_BIN/PATH." >&2
  exit 1
fi

echo "==> Checking Apple UI hygiene gate"
python3 "$MACOS_APP_DIR/Scripts/check-ui-hygiene.py"

echo "==> Building SwiftUI app ($CONFIG)"
swift build --package-path "$MACOS_APP_DIR" -c "$CONFIG" --product "$EXECUTABLE_NAME"
SWIFT_BIN_DIR="$(swift build --package-path "$MACOS_APP_DIR" -c "$CONFIG" --show-bin-path)"
SWIFT_BIN="$SWIFT_BIN_DIR/$EXECUTABLE_NAME"
test -x "$SWIFT_BIN"

APP_BUNDLE="$OUT_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
RESOURCES="$CONTENTS/Resources"
rm -rf "$APP_BUNDLE"
mkdir -p "$CONTENTS/MacOS" "$RESOURCES/bin"

echo "==> Building Go backend binaries (darwin/arm64, v$VERSION)"
CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 "$GO_BIN" -C "$REPO_ROOT/apple-music-downloader" build \
  -mod=readonly -trimpath -buildvcs=false \
  -ldflags="-s -w -X github.com/Andrew05213/applemusic_downloader/internal/buildinfo.Version=$VERSION" \
  -o "$RESOURCES/bin/amdl-service" .
CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 "$GO_BIN" -C "$REPO_ROOT/apple-music-downloader" build \
  -mod=readonly -trimpath -buildvcs=false \
  -ldflags="-s -w -X main.version=$VERSION" \
  -o "$RESOURCES/bin/amdl-desktop" ./cmd/amdl-desktop

cp "$SWIFT_BIN" "$CONTENTS/MacOS/$EXECUTABLE_NAME"
chmod 0755 "$CONTENTS/MacOS/$EXECUTABLE_NAME"

if [[ -f "$MACOS_APP_DIR/Resources/AppIcon.icns" ]]; then
  cp "$MACOS_APP_DIR/Resources/AppIcon.icns" "$RESOURCES/AppIcon.icns"
elif [[ -f "$REPO_ROOT/src/assets/app-icon.png" ]] && command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
  echo "==> Generating AppIcon.icns from src/assets/app-icon.png"
  ICONSET_DIR="$OUT_DIR/.AppIcon.iconset"
  rm -rf "$ICONSET_DIR"
  mkdir -p "$ICONSET_DIR"
  for px in 16 32 128 256 512; do
    px2=$((px * 2))
    sips -z "$px" "$px" "$REPO_ROOT/src/assets/app-icon.png" --out "$ICONSET_DIR/icon_${px}x${px}.png" >/dev/null
    sips -z "$px2" "$px2" "$REPO_ROOT/src/assets/app-icon.png" --out "$ICONSET_DIR/icon_${px}x${px}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES/AppIcon.icns"
  rm -rf "$ICONSET_DIR"
fi

# Embed license notices
for doc in LICENSE NOTICE NATIVE-LOCAL-NOTICE.md; do
  if [[ -f "$REPO_ROOT/$doc" ]]; then
    cp "$REPO_ROOT/$doc" "$RESOURCES/$doc"
  fi
done

# Optionally embed pre-staged audio-tools and native-runtime (QEMU + ARM64 guest)
if [[ -n "$RUNTIME_DIR" ]]; then
  if [[ -d "$RUNTIME_DIR/bin/audio-tools" ]]; then
    ditto "$RUNTIME_DIR/bin/audio-tools" "$RESOURCES/bin/audio-tools"
  fi
  if [[ -d "$RUNTIME_DIR/native-runtime" ]]; then
    ditto "$RUNTIME_DIR/native-runtime" "$RESOURCES/native-runtime"
  fi
fi

# Bundle Info.plist
cat > "$CONTENTS/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh_CN</string>
  <key>CFBundleDisplayName</key>
  <string>$APP_NAME</string>
  <key>CFBundleExecutable</key>
  <string>$EXECUTABLE_NAME</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>$VERSION</string>
  <key>CFBundleVersion</key>
  <string>$VERSION</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.music</string>
  <key>LSMinimumSystemVersion</key>
  <string>26.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>NSSupportsAutomaticGraphicsSwitching</key>
  <true/>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
  </dict>
</dict>
</plist>
EOF

echo "==> Ad-hoc signing binaries and app bundle (preserving sealed runtime hashes)"
codesign --force --sign - "$RESOURCES/bin/amdl-service"
codesign --force --sign - "$RESOURCES/bin/amdl-desktop"
codesign --force --sign - "$CONTENTS/MacOS/$EXECUTABLE_NAME"
codesign --force --sign - "$APP_BUNDLE"
codesign --verify --strict "$APP_BUNDLE"

echo "==> Built app bundle: $APP_BUNDLE"
du -sh "$APP_BUNDLE"

if [[ "$MAKE_DMG" -eq 1 ]]; then
  DMG_STAGE="$OUT_DIR/.dmg-stage"
  DMG_NAME="AppleMusicDownloader-$VERSION-macOS-arm64-SwiftUI.dmg"
  DMG_PATH="$OUT_DIR/$DMG_NAME"
  rm -rf "$DMG_STAGE" "$DMG_PATH" "$DMG_PATH.sha256"
  mkdir -p "$DMG_STAGE"
  ditto "$APP_BUNDLE" "$DMG_STAGE/$APP_NAME.app"
  ln -s /Applications "$DMG_STAGE/Applications"
  hdiutil create -quiet -fs HFS+ -format UDZO -volname "Apple Music Downloader" -srcfolder "$DMG_STAGE" "$DMG_PATH"
  hdiutil verify "$DMG_PATH"
  rm -rf "$DMG_STAGE"
  (cd "$OUT_DIR" && shasum -a 256 "$DMG_NAME" > "$DMG_NAME.sha256")
  echo "==> Built DMG: $DMG_PATH"
  cat "$DMG_PATH.sha256"
fi
