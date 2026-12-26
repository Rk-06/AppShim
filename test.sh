#!/bin/bash
set -eu
cd "$(dirname "$0")"
bash build.sh
bash compiler.sh -parse-as-library Tests/Receiver.swift -o build/Receiver
bash compiler.sh Sources/Core.swift Tests/Integration.swift -o build/Integration
build/Integration
