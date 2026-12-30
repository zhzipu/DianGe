#!/bin/bash
# SPDX-FileCopyrightText: 2026 zhzipu
# SPDX-License-Identifier: MIT OR Apache-2.0
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/Host.app/Contents/MacOS
cat > .build/Host.app/Contents/Info.plist <<'END'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Client</string>
<key>CFBundleIdentifier</key><string>local.diange.Host</string>
<key>CFBundleName</key><string>点格测试文稿</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
END
swiftc -parse-as-library Tests/Host.swift Tests/Focus.swift -o .build/Host.app/Contents/MacOS/Client
codesign -s - -f .build/Host.app
.build/Host.app/Contents/MacOS/Client "$@"
