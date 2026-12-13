# FashionEye engineering handoff

## Scope and user flow

FashionEye 1.0.1 (2) is an iPhone-only app. The iOS 26 deployment floor enables native glass controls and supports the requested iOS 27 device. The app needs no accounts, API keys, backend, paid services or desktop connection. Use a personal signing app for installation and renewal.

Capture a single garment or import one via Photos. Review the cutout, correct details, then tap Add. Build a closet with shoes plus a top and bottom or a one-piece. Choose a starting garment from the hanger button or a closet item. The generator supports filters, locks, single-slot swaps, ratings and favorites. A favorite stores references to wardrobe items, so later edits remain visible. Deleting a garment removes dependent favorites and votes. Changing its category can invalidate and remove a saved combination.

## Architecture

- App/FashionEye.swift hosts three SwiftUI tabs, adaptive closet grid, color palette, search and a memory-bounded thumbnail cache. The system appearance controls light and dark modes.
- App/Import.swift manages camera permission, PhotosPicker, review and correction. Changing garment type restores suggested style, formality, fit and season defaults. The full source photo is held only for review. Saving retains the selected rendering in the app sandbox.
- App/Scan.swift normalizes orientation, caps the longest side at 1280 pixels, requests a Vision foreground mask and selects a centrally weighted main instance. Vision classifies a neutral-matted copy. Label mapping and a silhouette fallback estimate the category. A 128 × 128 color sample uses eroded alpha, spatial weighting, optional skin suppression, weighted color bins and repeated edge counts. Ambiguous detections prompt review.
- App/Wardrobe.swift atomically writes catalog.json and UUID-keyed PNGs under Application Support/Closet. A decoding failure blocks mutation. Favorites reference IDs. Votes use the sorted set of piece IDs. Keep the same app identity across renewals. No app-level sync, account or server. Normal iOS device backup policy may apply.
- App/Stylist.swift evaluates full outfits with hue distance, saturation, value, perceived brightness, contrast, accent repeats, neutral foundations, print complexity, silhouette, style, season and formality. Bounded search ranks up to 12 complete looks scoring at least 65. Seasons and occasions help break ties. Votes apply to the rated set and carry smaller, bounded adjustments to repeated pairs. Scores express rule weights, not probabilities.
- App/Looks.swift owns the generation session, background ranking task, lock set, replacement sheet, filters and favorites. Replacement candidates keep all other IDs unchanged.
- Build/Icon.swift draws the native icon during packaging. Build/device.sh uses Xcode to produce an unsigned release. Build/verify.py checks the archive and Mach-O load commands independently. Build/smoke.sh works in a temporary simulator project with fixture code isolated from the product. See README.md for the commands.

## Limitations and next tests

Vision supplies general image labels. There is no bundled, custom-trained clothing model. Style, formality and fit are estimates based primarily on garment type and pattern. Fit cannot reliably be inferred relative to a particular wearer. A flat lay under diffuse neutral lighting is the best input. A model wearing the clothing, strong shadows, matching backgrounds, very small prints, translucent material or a connected hanger can still confuse the scanner. A pair of shoes may yield one isolated shoe. Use full photo or retake during review. Scan one item per photo.

The search considers at most one layer and one accessory. It trades exhaustive enumeration for predictable work. Feedback is local, and a small closet may have no high-quality alternatives. Visual taste is subjective. Synthetic tests exercise logic and do not establish real-photo accuracy.

On the target phone, verify personal signing, camera permission and denial, camera rotation, HEIC import, segmentation under mixed lighting, correction, relaunch persistence, locked swaps, dark appearance, rating changes, and continued access after a signing refresh. Compare recommendations with the owner's preferences and collect representative misclassifications before tuning thresholds.

## Validation log

- The portable Swift tests passed on Linux and on macOS with Xcode 26.6. Tests/main.swift ran 840 assertions over 25 synthetic garments, including all 16 occasion and season combinations. Top picks included a white button-down, black trousers, navy blazer and black dress shoes for formal spring, and a white T-shirt, navy joggers and white sneakers for athletic summer. A red top with navy jeans outranked the same top with saturated green jeans. Competing complex prints, missing shoes and incompatible locks returned no matches.
- Tests/ScanChecks.swift passed 10 synthetic RGBA fixtures and three label cases. The fixtures exercise the image measurements after segmentation. They do not exercise Vision's real camera performance.
- Tests/Storage.swift passed reload, edits, deletion, favorite and vote persistence, cleanup of dependent records, and protection of a corrupt catalog.
- The icon renderer moved from a three-channel drawing surface to an opaque 32-bit bitmap. Custom SwiftUI colors now use explicit Color references for ShapeStyle inference.
- The release target compiled on Xcode 26.6. The initial packaging check put the executable after the architecture list in lipo. Its corrected command passes the file before -verify_arch arm64.

