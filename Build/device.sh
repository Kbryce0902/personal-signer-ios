#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -version
xcrun --sdk iphoneos swiftc -typecheck -whole-module-optimization -parse-as-library -swift-version 5 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -target arm64-apple-ios26.0 App/*.swift
swift Build/Icon.swift App/Assets.xcassets/AppIcon.appiconset/Icon.png
mkdir -p out
xcodebuild -project FashionEye.xcodeproj -scheme FashionEye -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$PWD/out/DerivedData" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build -quiet
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/Payload"
app="$tmp/Payload/FashionEye.app"
ditto out/DerivedData/Build/Products/Release-iphoneos/FashionEye.app "$app"
plutil -lint "$app/Info.plist"
plutil -extract NSCameraUsageDescription raw "$app/Info.plist"
test -x "$app/FashionEye"
test -f "$app/Assets.car"
test ! -e "$app/embedded.mobileprovision"
test ! -e "$app/_CodeSignature"
xcrun lipo "$app/FashionEye" -verify_arch arm64
xcrun vtool -show-build "$app/FashionEye"
file "$app/FashionEye"
ipa="$PWD/out/FashionEye-1.0.0-unsigned.ipa"
rm -f "$ipa"
(cd "$tmp" && /usr/bin/zip -qry "$ipa" Payload)
unzip -tq "$ipa"
shasum -a 256 "$ipa"
