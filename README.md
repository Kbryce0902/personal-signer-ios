# FashionEye

An offline SwiftUI closet and personal stylist for iPhone. Requires iOS 26 or later. For installation, sign the device IPA with a personal signing app. Use the same signing identity and bundle identifier for upgrades to preserve the sandbox.

## Install the compiled release

Download FashionEye-1.1.1-unsigned.ipa into Files on your iPhone. Open your personal signing app, import the IPA, then sign and install it with your usual account. Keep an available app slot. You can start without opening Xcode. Use iOS Settings to change camera permission if needed. Photos access uses the system picker so you can grant access to individual images.

## Build

Run the following from the repository root on a Mac with Xcode 26 or newer selected.

~~~sh
bash Build/check.sh
bash Build/device.sh
python3 Build/verify.py out/FashionEye-1.1.1-unsigned.ipa
~~~

The verification command applies to the original unsigned file before personal signing.

The build script renders the app icon from the native drawing in Build/Icon.swift, builds the Xcode project for arm64 iPhone and packages out/FashionEye-1.1.1-unsigned.ipa. For Xcode development, first run the icon generation line from Build/device.sh, then open FashionEye.xcodeproj and select your team for signed builds. No third-party SDKs or credentials required for the unsigned build.

See HANDOFF.md for data flow, validation, and device checks.

## Appearance

Tap the half-filled circle at the top left of Closet. System follows your iPhone automatically. Light or Dark overrides the system for FashionEye until you change it. Your choice is saved on this device.

## First look

1. In Closet, tap + and take or choose a photo. Frame a single piece against a contrasting surface. For shoes, one side-on shoe is enough.
2. Inspect the cutout and confirm the fields. Use the garment picker first because a type change suggests new style, formality, fit and season values. You can override all of them.
3. Add shoes and either a one-piece or a top and bottoms. Open Outfit Generator to see the best matches. Choose an occasion and season, or use the hanger to start from a particular item.
4. Tap a padlock to keep a piece or tap an unlocked photo to see compatible substitutes for that slot. The arrows browse ranked results. Generate another reruns the ranking with your latest feedback and skips to the next available result.
5. Use the heart to keep a combination in Favorites. Thumbs up or down adjusts recommendations. Tap the same thumb again to clear a vote.

The app never needs a server. Photos stored only in iCloud may need to download through the Photos picker before scanning. Deleting the app removes its local data. Avoid uninstalling it between signing renewals.

## Testing

Build/check.sh runs portable Swift tests. Build/smoke.sh uses a disposable copy and a simulator with SF Symbols as fixture artwork. It records an empty closet, synthetic photo review, populated closet, generated combination and dark-mode favorites. Test fixtures never enter the device app.
