# FashionEye

An offline SwiftUI closet and personal stylist for iPhone. Requires iOS 26 or later. For installation, sign the device IPA with a personal signing app. Use the same signing identity and bundle identifier for upgrades to preserve the sandbox.

## Build

Run the following from the repository root on a Mac with Xcode 26 or newer selected.

~~~sh
bash Build/check.sh
bash Build/device.sh
~~~

The build script renders the app icon from the native drawing in Build/Icon.swift, builds the Xcode project for arm64 iPhone and packages out/FashionEye-1.0.0-unsigned.ipa. For Xcode development, first run the icon generation line from Build/device.sh, then open FashionEye.xcodeproj and select your team for signed builds. No third-party SDKs or credentials required for the unsigned build.

See HANDOFF.md for data flow, validation, and device checks.
