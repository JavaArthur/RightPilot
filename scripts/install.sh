#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
SOURCE="$PWD/dist/RightPilot.app"
DEST="${RIGHTPILOT_INSTALL_PATH:-$HOME/Applications/RightPilot.app}"
if [[ ! -d "$SOURCE" ]]; then bash scripts/build-app.sh; fi
codesign --verify --deep --strict "$SOURCE"
if [[ -e "$DEST" ]]; then
    ACTUAL_ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$DEST/Contents/Info.plist")
    [[ "$ACTUAL_ID" == cn.aichanning.RightPilot ]] || { printf 'Destination belongs to another app: %s\n' "$DEST" >&2; exit 1; }
fi
mkdir -p "$(dirname "$DEST")"
STAGE=$(mktemp -d "$(dirname "$DEST")/.RightPilot-update.XXXXXX")
# A hidden .app can still register with Launch Services and appear as another
# installed copy of RightPilot. Keep the rollback bundle outside app discovery.
BACKUP="$STAGE/Previous.app.backup"
REPLACED=0
STOPPED=0
rollback() {
    local result=$?
    if [[ "$result" != 0 && "$REPLACED" == 1 ]]; then
        if [[ -e "$DEST" ]]; then mv "$DEST" "$STAGE/Failed.app.backup"; fi
        if [[ -e "$BACKUP" ]]; then
            mv "$BACKUP" "$DEST"
            /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" || true
            pluginkit -a "$DEST/Contents/PlugIns/RightPilotFinder.appex" || true
            pluginkit -e use -i cn.aichanning.RightPilot.Finder || true
            open -g "$DEST" || true
        fi
        printf 'Installation failed; previous app restored. Evidence: %s\n' "$STAGE" >&2
    elif [[ "$result" != 0 ]]; then
        if [[ "$STOPPED" == 1 && -d "$DEST" ]]; then
            pluginkit -e use -i cn.aichanning.RightPilot.Finder || true
            open -g "$DEST" || true
        fi
        printf 'Installation stopped before replacement. Staging: %s\n' "$STAGE" >&2
    fi
    exit "$result"
}
trap rollback EXIT
ditto "$SOURCE" "$STAGE/RightPilot.app"
# ditto preserves dates from the source. Refresh only these two bundle roots
# before Launch Services registers the new copy at the old path.
touch "$STAGE/RightPilot.app/Contents/PlugIns/RightPilotFinder.appex" "$STAGE/RightPilot.app"
codesign --verify --all-architectures --deep --strict "$STAGE/RightPilot.app"
if [[ -e "$DEST" ]]; then
    # Respect the app's pending-save and active-task termination checks.
    xcrun swift - "$DEST" <<'SWIFT'
import AppKit
let destination = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
for app in NSRunningApplication.runningApplications(withBundleIdentifier: "cn.aichanning.RightPilot") {
    guard app.bundleURL?.resolvingSymlinksInPath().path == destination.path else { continue }
    let deadline = Date().addingTimeInterval(8)
    _ = app.terminate()
    while !app.isTerminated && Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
    guard app.isTerminated else {
        fputs("RightPilot is still running. Wait for pending tasks and quit before updating.\n", stderr)
        exit(1)
    }
}
SWIFT
    pluginkit -e ignore -i cn.aichanning.RightPilot.Finder || true
    pkill -f "^$DEST/Contents/PlugIns/RightPilotFinder.appex/Contents/MacOS/RightPilotFinder([[:space:]]|$)" || true
    STOPPED=1
    mv "$DEST" "$BACKUP"
fi
REPLACED=1
mv "$STAGE/RightPilot.app" "$DEST"
codesign --verify --deep --strict "$DEST"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
pluginkit -a "$DEST/Contents/PlugIns/RightPilotFinder.appex"
pluginkit -e use -i cn.aichanning.RightPilot.Finder
pluginkit -m -v -i cn.aichanning.RightPilot.Finder
trap - EXIT
printf 'Installed: %s\nPrevious app backup: %s\n' "$DEST" "$BACKUP"
