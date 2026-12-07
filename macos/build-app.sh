#!/bin/bash
# Builds dist/ZJLabel.app (universal: Apple silicon + Intel) and dist/ZJLabel-<version>.zip.
# Needs Xcode (actool compiles the Liquid Glass icon). The release zip is ad-hoc signed, not notarized.
#
#   SIGN_ID="Apple Development: …" ./build-app.sh
# also signs dist/ZJLabel.app with that identity, for your own installs: a stable signature keeps
# macOS's Bluetooth permission across rebuilds. The zip is always ad-hoc, so no certificate
# (with your name and email) ends up in a public download.
set -euo pipefail
cd "$(dirname "$0")"
VERSION="$(cat VERSION)"
APP="dist/ZJLabel.app"

echo "› Building ZJLabel $VERSION"
if swift build -c release --arch arm64 --arch x86_64 >/dev/null 2>&1; then
    BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/ZJLabel"
else
    echo "  (universal build needs full Xcode; building for this Mac only)"
    swift build -c release
    BIN="$(swift build -c release --show-bin-path)/ZJLabel"
fi

echo "› Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ZJLabel"
sed "s/VERSION/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"
cp Resources/ZJ5820-Label.ppd "$APP/Contents/Resources/"
# Liquid Glass icon (Resources/AppIcon.icon, editable in Icon Composer): actool compiles it into
# Assets.car plus AppIcon.icns for macOS versions before 26. actool wants absolute paths.
xcrun actool "$(pwd -P)/Resources/AppIcon.icon" --compile "$(pwd -P)/$APP/Contents/Resources" \
  --platform macosx --minimum-deployment-target 13.0 --app-icon AppIcon \
  --output-partial-info-plist "$(mktemp -d)/icon.plist" >/dev/null
codesign --force --sign - "$APP"
(cd dist && rm -f "ZJLabel-$VERSION.zip" && ditto -c -k --keepParent ZJLabel.app "ZJLabel-$VERSION.zip")

if [[ -n "${SIGN_ID:-}" ]]; then
    codesign --force --sign "$SIGN_ID" "$APP" && echo "  signed $APP with $SIGN_ID"
fi
echo "✓ $APP"
echo "✓ dist/ZJLabel-$VERSION.zip"
