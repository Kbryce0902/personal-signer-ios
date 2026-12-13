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
sed -i '' '/\.tint(Color\.ink)/a\
            .onAppear { seedPreview(closet, session) }
' App/FashionEye.swift
sed -i '' 's/@State private var adding = false/@State private var adding = ProcessInfo.processInfo.arguments.contains("-importtest") || ProcessInfo.processInfo.arguments.contains("-showpicker")/' App/FashionEye.swift
sed -i '' '/^        .onChange(of: picker)/i\
        .onAppear { if ProcessInfo.processInfo.arguments.contains("-importtest"), data == nil { queue.begin([.capture(samplePhoto()), .capture(samplePhoto(.systemBlue)), .capture(samplePhoto(.systemGreen))]) } }
' App/Import.swift
# Only the simulator copy can advance programmatically. Exercise the actual
# handlers and check both a persisted correction and an unsaved skip.
python3 - <<'PYTEST'
from pathlib import Path
p = Path("App/Import.swift")
s = p.read_text()
marker = "        .task(id: ticket) { await analyze(ticket) }"
assert marker in s
p.write_text(s.replace(marker, """
        .task(id: ticket) {
            await analyze(ticket)
            guard ProcessInfo.processInfo.arguments.contains("-importtest"),
                  queue.accepts(ticket), let scan = result else { return }
            if queue.position == 0 {
                try? await Task.sleep(for: .seconds(3))
                var corrected = scan.garment
                corrected.name = "Fixture correction"
                try! accept(corrected, png: scan.png, ticket: ticket)
            } else if queue.position == 1 {
                skip(ticket)
            } else {
                precondition(queue.position == 2 && queue.added == 1)
                precondition(closet.catalog.pieces.count == 1 && closet.catalog.pieces.first?.name == "Fixture correction")
            }
        }
"""))
PYTEST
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
        sleep 35
    else
        sleep 8
    fi
    xcrun simctl io "$udid" screenshot "$results/$file.png"
    xcrun simctl terminate "$udid" com.fashioneye.wardrobe
}
xcrun simctl ui "$udid" appearance light
capture empty
capture picker-dark -showpicker -appearance dark
capture review -importtest -appearance dark
container=$(xcrun simctl get_app_container "$udid" com.fashioneye.wardrobe data)
python3 - "$container/Library/Application Support/Closet/catalog.json" <<'CHECK'
import json,sys
pieces=json.load(open(sys.argv[1]))["pieces"]
assert [p["name"] for p in pieces] == ["Fixture correction"]
print("Saved only the corrected first photo in the test import.")
CHECK
xcrun simctl uninstall "$udid" com.fashioneye.wardrobe
xcrun simctl install "$udid" "$tmp/dd/Build/Products/Debug-iphonesimulator/FashionEye.app"
capture closet -fixture
capture looks -fixture -looks
xcrun simctl ui "$udid" appearance dark
capture saved -fixture -saved
capture dark-closet -fixture
capture dark-looks -fixture -looks
capture override-light -fixture -looks -appearance light
xcrun simctl shutdown "$udid"
