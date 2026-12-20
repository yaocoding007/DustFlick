#!/bin/bash
# Build a standalone universal release without touching a running app or developer CLI.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
VERSION="${1:-1.0.2}"
if [[ ! "$VERSION" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  echo "Expected a numeric release version such as 1.0.2" >&2
  exit 2
fi

mkdir -p dist
WORK="$(mktemp -d "$ROOT/dist/.package.XXXXXXXX")"
MOUNT="$WORK/mount"
cleanup() {
  if [[ -f "$WORK/attached" ]]; then
    hdiutil detach "$MOUNT" || return 1
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT
CLI="$WORK/MoleCLI"
mkdir -p "$CLI" "$WORK/image" "$MOUNT"
BASE=https://github.com/tw93/Mole
TAG=V1.77.0

# Release builds only use the reviewed upstream archives, never a local hot update.
download() {
  curl --fail --silent --show-error --location --retry 3 --connect-timeout 20 --max-time 180 \
    --proto '=https' --proto-redir '=https' "$1" -o "$WORK/$2"
  (cd "$WORK" && printf '%s  %s\n' "$3" "$2" | shasum -a 256 -c -)
}

download "$BASE/archive/refs/tags/$TAG.tar.gz" source.tar.gz \
  c930163dd266ba2f9d368ec287237d48eba7fb37b56102e72c2e7861bcdbcee5
download "$BASE/releases/download/$TAG/binaries-darwin-arm64.tar.gz" arm64.tar.gz \
  8c66dbaf9dbfa4315f7d38e9f7bf685559654b44367c9f2b38f62d6a5d0ece0e
download "$BASE/releases/download/$TAG/binaries-darwin-amd64.tar.gz" amd64.tar.gz \
  36b1424de97da9074980983963319913ef3f7d1faeea1f6ebf83b0a7b13e33b2
PREFIX="Mole-${TAG#V}"
tar -xzf "$WORK/source.tar.gz" -C "$CLI" --strip-components=1 \
  "$PREFIX/mole" "$PREFIX/bin" "$PREFIX/lib"
printf '%s\n' "$TAG" > "$CLI/.bundled_version"
ln -s mole "$CLI/mo"
chmod +x "$CLI/mole"
for arch in arm64 amd64; do
  tar -xzf "$WORK/$arch.tar.gz" -C "$WORK" "status-darwin-$arch" "analyze-darwin-$arch"
done
for tool in analyze status; do
  lipo -create "$WORK/$tool-darwin-arm64" "$WORK/$tool-darwin-amd64" -output "$CLI/bin/$tool-go"
done

APP_VERSION="$VERSION" CLI_DIR="$CLI" APP_DIST_DIR="$WORK/app" UNIVERSAL=1 \
  bash scripts/build-app.sh release
ditto "$WORK/app/DustFlick.app" "$WORK/image/DustFlick.app"
ln -s /Applications "$WORK/image/Applications"
cp LICENSE "$WORK/image/LICENSE.txt"
DMG=DustFlick.dmg
# Leave headroom for HFS+ metadata. Disk Arbitration can briefly hold the
# temporary volume busy while creating an image on a shared build host.
for attempt in 1 2 3; do
  if hdiutil create -ov -volname DustFlick -size 128m -srcfolder "$WORK/image" \
      -fs HFS+ -format UDZO -imagekey zlib-level=9 "$WORK/$DMG"; then
    break
  fi
  # A failed create can leave its temporary image attached without a mount point.
  python3 - "$WORK/$DMG" <<'PYTHON'
import os, plistlib, subprocess, sys
images = plistlib.loads(subprocess.check_output(["hdiutil", "info", "-plist"]))["images"]
for image in images:
    if os.path.realpath(image.get("image-path", "")) == os.path.realpath(sys.argv[1]):
        entries = image.get("system-entities", [])
        if entries and not any(entry.get("mount-point") for entry in entries):
            subprocess.run(["hdiutil", "detach", entries[0]["dev-entry"]], check=True)
PYTHON
  [[ $attempt -lt 3 ]] || exit 1
  sleep "$((attempt * 3))"
done
hdiutil verify "$WORK/$DMG"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$MOUNT" "$WORK/$DMG"
touch "$WORK/attached"
APP="$MOUNT/DustFlick.app/Contents"
[[ "$(readlink "$MOUNT/Applications")" == /Applications ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Info.plist")" == "$VERSION" ]]
codesign --verify --deep --strict "$MOUNT/DustFlick.app"
for bin in "$APP/MacOS/DustFlick" "$APP/Resources/MoleCLI/bin/"{status-go,analyze-go}; do
  lipo "$bin" -verify_arch arm64 x86_64
  codesign --verify --strict --all-architectures "$bin"
done
hdiutil detach "$MOUNT"
rm "$WORK/attached"
(cd "$WORK" && shasum -a 256 "$DMG" > "$DMG.sha256")
mv "$WORK/$DMG" "$WORK/$DMG.sha256" dist/
echo "Verified dist/$DMG for DustFlick $VERSION (arm64 + x86_64)"
