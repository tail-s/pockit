#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

SWIFT_EXTRA_FLAGS=()
ACTIVE_DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
XCODE_PLUGIN_PATH="/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins"
if [[ "$ACTIVE_DEV_DIR" == /Library/Developer/CommandLineTools* ]] && [ -d "$XCODE_PLUGIN_PATH" ]; then
  SWIFT_EXTRA_FLAGS+=(-Xswiftc -plugin-path -Xswiftc "$XCODE_PLUGIN_PATH")
fi

VERSION="${POCKIT_VERSION:-1.0.0}"
BUILD_NUMBER="${POCKIT_BUILD_NUMBER:-1}"
UNIVERSAL="${POCKIT_UNIVERSAL:-0}"
CREATE_DMG="${POCKIT_CREATE_DMG:-0}"
SIGN_IDENTITY="${POCKIT_CODESIGN_IDENTITY:--}"

DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/Pockit.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

COMMON_SWIFT_ENV=(
  "CLANG_MODULE_CACHE_PATH=${CLANG_MODULE_CACHE_PATH:-/tmp/pockit-clang-cache}"
  "SWIFT_MODULECACHE_PATH=${SWIFT_MODULECACHE_PATH:-/tmp/pockit-swift-cache}"
)

COMMON_SPM_FLAGS=(
  --disable-sandbox
  --cache-path /tmp/pockit-swiftpm-cache
  --config-path /tmp/pockit-swiftpm-config
  --security-path /tmp/pockit-swiftpm-security
)

echo "==> Generating Pocket Buddy AppIcon.icns..."
env "${COMMON_SWIFT_ENV[@]}" swift scripts/generate-icons.swift Sources/Pockit/Resources

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

if [ "$UNIVERSAL" = "1" ]; then
  ARCH_LABEL="universal"
  echo "==> Building Pockit ($VERSION, Universal: arm64 + x86_64)..."
  env "${COMMON_SWIFT_ENV[@]}" swift build -c release --arch arm64 --arch x86_64 \
    "${COMMON_SPM_FLAGS[@]}" ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"}

  BIN_DIR="$(env "${COMMON_SWIFT_ENV[@]}" swift build -c release --arch arm64 --arch x86_64 --show-bin-path \
    "${COMMON_SPM_FLAGS[@]}" ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"})"
  BIN_PATH="$BIN_DIR/Pockit"
else
  ARCH_LABEL="$(uname -m)"
  echo "==> Building Pockit ($VERSION, $ARCH_LABEL)..."
  env "${COMMON_SWIFT_ENV[@]}" swift build -c release \
    "${COMMON_SPM_FLAGS[@]}" ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"}

  BIN_DIR="$(env "${COMMON_SWIFT_ENV[@]}" swift build -c release --show-bin-path \
    "${COMMON_SPM_FLAGS[@]}" ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"})"
  BIN_PATH="$BIN_DIR/Pockit"
fi

cp "$BIN_PATH" "$MACOS_DIR/Pockit"
chmod +x "$MACOS_DIR/Pockit"

if [ -f "Sources/Pockit/Resources/AppIcon.icns" ]; then
  cp "Sources/Pockit/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

# Copy SwiftPM resource bundle if present
for bundle in "$BIN_DIR"/*.bundle; do
  if [ -d "$bundle" ]; then
    cp -R "$bundle" "$RESOURCES_DIR/"
  fi
done

cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ko</string>
    <key>CFBundleExecutable</key>
    <string>Pockit</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.pockit.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Pockit</string>
    <key>CFBundleDisplayName</key>
    <string>Pockit</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

echo "==> Signing $APP_DIR (identity: $SIGN_IDENTITY)..."
if [ "$SIGN_IDENTITY" = "-" ]; then
  codesign --force --deep --sign - "$APP_DIR"
else
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_DIR"
fi
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

ZIP_NAME="Pockit-${VERSION}-macos-${ARCH_LABEL}.zip"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"
rm -f "$ZIP_PATH" "$DIST_DIR/Pockit-${VERSION}-macos-${ARCH_LABEL}.sha256"
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

# Optional Apple Notarization & Stapling (runs when Developer ID + notary credentials are supplied)
SHOULD_NOTARIZE=0
if [ "$SIGN_IDENTITY" != "-" ]; then
  if [ -n "${POCKIT_NOTARY_PROFILE:-}" ]; then
    SHOULD_NOTARIZE=1
  elif [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ] && [ -n "${APPLE_APP_PASSWORD:-}" ]; then
    SHOULD_NOTARIZE=1
  fi
fi

if [ "$SHOULD_NOTARIZE" = "1" ]; then
  echo "==> Submitting $ZIP_PATH for Apple Notarization..."
  if [ -n "${POCKIT_NOTARY_PROFILE:-}" ]; then
    xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$POCKIT_NOTARY_PROFILE" --wait
  else
    xcrun notarytool submit "$ZIP_PATH" \
      --apple-id "$APPLE_ID" \
      --team-id "$APPLE_TEAM_ID" \
      --password "$APPLE_APP_PASSWORD" \
      --wait
  fi

  echo "==> Stapling notarization ticket to $APP_DIR..."
  xcrun stapler staple "$APP_DIR"
  xcrun stapler validate "$APP_DIR"
  spctl --assess --type execute --verbose "$APP_DIR" || true

  # Re-archive the stapled .app so downloaded users get offline Gatekeeper verification
  rm -f "$ZIP_PATH"
  ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"
fi

(cd "$DIST_DIR" && shasum -a 256 "$ZIP_NAME" > "Pockit-${VERSION}-macos-${ARCH_LABEL}.sha256")

# Optional drag-to-Applications DMG
if [ "$CREATE_DMG" = "1" ]; then
  DMG_NAME="Pockit-${VERSION}-macos-${ARCH_LABEL}.dmg"
  DMG_PATH="$DIST_DIR/$DMG_NAME"
  DMG_STAGE="/tmp/pockit-dmg-stage-$$"
  rm -rf "$DMG_STAGE" "$DMG_PATH"
  mkdir -p "$DMG_STAGE"
  cp -R "$APP_DIR" "$DMG_STAGE/"
  ln -s /Applications "$DMG_STAGE/Applications"

  echo "==> Creating $DMG_PATH..."
  hdiutil create -volname "Pockit ${VERSION}" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH"
  rm -rf "$DMG_STAGE"

  if [ "$SIGN_IDENTITY" != "-" ]; then
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG_PATH"
    if [ "$SHOULD_NOTARIZE" = "1" ]; then
      if [ -n "${POCKIT_NOTARY_PROFILE:-}" ]; then
        xcrun notarytool submit "$DMG_PATH" --keychain-profile "$POCKIT_NOTARY_PROFILE" --wait
      else
        xcrun notarytool submit "$DMG_PATH" \
          --apple-id "$APPLE_ID" \
          --team-id "$APPLE_TEAM_ID" \
          --password "$APPLE_APP_PASSWORD" \
          --wait
      fi
      xcrun stapler staple "$DMG_PATH"
    fi
  fi
  (cd "$DIST_DIR" && shasum -a 256 "$DMG_NAME" >> "Pockit-${VERSION}-macos-${ARCH_LABEL}.sha256")
fi

echo "==> Done!"
echo "App:      $APP_DIR"
echo "Archive:  $ZIP_PATH"
echo "Checksum: $DIST_DIR/Pockit-${VERSION}-macos-${ARCH_LABEL}.sha256"
