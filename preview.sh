#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build/Cronos.iconset docs
cp Resources/*.png .build/
swift Resources/Icon.swift
iconutil -c icns .build/Cronos.iconset -o .build/Cronos.icns
cat Sources/main.swift Tests/Preview.swift > .build/main.swift
swiftc -swift-version 5 -D SCREENSHOTS Sources/Portable.swift Sources/Accounts.swift .build/main.swift -o .build/screens
.build/screens
