#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
python3 - "$work" <<'PY'
from pathlib import Path
import plistlib, sys, zipfile
root = Path(sys.argv[1])
for name in ("large", "unsafe", "nested", "crc", "other"):
    path = root / (name + ".ipa")
    with zipfile.ZipFile(path, "w") as z:
        app = "Payload/Sample.app/"
        z.writestr(app + "Info.plist", plistlib.dumps(dict(CFBundleIdentifier="test." + name,
                   CFBundleVersion="1.2", CFBundleExecutable="Sample", CFBundleName="Sample")))
        z.writestr(app + "Sample", b"test-executable-placeholder")
        if name == "large":
            for resource, count, mode in [("stored", 257, 0), ("deflated", 520, 8)]:
                entry = zipfile.ZipInfo(app + resource)
                entry.compress_type = mode
                with z.open(entry, "w", force_zip64=True) as output:
                    for _ in range(count):
                        output.write(bytes(1024 * 1024))
        if name == "unsafe":
            z.writestr(app + "../outside", b"invalid")
        if name == "nested":
            z.writestr(app + "PlugIns/Widget.appex/Info.plist", b"invalid")
    if name == "crc":
        path.write_bytes(path.read_bytes().replace(b"test-executable-", b"badx-executable-"))
PY
xcrun swiftc -swift-version 5 -module-name ZIPFoundation -emit-library -static -emit-module \
    -emit-module-path "$work/ZIPFoundation.swiftmodule" -o "$work/libZIPFoundation.a" \
    .build-dependencies/ZIPFoundation/Sources/ZIPFoundation/*.swift
xcrun swiftc -swift-version 5 -DSIGNER_TEST -I "$work" -L "$work" -lZIPFoundation \
    Signer/ProofFiles.swift scripts/SignerTests.swift -o "$work/tests"
"$work/tests" "$work"
