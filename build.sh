#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=15.0
out=.build/portable
flags=(-file-prefix-map "$PWD=." -target "$(uname -m)-apple-macosx15.0" -swift-version 5 -O)
mkdir -p "$out"
stage=$(mktemp -d "$out/stage.XXXXXX")
app="$stage/Cronos.app"
mkdir -p "$app/Contents/"{Resources,MacOS} .build/Cronos.iconset
swift Resources/Icon.swift
iconutil -c icns .build/Cronos.iconset -o "$app/Contents/Resources/Cronos.icns"
cp Resources/*.png Resources/Icons-LICENSE.txt "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/"
sign=(--force --options runtime --sign "-")
if [[ -n "${SIGN_ID:-}" ]]; then sign=(--force --options runtime --timestamp --sign "$SIGN_ID"); fi
cp Resources/Setup.command "$app/Contents/Resources/"
(cd engine && go build -buildvcs=false -trimpath -ldflags="-s -w" -o "../$app/Contents/MacOS/cronos-cli" .)
codesign "${sign[@]}" "$app/Contents/MacOS/cronos-cli"
swiftc "${flags[@]}" Sources/*.swift -o "$app/Contents/MacOS/Cronos"
codesign "${sign[@]}" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  ditto -c -k --keepParent "$app" "$stage/submit.zip"
  xcrun notarytool submit "$stage/submit.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$app"
  spctl --assess --type execute --verbose=2 "$app"
fi
if [[ -e "$out/Cronos.app" ]]; then mv "$out/Cronos.app" "$stage/previous.app"; fi
mv "$app" "$out/"
echo "$out/Cronos.app"
