#!/usr/bin/env bash
set -euo pipefail

# Bundles the official tw93/Mole CLI + Go helper binaries into Resources/MoleCLI
# so DustFlick.app works completely out-of-the-box with zero external dependencies.
# Rate-limit proof: avoids api.github.com rate limits by using release redirects,
# direct CDN download URLs, and Homebrew bottle fallback.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_DIR="${1:-$ROOT_DIR/Resources/MoleCLI}"
VERSION="${MOLE_VERSION:-V1.77.0}"

ARCH_RAW="$(uname -m)"
case "$ARCH_RAW" in
  arm64|aarch64) ARCH="arm64" ;;
  x86_64)        ARCH="amd64" ;;
  *) echo "Unsupported architecture: $ARCH_RAW" >&2; exit 1 ;;
esac

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

resolve_latest_tag() {
  # 1) Try GitHub redirect (no API rate limit)
  local final_url
  final_url="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/tw93/Mole/releases/latest" 2>/dev/null || true)"
  if [[ "$final_url" == *"/releases/tag/"* ]]; then
    echo "${final_url##*/releases/tag/}"
    return 0
  fi

  # 2) Fallback: Homebrew formulae JSON API
  local brew_tag
  brew_tag="$(curl -fsSL "https://formulae.brew.sh/api/formula/mole.json" 2>/dev/null | python3 -c '
import json, sys, re
d = json.load(sys.stdin)
url = d.get("urls", {}).get("stable", {}).get("url", "")
m = re.search(r"/tags/([^/]+)\.tar\.gz$", url)
if m:
    print(m.group(1))
else:
    v = d.get("versions", {}).get("stable", "")
    if v:
        print("V" + v)
' 2>/dev/null || true)"
  if [ -n "$brew_tag" ]; then
    echo "$brew_tag"
    return 0
  fi

  return 1
}

try_homebrew_bottle() {
  if ! command -v brew >/dev/null 2>&1; then
    return 1
  fi
  echo "[bundle-mole-cli] Trying Homebrew bottle extraction..."
  local bottle_path
  brew fetch --quiet mole >/dev/null 2>&1 || return 1
  bottle_path="$(brew --cache mole 2>/dev/null || true)"
  if [ ! -f "$bottle_path" ]; then
    return 1
  fi
  mkdir -p "$TMP_DIR/bottle"
  tar -xzf "$bottle_path" -C "$TMP_DIR/bottle"
  local pkg_root
  pkg_root="$(find "$TMP_DIR/bottle/mole" -maxdepth 1 -mindepth 1 -type d | head -n 1 || true)"
  if [ -z "$pkg_root" ]; then
    return 1
  fi

  local ver
  ver="$(basename "$pkg_root")"
  rm -rf "$TARGET_DIR"
  mkdir -p "$TARGET_DIR/bin" "$TARGET_DIR/lib"

  if [ -d "$pkg_root/libexec/bin" ]; then
    cp -R "$pkg_root/libexec/bin/"* "$TARGET_DIR/bin/" 2>/dev/null || true
  fi
  if [ -d "$pkg_root/libexec/lib" ]; then
    cp -R "$pkg_root/libexec/lib/"* "$TARGET_DIR/lib/" 2>/dev/null || true
  fi
  if [ -f "$pkg_root/bin/mole" ]; then
    cp "$pkg_root/bin/mole" "$TARGET_DIR/mole"
    # Rewrite hardcoded Homebrew libexec SCRIPT_DIR back to dynamic self-relative SCRIPT_DIR
    python3 -c '
import sys, re
p = sys.argv[1]
txt = open(p, "r", encoding="utf-8").read()
txt = re.sub(
    r"^SCRIPT_DIR=.*$",
    "SCRIPT_DIR=\"$(cd \"$(dirname \"${BASH_SOURCE[0]}\")\" && pwd)\"",
    txt,
    count=1,
    flags=re.MULTILINE,
)
open(p, "w", encoding="utf-8").write(txt)
' "$TARGET_DIR/mole"
    chmod +x "$TARGET_DIR/mole"
    ln -sf "mole" "$TARGET_DIR/mo"
  else
    return 1
  fi

  find "$TARGET_DIR/bin" -type f -exec chmod +x {} + 2>/dev/null || true
  echo "V${ver}" > "$TARGET_DIR/.bundled_version"
  echo "[bundle-mole-cli] Extracted from Homebrew bottle: V${ver}"
  return 0
}

