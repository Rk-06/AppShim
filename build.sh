#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="build/AppShim.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
bash compiler.sh -whole-module-optimization Sources/Core.swift Sources/Forwarder.swift -o "$contents/Resources/Forwarder"
bash compiler.sh -whole-module-optimization Sources/Core.swift Sources/Manager.swift -o "$contents/MacOS/AppShim"
if [[ ! -f "$contents/Resources/AppShim.icns" || Sources/Icon.swift -nt "$contents/Resources/AppShim.icns" ]]; then
    bash compiler.sh Sources/Icon.swift -o build/Icon
    build/Icon "$contents/Resources/AppShim.icns"
fi
cp Info.plist "$contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
