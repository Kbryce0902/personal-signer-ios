# FashionEye engineering handoff

## First milestone
A standalone iPhone app targeting iOS 26 and later, including iOS 27. SwiftUI handles interaction. Vision and local pixel analysis produce a draft for human review. A pure Swift outfit engine ranks sets of wardrobe IDs. No network service or API keys.

## Work in progress
- Implement garment recognition, the rule-based stylist and synthetic regression tests.
- Connect capture, corrections, local storage, filters, locks, favorites and feedback.
- Compile a device build with Xcode, check the unsigned bundle and document remaining physical device checks.

## Integration checkpoint
The closet, local JSON store, PNG cache, camera, Photos picker and editor are implemented. The portable tests run under Swift 6.1.2 on Linux. Storage round trips and synthetic color, texture and label checks pass. The Vision segmentation requests need Apple runtime verification. Next connect the generator, test device compilation, then retrieve and inspect the unsigned IPA.

## Mac build checkpoint
Xcode 26.6 runner passed the 840 outfit checks, 13 synthetic scan checks and the catalog persistence suite. A three-channel AppKit drawing target failed to create the icon context. The renderer now uses an opaque 32-bit Core Graphics bitmap.
