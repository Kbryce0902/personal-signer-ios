#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -version
swiftc App/Stylist.swift Tests/main.swift -o "$tmp/looks"
"$tmp/looks"
swiftc -D SAMPLE_TESTS App/Stylist.swift App/Scan.swift Tests/ScanChecks.swift -o "$tmp/pixels"
"$tmp/pixels"
swiftc App/Stylist.swift App/Wardrobe.swift Tests/Storage.swift -o "$tmp/store"
"$tmp/store"
swiftc App/ReviewQueue.swift Tests/ReviewQueueChecks.swift -o "$tmp/queue"
"$tmp/queue"
