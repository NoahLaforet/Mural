#!/usr/bin/env bash
# Build Mural.app from the XcodeGen project. Ad-hoc signed, no Developer ID needed.
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="${1:-Release}"
DERIVED="build/DerivedData"

command -v xcodegen >/dev/null || { echo "xcodegen not found. brew install xcodegen"; exit 1; }

echo "==> xcodegen generate"
xcodegen generate --quiet

echo "==> xcodebuild ($CONFIG)"
set -o pipefail
# Build unsigned: Xcode's own codesign step trips over stray xattrs ("resource fork,
# Finder information, or similar detritus"). We strip xattrs and ad-hoc sign ourselves.
xcodebuild \
  -project Mural.xcodeproj \
  -scheme Mural \
  -configuration "$CONFIG" \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  ONLY_ACTIVE_ARCH=YES \
  build

APP="$DERIVED/Build/Products/$CONFIG/Mural.app"
[ -d "$APP" ] || { echo "build product missing: $APP"; exit 1; }

# Strip extended attributes, then ad-hoc sign (required to run on Apple Silicon).
# LaunchServices/Spotlight can re-add an xattr between the clear and the sign, so
# clear immediately before signing and retry once if the "detritus" error hits.
sign_app() {
  find "$APP" -exec xattr -c {} \; 2>/dev/null || true
  xattr -cr "$APP" 2>/dev/null || true
  codesign --force --deep --sign - "$APP"
}
sign_app || { echo "  retrying sign after re-clearing xattrs..."; sleep 1; sign_app; }

rm -rf "build/Mural.app"
cp -R "$APP" "build/Mural.app"
echo "==> built: build/Mural.app"
