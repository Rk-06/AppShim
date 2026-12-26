#!/bin/bash
set -eu
mkdir -p build
flags=(-swift-version 5 -explicit-module-build -j 2 -module-cache-path "$PWD/build/Explicit")
# Some upgraded CLT installations retain the previous SwiftBridging definition.
headers="$(xcode-select -p)/usr/include/swift"
if [[ -f "$headers/module.modulemap" && -f "$headers/bridging.modulemap" ]] && grep -q "module SwiftBridging" "$headers/module.modulemap"; then
    touch build/empty.modulemap
    cat > build/overlay.yaml <<YAML
{
  "version": 0,
  "roots": [
    { "type": "file", "name": "$headers/module.modulemap", "external-contents": "$PWD/build/empty.modulemap" }
  ]
}
YAML
    flags+=(-vfsoverlay "$PWD/build/overlay.yaml")
fi
swiftc "${flags[@]}" "$@"
