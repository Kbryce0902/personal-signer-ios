#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p out/Smoke
results="$PWD/out/Smoke"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp -R App Build Tests FashionEye.xcodeproj "$tmp"
cd "$tmp"
cp Tests/Preview.swift App/
sed -i '' '/\.tint(Color\.plum)/a\
            .onAppear { seedPreview(closet, session) }
' App/FashionEye.swift
swift Build/Icon.swift App/Assets.xcassets/AppIcon.appiconset/Icon.png
xcrun simctl list devices available
udid=$(xcrun simctl list devices available -j | python3 -c '
import sys,json
devices = [d for key,items in json.load(sys.stdin)["devices"].items() if "iOS-26" in key or "iOS-27" in key for d in items if "iPhone" in d["name"]]
print(max(devices,key=lambda d:"Pro Max" in d["name"])["udid"])')
xcrun simctl boot "$udid"
xcodebuild -quiet -project FashionEye.xcodeproj -scheme FashionEye -configuration Debug -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$tmp/dd" build
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" "$tmp/dd/Build/Products/Debug-iphonesimulator/FashionEye.app"
capture() {
    file="$1"
    shift
    xcrun simctl launch --terminate-running-process "$udid" com.fashioneye.wardrobe "$@"
    sleep 5
    xcrun simctl io "$udid" screenshot "$results/$file.png"
    xcrun simctl terminate "$udid" com.fashioneye.wardrobe
}
capture empty
capture closet -fixture
capture looks -fixture -looks
xcrun simctl ui "$udid" appearance dark
capture saved -fixture -saved
xcrun simctl shutdown "$udid"
