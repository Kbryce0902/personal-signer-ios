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
sed -i '' 's/@State private var adding = false/@State private var adding = ProcessInfo.processInfo.arguments.contains("-importtest")/' App/FashionEye.swift
sed -i '' '/^        .onChange(of: picker)/i\
        .onAppear { if ProcessInfo.processInfo.arguments.contains("-importtest"), data == nil { analyze(samplePhoto()) } }
' App/Import.swift
swift Build/Icon.swift App/Assets.xcassets/AppIcon.appiconset/Icon.png
xcrun simctl list devices available
udid=$(xcrun simctl list devices available -j | python3 -c '
import sys,json
devices = [d for key,items in json.load(sys.stdin)["devices"].items() if "iOS-26" in key or "iOS-27" in key for d in items if "iPhone" in d["name"]]
print(max(devices,key=lambda d:"Pro Max" in d["name"])["udid"])')
xcodebuild -quiet -project FashionEye.xcodeproj -scheme FashionEye -configuration Debug -destination 'generic/platform=iOS Simulator' ARCHS=arm64 -derivedDataPath "$tmp/dd" build
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" "$tmp/dd/Build/Products/Debug-iphonesimulator/FashionEye.app"
capture() {
    file="$1"
    shift
    xcrun simctl launch --terminate-running-process "$udid" com.fashioneye.wardrobe "$@"
    if [ "$file" = empty ]; then
        sleep 30
    elif [ "$file" = review ]; then
        sleep 25
    else
        sleep 8
    fi
    xcrun simctl io "$udid" screenshot "$results/$file.png"
    xcrun simctl terminate "$udid" com.fashioneye.wardrobe
}
capture empty
capture review -importtest
capture closet -fixture
capture looks -fixture -looks
xcrun simctl ui "$udid" appearance dark
capture saved -fixture -saved
xcrun simctl shutdown "$udid"
