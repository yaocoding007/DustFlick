#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="DustFlick"
BUNDLE_ID="io.github.yaocoding007.DustFlick"
APP_VERSION="${APP_VERSION:-1.0.1}"
BUILD_CONFIG="${1:-release}"

DIST_DIR="${APP_DIST_DIR:-$ROOT_DIR/dist}"
CLI_DIR="${CLI_DIR:-$ROOT_DIR/Resources/MoleCLI}"
mkdir -p "$DIST_DIR"
STAGE="$(mktemp -d "$DIST_DIR/.build.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
APP_BUNDLE="$STAGE/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"

echo "[build-app] 1/5 Ensuring bundled Mole CLI exists..."
if [ ! -x "$CLI_DIR/mole" ]; then
  [[ "$CLI_DIR" == "$ROOT_DIR/Resources/MoleCLI" ]] || { echo "Missing CLI in $CLI_DIR" >&2; exit 1; }
  MOLE_VERSION=V1.77.0 bash "$ROOT_DIR/scripts/bundle-mole-cli.sh" "$ROOT_DIR/Resources/MoleCLI"
else
  echo "[build-app] Using existing bundled Mole CLI ($(cat "$CLI_DIR/.bundled_version" 2>/dev/null || echo unknown))"
fi

echo "[build-app] 2/5 Generating AppIcon.icns..."
if [[ ! -f "$ROOT_DIR/Resources/AppIcon.icns" || "$ROOT_DIR/scripts/generate-icon.swift" -nt "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
  swift "$ROOT_DIR/scripts/generate-icon.swift" "$ROOT_DIR/Resources/AppIcon.icns"
fi

echo "[build-app] 3/5 Building SwiftPM executable ($BUILD_CONFIG)..."
cd "$ROOT_DIR"
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
  # Separate SwiftPM build trees avoid overlapping SwiftDriver outputs on CI.
  for arch in arm64 x86_64; do
    args=(-c "$BUILD_CONFIG" --triple "$arch-apple-macosx14.0" --scratch-path "$ROOT_DIR/.build/release-$arch")
    swift build "${args[@]}"
    cp "$(swift build "${args[@]}" --show-bin-path)/$APP_NAME" "$STAGE/$arch"
  done
  BIN_PATH="$STAGE/$APP_NAME"
  lipo -create "$STAGE/arm64" "$STAGE/x86_64" -output "$BIN_PATH"
else
  swift build -c "$BUILD_CONFIG"
  BIN_PATH="$(swift build -c "$BUILD_CONFIG" --show-bin-path)/$APP_NAME"
fi

echo "[build-app] 4/5 Assembling ${APP_NAME}.app bundle..."

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

cp -R "$CLI_DIR" "$RESOURCES_DIR/MoleCLI"
cp "$ROOT_DIR/ThirdParty/Mole/LICENSE" "$RESOURCES_DIR/MoleCLI/LICENSE"
python3 "$ROOT_DIR/scripts/prepare-clean.py" "$RESOURCES_DIR/MoleCLI"
chmod +x "$RESOURCES_DIR/MoleCLI/mole" 2>/dev/null || true
find "$RESOURCES_DIR/MoleCLI/bin" -type f -exec chmod +x {} + 2>/dev/null || true

if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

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
  <string>$APP_NAME</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${APP_VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${APP_VERSION}</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>NSDownloadsFolderUsageDescription</key>
  <string>在你选择扫描下载文件夹或扩展清理时，查找安装包和占用空间的文件。</string>
  <key>NSDesktopFolderUsageDescription</key>
  <string>在你选择扫描桌面或扩展清理时，查找安装包和占用空间的文件。</string>
  <key>NSDocumentsFolderUsageDescription</key>
  <string>在你选择扫描文稿或扩展清理时，查找安装包和占用空间的文件。</string>
  <key>NSAppleMusicUsageDescription</key>
  <string>扩展清理可能检查音乐应用的缓存。拒绝访问不影响常规扫描。</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>$APP_NAME 需要授权以便在需要管理员权限时执行系统清理和优化维护。</string>
</dict>
</plist>
EOF

echo "[build-app] 5/5 Signing and verifying $APP_NAME.app..."
IDENTITY="${CODE_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -v -p codesigning | awk '/"Apple Development:/ { count++; id=$2 } END { if (count==1) print id }')"
fi
if [[ -z "$IDENTITY" || "$IDENTITY" == "-" ]]; then
  echo "[build-app] WARNING: ad-hoc signature. macOS may ask again after rebuilding. Set CODE_SIGN_IDENTITY to a stable signing identity." >&2
  IDENTITY="-"
fi
for tool in status-go analyze-go; do
  codesign --force --sign "$IDENTITY" "$RESOURCES_DIR/MoleCLI/bin/$tool"
done
codesign --force --sign "$IDENTITY" "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

# Replacing a live executable breaks macOS privacy identity checks for that process.
DEST="$DIST_DIR/$APP_NAME.app"
is_running() {
  ps -axo command= | awk -v exe="$1/Contents/MacOS/$APP_NAME" '$0 == exe || index($0, exe " ") == 1 {found=1} END {exit !found}'
}
if is_running "$DEST"; then
  echo "[build-app] $APP_NAME is running. Staging the update separately." >&2
  DEST="$DIST_DIR/Next/$APP_NAME.app"
  mkdir -p "$DIST_DIR/Next"
fi
if is_running "$DEST"; then
  echo "Quit $DEST before rebuilding." >&2
  exit 1
fi
if [[ -e "$DEST" ]]; then mv "$DEST" "$STAGE/previous.app"; fi
if ! mv "$APP_BUNDLE" "$DEST"; then
  if [[ -e "$STAGE/previous.app" ]]; then mv "$STAGE/previous.app" "$DEST"; fi
  exit 1
fi
echo "Built successfully: $DEST"
