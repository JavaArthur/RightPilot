#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
SDK="$(xcrun --sdk macosx --show-sdk-path)"
ARCH="${ARCH:-$(uname -m)}"
APP="$PWD/dist/RightPilot.app"
EXT="$APP/Contents/PlugIns/RightPilotFinder.appex"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$EXT/Contents/MacOS" "$EXT/Contents/Resources"
case "$ARCH" in
    universal) ARCHS=(arm64 x86_64) ;;
    arm64|x86_64) ARCHS=("$ARCH") ;;
    *) echo "ARCH must be arm64, x86_64 or universal" >&2; exit 1 ;;
esac
BINARIES=()
PLUGINS=()
for TARGET in "${ARCHS[@]}"; do
    BIN="$PWD/.build/release-$TARGET"
    mkdir -p "$BIN"
    FLAGS=(-swift-version 5 -O -sdk "$SDK" -target "$TARGET-apple-macosx13.0")
    xcrun swiftc "${FLAGS[@]}" Sources/RightPilotCore/*.swift Shared/*.swift Sources/RightPilot/*.swift -o "$BIN/RightPilot"
    xcrun swiftc "${FLAGS[@]}" -module-name RightPilotFinder -parse-as-library -Xlinker -e -Xlinker _NSExtensionMain \
        Sources/RightPilotCore/*.swift Shared/MenuRenderer.swift Shared/PilotArtwork.swift Sources/RightPilotFinder/*.swift -o "$BIN/RightPilotFinder"
    BINARIES+=("$BIN/RightPilot")
    PLUGINS+=("$BIN/RightPilotFinder")
done
if [[ "$ARCH" == universal ]]; then
    xcrun lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/RightPilot"
    xcrun lipo -create "${PLUGINS[@]}" -output "$EXT/Contents/MacOS/RightPilotFinder"
else
    cp "${BINARIES[0]}" "$APP/Contents/MacOS/RightPilot"
    cp "${PLUGINS[0]}" "$EXT/Contents/MacOS/RightPilotFinder"
fi
cp Resources/App-Info.plist "$APP/Contents/Info.plist"
cp Resources/Extension-Info.plist "$EXT/Contents/Info.plist"
cp Resources/AppIcon.png "$APP/Contents/Resources/AppIcon.png"
cp Resources/AppIcon.png "$EXT/Contents/Resources/AppIcon.png"
mkdir -p .build/tools
xcrun swiftc -swift-version 5 Sources/RightPilotCore/*.swift Shared/PilotArtwork.swift scripts/make-icon.swift -o .build/tools/make-icon
.build/tools/make-icon "$APP/Contents/Resources"
IDENTITY="${SIGNING_IDENTITY:--}"
codesign --force --sign "$IDENTITY" --entitlements Resources/Extension.entitlements "$EXT"
codesign --force --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
printf '%s\n' "$APP"
