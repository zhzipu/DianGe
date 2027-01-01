#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
if [[ ! -e .build/Pad.icns || ! -e .build/DianGeMenuTemplate.pdf || Tools/icon.swift -nt .build/Pad.icns ]]; then
  swift Tools/icon.swift
  iconutil -c icns .build/Pad.iconset -o .build/Pad.icns
fi
if [[ "${1:-}" == check ]]; then
  swiftc -O Sources/Engine.swift Sources/English.swift Tests/main.swift -o .build/test
  .build/test
  swiftc -parse-as-library Tests/BackspaceClient.swift Sources/ReturnKey.swift -o .build/test-backspace
  .build/test-backspace
  swiftc -O -D CHECK Sources/*.swift -o .build/DianGe
else
  swiftc -O Sources/*.swift -o .build/DianGe
fi
package() {
  local app="$1.app/Contents"
  local id="$2"
  mkdir -p "$app"/{MacOS,Resources}
  cp .build/DianGe "$app/MacOS/DianGe"
  cp Resources/* Tests/typing.html .build/Pad.icns "$app/Resources/"
  cp LICENSE "$app/Resources/"
  ditto LICENSES "$app/Resources/LICENSES"
  rm -f "$app/Resources/DianGe.png"
  cat > "$app/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$3</string>
<key>CFBundleDisplayName</key><string>$3</string>
<key>CFBundleExecutable</key><string>DianGe</string>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleIconFile</key><string>Pad.icns</string>
<key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.4.30</string>
<key>CFBundleVersion</key><string>36</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
EOF
  if [[ "$id" == *inputmethod* ]]; then
    cp .build/DianGeMenuTemplate.pdf "$app/Resources/"
    cat >> "$app/Info.plist" <<EOF
<key>LSBackgroundOnly</key><true/>
<key>InputMethodConnectionName</key><string>${id}_Connection</string>
<key>InputMethodServerControllerClass</key><string>DianGeController</string>
<key>tsInputMethodIconFileKey</key><string>DianGeMenuTemplate.pdf</string>
<key>tsInputMethodCharacterRepertoireKey</key><array><string>Hans</string></array>
<key>TISInputSourceID</key><string>$id</string>
<key>TISIntendedLanguage</key><string>zh-Hans</string>
EOF
  fi
  echo '</dict></plist>' >> "$app/Info.plist"
  plutil -lint "$app/Info.plist"
  if [[ "$id" == local.inputmethod.DianGe ]]; then
    bash Tools/sign-input.sh "$1.app"
  else
    codesign --force --sign - "$1.app"
  fi
  codesign --verify --strict "$1.app"
}
if [[ "${1:-}" == check ]]; then
  package .build/Check local.diange.check 点格测试
  .build/Check.app/Contents/MacOS/DianGe
  package .build/CheckIMK local.inputmethod.DianGeTest 点格测试
  .build/CheckIMK.app/Contents/MacOS/DianGe
else
  swiftc -O Tools/InputSource.swift -o .build/InputSource
  codesign -s - -f .build/InputSource
  package 点格试写 local.diange.preview 点格试写
  out=".build/点格Demo"
  mkdir -p "$out"
  # Keep the packaging copy out of Spotlight and the app picker.
  package "$out/点格九键" local.inputmethod.DianGe 点格九键
  rm -f "$out"/{点格九键,点格试写}.app/Contents/Resources/DianGe.png
  for item in 点格试写.app 安装点格九键.command README.md LICENSE LICENSES .build/InputSource; do
    ditto "$item" "$out/${item##*/}"
  done
  ditto -c -k --keepParent "$out" 点格Demo.zip
fi