## Previous device package (build 1)

Device commit 2d0e8fcc5f675266358550594ca4fa2a62701d68 built with Xcode 26.6 and the iOS 26.5 SDK. Identifier com.fashioneye.wardrobe. Build/verify.py checked the downloaded archive, executable mode, arm64 Mach-O iOS load command, absence of a code signature or provisioning profile, icon and camera usage text. SHA-256 matches the Mac runner.

- FashionEye-1.0.0-unsigned.ipa, 1,081,265 bytes
- SHA-256 340061ab3b4a34ffb26d9ec48142dbd8e172fdb87e5582f492043d5c88a83404
- Device build https://github.com/Kbryce0902/personal-signer-ios/actions/runs/49051282849
- Public source branch https://github.com/Kbryce0902/personal-signer-ios/tree/fashioneye

## Simulator validation

The first iPhone 17 Pro Max simulator pass on iOS 26.4.1 showed the populated closet, ranked generator and dark-mode favorites with synthetic SF Symbols. The five-second cold launch capture showed a white screen. The simulator harness now allows more time for first paint and includes a synthetic T-shirt import to exercise the review screen. The harness injects its test hooks in a separate temporary project and leaves the device source unchanged.

## Build 2

The longer simulator check confirmed the first-launch screen. In a synthetic red shirt example Vision did not produce a mask and the full-image analysis picked up the white background. Added a conservative flood fill after Vision misses a mask. The backup requires a uniform perimeter, high foreground contrast and a contained subject. White details inside the subject are retained. Regressions cover a plain shirt with an enclosed white mark, an empty backdrop and a cluttered edge. The review screen still requests confirmation.

### Current deliverable

- FashionEye-1.0.1-unsigned.ipa, 1,087,086 bytes, version 1.0.1 (2), com.fashioneye.wardrobe
- Device commit 8403f522be7a9f801a9a0109897051263d6b9b2b
- Build https://github.com/Kbryce0902/personal-signer-ios/actions/runs/49061129046
- SHA-256 38e02a02cd486a0d4871b4f8223b0269d492ba5372a7970fd3fb7d29817c9378
- The macOS runner passed the 840 stylist assertions, the original 13 scan cases, the new flat-lay regressions and the storage suite. The downloaded IPA matches the build checksum and passed independent bundle and executable checks with Build/verify.py.
- Use build 2 for installation. Build 1 used the same bundle identifier and can be upgraded in place with the same signing identity. Physical installation, real photo quality and signing renewal remain device checks.

### Simulator retest

Build 2 passed the simulator launch sequence. The five captures were inspected. The empty closet displayed the expected first-use controls. With the same synthetic red T-shirt on a white background, the backup cutout correctly returned T-shirt, Solid, Red and no accent instead of Other top, Abstract and a white accent. The editor still flagged the uncertain type and fallback edges for review. The populated closet, generator and dark favorites rendered with the expected synthetic items. The test used SF Symbols and a disposable project. The delivered app starts empty and uses the owner's photos. The simulator did not validate actual camera optics, Vision accuracy on natural clothing photos, or physical installation on the requested iOS 27 device.

## Build 3 work in progress

User confirmed FashionEye works on the phone. Keep com.fashioneye.wardrobe and the catalog format unchanged. Requested changes are adaptive monochrome Liquid Glass controls, SF Symbols and an ordered multi-select photo picker with one explicit review per item. Process one source at a time. Skip, retry and early exit must never auto-save an unreviewed draft.

### Import and styling checkpoint

App/ReviewQueue.swift maintains order and unique request tickets so an old scan or double tap cannot advance another item. App/Import.swift uses ordered PhotosPicker selection, one active photo, editable results, retry and skip. The bottom action confirms one garment and advances only after a successful write. UIColor.label provides the adaptive tint for tabs and glass controls. No change to catalog storage or outfit ranking. Build/smoke.sh exercises the batch callbacks only in its temporary simulator copy.

## 1.1.1 (4) appearance and contrast

Closet's leading half-circle menu updates the AppStorage key appearance. System is the default and passes nil to preferredColorScheme on the window content. Light and Dark override it for the app. The same effective color scheme drives the fill and label of the main actions, selected category, locks and editor confirmation. Catalog format, importer behavior and app identifier are unchanged.

Build/smoke.sh exercises forced Dark while the simulator is light (photo picker and review), System in both device appearances, and forced Light while the device is dark (generator). Check the menu, switching back to System and preference retention after a relaunch on the phone.
