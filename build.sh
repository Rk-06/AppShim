#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="build/App Launcher.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
bash compiler.sh -whole-module-optimization Sources/Core.swift Sources/Forwarder.swift -o "$contents/Resources/Forwarder"
bash compiler.sh -whole-module-optimization Sources/Core.swift Sources/Manager.swift -o "$contents/MacOS/AppLauncher"
if [[ ! -f "$contents/Resources/Launcher.icns" || Sources/Icon.swift -nt "$contents/Resources/Launcher.icns" ]]; then
    bash compiler.sh Sources/Icon.swift -o build/Icon
    build/Icon "$contents/Resources/Launcher.icns"
fi
cp Info.plist "$contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