if [ "$VERSION" = "latest" ]; then
  TAG_NAME="$(resolve_latest_tag || true)"
else
  TAG_NAME="$VERSION"
fi

if [ -n "$TAG_NAME" ]; then
  echo "[bundle-mole-cli] Resolved tag: $TAG_NAME (arch: $ARCH)"
  SOURCE_URL="https://github.com/tw93/Mole/archive/refs/tags/${TAG_NAME}.tar.gz"
  BINARIES_URL="https://github.com/tw93/Mole/releases/download/${TAG_NAME}/binaries-darwin-${ARCH}.tar.gz"

  if curl -fsSL -L "$SOURCE_URL" -o "$TMP_DIR/source.tar.gz" 2>/dev/null; then
    mkdir -p "$TMP_DIR/src"
    tar -xzf "$TMP_DIR/source.tar.gz" -C "$TMP_DIR/src" --strip-components=1

    rm -rf "$TARGET_DIR"
    mkdir -p "$TARGET_DIR/bin" "$TARGET_DIR/lib"

    cp "$TMP_DIR/src/mole" "$TARGET_DIR/mole"
    chmod +x "$TARGET_DIR/mole"
    ln -sf "mole" "$TARGET_DIR/mo"

    [ -d "$TMP_DIR/src/bin" ] && cp -R "$TMP_DIR/src/bin/"* "$TARGET_DIR/bin/" 2>/dev/null || true
    [ -d "$TMP_DIR/src/lib" ] && cp -R "$TMP_DIR/src/lib/"* "$TARGET_DIR/lib/" 2>/dev/null || true

    echo "[bundle-mole-cli] Downloading prebuilt Darwin ${ARCH} Go binaries..."
    if curl -fsSL -L "$BINARIES_URL" -o "$TMP_DIR/binaries.tar.gz" 2>/dev/null; then
      mkdir -p "$TMP_DIR/bins"
      tar -xzf "$TMP_DIR/binaries.tar.gz" -C "$TMP_DIR/bins"
      for candidate in "analyze-darwin-${ARCH}" "analyze-go" "analyze"; do
        found="$(find "$TMP_DIR/bins" -type f -name "$candidate" | head -n 1 || true)"
        if [ -n "$found" ]; then
          cp "$found" "$TARGET_DIR/bin/analyze-go"
          chmod +x "$TARGET_DIR/bin/analyze-go"
          break
        fi
      done
      for candidate in "status-darwin-${ARCH}" "status-go" "status"; do
        found="$(find "$TMP_DIR/bins" -type f -name "$candidate" | head -n 1 || true)"
        if [ -n "$found" ]; then
          cp "$found" "$TARGET_DIR/bin/status-go"
          chmod +x "$TARGET_DIR/bin/status-go"
          break
        fi
      done
    else
      curl -fsSL -L "https://github.com/tw93/Mole/releases/download/${TAG_NAME}/analyze-darwin-${ARCH}" -o "$TARGET_DIR/bin/analyze-go" 2>/dev/null && chmod +x "$TARGET_DIR/bin/analyze-go" || true
      curl -fsSL -L "https://github.com/tw93/Mole/releases/download/${TAG_NAME}/status-darwin-${ARCH}" -o "$TARGET_DIR/bin/status-go" 2>/dev/null && chmod +x "$TARGET_DIR/bin/status-go" || true
    fi

    find "$TARGET_DIR/bin" -type f -name "*.sh" -exec chmod +x {} + 2>/dev/null || true
    echo "$TAG_NAME" > "$TARGET_DIR/.bundled_version"
  else
    try_homebrew_bottle || { echo "Failed to fetch Mole CLI from both GitHub and Homebrew." >&2; exit 1; }
  fi
else
  try_homebrew_bottle || { echo "Failed to resolve Mole CLI release tag." >&2; exit 1; }
fi

# If Go binaries still missing (e.g. GitHub release downloads blocked), supplement from Homebrew bottle
if [ ! -x "$TARGET_DIR/bin/status-go" ] || [ ! -x "$TARGET_DIR/bin/analyze-go" ]; then
  echo "[bundle-mole-cli] Go binaries missing after GitHub fetch, supplementing from Homebrew bottle..."
  try_homebrew_bottle || true
fi

echo "[bundle-mole-cli] Verifying bundled CLI..."
"$TARGET_DIR/mole" --version
ls -la "$TARGET_DIR" "$TARGET_DIR/bin"
echo "[bundle-mole-cli] Done -> $TARGET_DIR"
