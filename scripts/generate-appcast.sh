#!/usr/bin/env bash
set -euo pipefail

# Generates a Sparkle 2 appcast.xml with a verified EdDSA signature for the built ZIP archive.
# Required env:
#   POCKIT_VERSION            (e.g. 1.1.0)
#   SPARKLE_EDDSA_PRIVATE_KEY (EdDSA private key from Sparkle's generate_keys -x; or omitted to use local Keychain)
# Optional env:
#   POCKIT_BUILD_NUMBER       (defaults to major*10000 + minor*100 + patch)
#   POCKIT_ZIP_PATH           (defaults to dist/Pockit-${VERSION}-macos-universal.zip)
#   POCKIT_REPO               (defaults to tail-s/pockit)

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${POCKIT_VERSION:?POCKIT_VERSION is required}"
REPO="${POCKIT_REPO:-tail-s/pockit}"

if [ -n "${POCKIT_BUILD_NUMBER:-}" ]; then
  BUILD_NUMBER="$POCKIT_BUILD_NUMBER"
else
  CLEAN_VER="${VERSION%%-*}"
  IFS='.' read -r V_MAJ V_MIN V_PAT <<< "$CLEAN_VER"
  BUILD_NUMBER="$(( ${V_MAJ:-1} * 10000 + ${V_MIN:-0} * 100 + ${V_PAT:-0} ))"
fi

ZIP_PATH="${POCKIT_ZIP_PATH:-$ROOT_DIR/dist/Pockit-${VERSION}-macos-universal.zip}"
if [ ! -f "$ZIP_PATH" ]; then
  echo "ERROR: ZIP not found at $ZIP_PATH" >&2
  exit 1
fi

SIGN_UPDATE=""
if [ -d "$ROOT_DIR/.build/artifacts" ]; then
  SIGN_UPDATE="$(find "$ROOT_DIR/.build/artifacts" -maxdepth 6 -type f -name "sign_update" -not -path "*/old_dsa_scripts/*" | head -n 1 || true)"
fi
if [ -z "$SIGN_UPDATE" ] || [ ! -x "$SIGN_UPDATE" ]; then
  echo "ERROR: Sparkle sign_update tool not found under $ROOT_DIR/.build/artifacts" >&2
  exit 1
fi

ZIP_FILENAME="$(basename "$ZIP_PATH")"
ZIP_LENGTH="$(stat -f%z "$ZIP_PATH")"
DOWNLOAD_URL="https://github.com/${REPO}/releases/download/v${VERSION}/${ZIP_FILENAME}"
RELEASE_LINK="https://github.com/${REPO}/releases/tag/v${VERSION}"
PUB_DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"

echo "==> Signing $ZIP_FILENAME with Sparkle EdDSA..."
if [ -n "${SPARKLE_EDDSA_PRIVATE_KEY:-}" ]; then
  ED_SIGNATURE="$(printf '%s' "$SPARKLE_EDDSA_PRIVATE_KEY" | tr -d '\r\n ' | "$SIGN_UPDATE" --ed-key-file - -p "$ZIP_PATH")"
else
  ED_SIGNATURE="$("$SIGN_UPDATE" -p "$ZIP_PATH")"
fi

if [ -z "$ED_SIGNATURE" ]; then
  echo "ERROR: Failed to produce EdDSA signature" >&2
  exit 1
fi

APPCAST_PATH="$ROOT_DIR/dist/appcast.xml"
cat > "$APPCAST_PATH" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Pockit Updates</title>
    <link>https://github.com/${REPO}</link>
    <description>Latest updates for Pockit — A little pocket for your Mac.</description>
    <language>en</language>
    <item>
      <title>Pockit ${VERSION}</title>
      <link>${RELEASE_LINK}</link>
      <sparkle:version>${BUILD_NUMBER}</sparkle:version>
      <sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>${RELEASE_LINK}</sparkle:releaseNotesLink>
      <pubDate>${PUB_DATE}</pubDate>
      <enclosure
        url="${DOWNLOAD_URL}"
        length="${ZIP_LENGTH}"
        type="application/octet-stream"
        sparkle:edSignature="${ED_SIGNATURE}" />
    </item>
  </channel>
</rss>
EOF

echo "==> Generated $APPCAST_PATH (version $VERSION / build $BUILD_NUMBER)"
