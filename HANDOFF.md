# Personal Signer handoff

Updated December 12, 2026. Target hardware is an iPhone 18 Pro Max running iOS 27.2.1.

## Status

The workspace started empty. It now contains the SwiftUI signer proof, a local-value test app, pinned package resolution, macOS IPA packaging, and Windows setup and recovery instructions.

The local workspace is x86_64 Linux with no Xcode, Apple SDK or USB iPhone access. The initial Windows USB preflight timed out. GitHub Actions compiled and packaged the signer and both Storage Probe builds on a macOS runner. The user confirmed that the signer installed through iLoader and opened on the iPhone. The user also reported a trusted connection in PersonalSigner. The user confirmed sign-in, Probe installation and refresh on build 5 and reported several days of use on the previous release. PC-off self-renewal and a full three-app queue need hardware confirmation.

## Decisions

- SideSign `752d1ef602aa792a432ffa1e71646dc1ecf7363c` supplies Apple Account authentication, provisioning and signing. Build 5 generates metadata in process with AppleAuth v0.1.3. AnisetteKit `db8b41022697b6c19be8a5f01a1ce834145a2a26` still supplies the header types SideSign uses. Builds 1 through 4 used Apple Music's Android ADI binaries.
- minimuxer `12be70dc2627307a16bfd2dc7a009080d5bec909` connects to the trusted Remote Pairing service and Apple installation proxy. The App Store build of LocalDevVPN supplies the tunnel. Embedding an iOS Packet Tunnel Provider would require `com.apple.developer.networking.networkextension` with `packet-tunnel-provider`. The Personal Team signer uses Local Network permission and the companion's tunnel.
- The proof checks the device, certificate, signing team and application identifier in the Apple profile before sending a bundle. It preserves the original signed app identity. The app never removes an installed app or revokes a signing certificate automatically.
- Probe receipts depend on terminal completion from the paired installation proxy. Before submitting self-refresh, the signer records the expected profile UUID, expiry, build, signed resource stamp and app identity. The next launch checks them against the running copy before recording success. A failed or interrupted install leaves the previous receipt available.
- The private key, Apple session and ADI state go in the device-only Keychain. Pairing records, the IPA, receipts and staging files use protected application support excluded from backup. The app disables signing and pairing library logs.
- Build 6 adds multi-app management and opt-in 48-hour and 24-hour notifications. Background scheduling remains pending. Keep the first proof in the foreground with the phone unlocked. iOS 27.2 has an upstream lock-related Remote Pairing failure report. [Upstream report](https://github.com/SideStore/SideStore/issues/1723)

## Exact build command

```bash
bash scripts/build-ipas.sh
```

Use Xcode 27.2, the iPhoneOS SDK, Git and Python 3. The script fetches pinned local Swift packages for minimuxer and AnisetteKit. It checks the AnisetteKit revision, applies and verifies `scripts/anisette-cleanup.patch`, and verifies the AppleAuth v0.1.3 package archive against a pinned SHA-256. It rewraps AppleAuth’s static library for each slice in its own framework so Xcode can load it alongside IDevice without a duplicate header-map output. It runs `bash scripts/test-signer.sh` against the pinned ZIPFoundation checkout, then builds `PersonalSigner` at build 7 and `StorageProbe` at builds 1 and 2. It uses `-configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -onlyUsePackageVersionsFromResolvedFile` with `ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO`. The unsigned IPAs go under `build/ipas`.

The Actions workflow uses the standard `xcode-27` runner and selects Xcode 27.2. It signs in to neither Apple nor the test iPhone. Use the provenance recorded below to identify the exact source and runner for a test build.

## GitHub build status

GitHub Actions [run 45048110063](https://github.com/Kbryce0902/personal-signer-ios/actions/runs/45048110063) succeeded using Xcode 27.2 build `27B52` on source commit `95f1e8f5be00c62a380123a47cc1e1564c53bca8`. The job's `PersonalSigner-unsigned-ipas` artifact contains the signer IPA, both Storage Probe IPAs and `SHA256SUMS`. The archive digest matched on download. The three IPAs also passed the local arm64 iPhoneOS, unsigned bundle metadata and SHA-256 checks.

GitHub Actions [run 45052192852](https://github.com/Kbryce0902/personal-signer-ios/actions/runs/45052192852) built and verified signer build 2 on source commit `007f781191b86feb906686d90b8241a956dbde30`. Its IPA SHA-256 is `d2ad8d21d630f1ccf9eb55aece24b06c61626ec782a36569e14a8a38134d12ff`. Install it over build 1 using the original iLoader account and bundle ID settings. Retry Apple sign-in and capture the displayed stage and code.

Build 1 failed at on-device sign-in with a generic message. Build 2 reports whether local Apple authentication, Apple Account sign-in, or Personal Team lookup failed. It displays numeric error codes when available and keeps Apple response contents off the screen. On iPhone, build 2 reported `Local Apple authentication failed` with ADI `-45063` before Apple Account sign-in.

GitHub Actions [run 45053651755](https://github.com/Kbryce0902/personal-signer-ios/actions/runs/45053651755) built signer build 3 from `be1cba97f5f76b8b4a0947e14335ceee0f02bdb1` with Xcode 27.2. The downloaded IPA passed the arm64 iPhoneOS, unsigned bundle and SHA-256 checks. Signer SHA-256 is `468f0690f602f01818571ccac7aa6f3c9a7aa31262131e3547942080b10f977c`. Install over build 2 using the original iLoader identity and retry sign-in on the iPhone.

Build 4 compiled and passed unsigned IPA verification with Xcode 27.2 in [run 45056325758](https://github.com/Kbryce0902/personal-signer-ios/actions/runs/45056325758) from `2531f6ab5435d77892c0a9a208e9dd74ae2a6939`. The signer IPA SHA-256 is `7584852bb7967ef12d9437eb75c35381d5eec4cfe416e79747e47f23c913d6eb`.

Build 5 compiled with Xcode 27.2 in [run 45059443851](https://github.com/Kbryce0902/personal-signer-ios/actions/runs/45059443851) from `b935e8ced0faa67d9b56db3cc3c2cbf37dcff26f`. The downloaded build passed the unsigned arm64 iPhoneOS checks, bundle identity and build metadata checks, and AppleAuth linkage check. The signer IPA SHA-256 is `edd72daeb9b107d02f3d2348af2a154b6303084a7d9919af7f2bcf3c94b174e8`.

## Build 5 provider decision

The account-free comparison in [run 45056913451](https://github.com/Kbryce0902/personal-signer-ios/actions/runs/45056913451) reproduced the Android-backed provider's HTTP 401 at Apple registration finish. Patched cancellation returned ADI 0 both before a successful second native start and after the rejected network finish. With AppleAuth v0.1.3 on macOS, the lookup, start and finish all returned HTTP 200 and the provider generated both authentication fields. The alternate test used AppleAuth's Mac ADI mode and the canonical `Mac OS X` client-info spelling. No user account or password was used.

The [state restoration test](https://github.com/Kbryce0902/personal-signer-ios/actions/runs/45059069398) used AppleAuth's default transport and verified the required metadata fields, excluding SideSign's optional serial number fallback. After serialization and restoration it generated metadata for the same provider identity with every network request disabled.

Build 5 uses the checksum-pinned AppleAuth release for local metadata, with the same profile as the successful account-free test. It stores the provider state in the device-only Keychain. It uses a fresh account sign-in keychain entry because the provider identity changed. SideSign still handles account credentials, 2FA, certificates, Apple provisioning and signing. The signing bundle ID, pairing state, development key and update identity rules stay in place. No Apple Music library import is required for build 5. Validate the iOS trust path and AppleAuth-to-SideSign header conversion through **Check Apple Setup** on the phone before credential entry.

## ADI retry recovery

`-45063` is the pending local ADI session code. In the pinned AnisetteKit source, the Unicorn provider keeps its VM alive for the process and starts a native session before the request to Apple that finishes provisioning. The high-level client does not cancel that session if the next step fails. [ADI error mapping](https://github.com/Dadoum/Provision/blob/main/lib/provision/adi.d) · [Pinned AnisetteKit source](https://github.com/mahee96/AnisetteKit/tree/db8b41022697b6c19be8a5f01a1ce834145a2a26)

Build 3 installed and launched on the target iPhone. The first captured sign-in error was `Local Apple authentication failed` with HTTP `401`. The next attempt showed ADI `-45063`. The first error occurs before account or team checks. Build 3 does not display whether the 401 came from lookup, start or finish. The pending session on retry and [the same sequence reported upstream](https://github.com/SideStore/SideStore/issues/1749) point to the request that finishes a new ADI registration (`midFinishProvisioning`, also called PTM/TK). This is the leading inference. [Upstream report with the finish endpoint named](https://github.com/SideStore/SideStore/issues/1745).

Build 3 called the native cancel function, but the pinned Unicorn implementation resolves `n388H58b` and returns success even when the symbol is absent or the call fails. `readelf --dyn-syms --wide` on both ARM64 libraries from Apple's current Android download showed neither exports `n388H58b`. `libstoreservicescore.so` exports `fy34trz2st`, the destroy routine used in [Dadoum/Provision](https://github.com/Dadoum/Provision/blob/main/lib/provision/adi.d). The examined `libstoreservicescore.so` SHA-256 is `bd335e6963ba5ae2f5babca613435ad56d2660a9aee37df35f876c458d105ce4`. A cleanup fix should use the verified routine and preserve its result. It will need a separate test for the original 401.

The existing sign-in dependency is Apple's acceptance of the on-device ADI registration. The public Personal Team workflow documented by Apple uses Xcode. A Linux diagnostic compiled the same Unicorn loader and stopped on HTTP 503 at Apple lookup without an account, so it could not independently reproduce the iPhone's finish-stage inference. Build 4 uses the verified destroy routine with a fallback for libraries exposing the original symbol. It reports the native result and preserves the initial error if cleanup fails. **Check Apple Setup** runs machine registration without an Apple Account or password and reports a fixed lookup, start or finish stage alongside the HTTP status. Successful registration is required before Apple Account sign-in can proceed. [Apple Personal Team documentation](https://developer.apple.com/help/account/basics/about-your-developer-account/)

## Workspace checks

| Check | Result |
| --- | --- |
| OpenStep project file, shared schemes, source membership, privacy plist and 10 Swift package pins | Passed static check |
| ADI preparation with single and split synthetic APKs, missing and invalid files, conflicting libraries, and existing output | Passed |
| Bash script syntax and build environment preflight | Passed. Running the script stopped at the macOS/Xcode prerequisite with exit code 2 |
| Windows PowerShell preflight | Source reviewed. Remote Windows call timed out, and PowerShell is unavailable in the workspace |
| ADI cleanup regression | With current Apple ARM64 libraries and Unicorn 2.1.4 on Linux, original cancel falsely returned zero for a missing VM and an unknown session. Patched cancel returned loader failure for the missing VM and native ADI errors for empty and unknown sessions. Successful cancellation of an active session on iPhone still needs verification. |
| IPA verification | Passed synthetic arm64 device, simulator, embedded-profile and wrong-identity fixtures |
| Swift compilation and IPA packaging | Passed on Xcode 27.2 for the signer and both Storage Probe builds |
| Downloaded IPA verification | All three SHA-256 digests matched. Executables target arm64 iPhoneOS and the bundles contain no provisioning profiles |

## Hardware acceptance matrix

Record the iOS build, signer build, terminal result and profile expiration before and after each run. Use the visible short stamp to distinguish installed copies.

| Scenario | Acceptance evidence | Result |
| --- | --- | --- |
| USB bootstrap | Install the unsigned signer over USB using iLoader and open it on the iPhone. | User confirmed install and launch through build 5 |
| Trusted Remote Pairing | Import the USB Remote Pairing record. With USB unplugged, **Check Connection** receives a live response from this iPhone. | User reported trusted connection |
| Apple authentication and provisioning | With the PC off, Apple sign-in and 2FA succeed with local ADI. Apple issues a development certificate and profile for the correct team and iPhone. | User confirmed sign-in on build 5 on November 22, 2026. Also reported success on the first Storage Probe installation. PC power state and profile expiry were not recorded |
| First install | With the PC unplugged and off, import build 1. Storage Probe opens with build 1 and a new install stamp. Save a value such as `probe-431`. | User reported success following the first-install instructions. PC power state, install stamp and saved value were not independently recorded |
| Repeat refresh | Refresh build 1. The install stamp changes and the saved value remains. Repeat when Apple issues a later expiry and record the new date. | User reported success on iPhone. Exact expiry and PC power state were not recorded separately |
| In-place upgrade | Import and install build 2 with build 1 still present. Confirm build 2, a new install stamp and the original saved value. | Pending |
| Self-refresh | Choose **Refresh All**. Confirm the probe finishes before the signer updates. Reopen the signer and check the receipt, same identity, retained Keychain session and later expiry. A reinstall with the same expiry is partial evidence. | Pending |
| Reboot with PC off | Reboot the iPhone, unlock, reconnect LocalDevVPN, and rediscover the port if needed. Refresh Storage Probe again and confirm the saved value. | Pending |
| Interrupted refresh | Disconnect the local tunnel or stop the signer during an install attempt. Check the prior receipt and the pending state. Reconnect and retry in place. | Pending |
| USB recovery | Reinstall the original signer IPA over USB with the same account and bundle identity. Rehearse in place, then repeat after a real expiry. Check that the signer launches and its stored setup remains. | Pending |
| AetherMedia | After the proof passes, add support for its packaging and entitlements. Verify the existing signed identity before update, then confirm watch history and settings survive. | Pending |

## Build 6 app imports

Build 6 compiled with Xcode 27.2 in [run 45061541738](https://github.com/Kbryce0902/personal-signer-ios/actions/runs/45061541738) from `72c02be4a7ada86105ed2575df7944181e198c98`. The downloaded unsigned arm64 iPhoneOS IPA passed archive, identity, build-number, and SHA-256 verification. Its SHA-256 is `1fc5fd850ebeca55aa512dd3f5085cd68f5ee1e66699c051c9cfedf6b03ca6cb`. Hardware tests for personal-app imports and installed identity lookup are pending.

Build 6 imports development IPAs with one iPhone app, displays per-app status, and keeps a protected archive and separate install receipt and pending record for each source bundle ID. It reads build 5's Probe receipt and moves its saved archive to the new import directory. The app accepts numeric build numbers with up to three components.

For an app without a receipt, the installer checks its original bundle ID and the common same-team suffix used by the USB tool. An already installed app must expose an application identifier that matches the Apple-issued profile. Apps with receipts reuse their pinned signing identity. The installer leaves existing apps installed and sends the replacement only after validating the profile. An IPA whose existing copy used a different rename needs a build with the exact installed bundle identifier. The minimuxer app lookup patch is applied at build time to its pinned source.

The first release supports single-app IPAs without app extensions or nested apps. It does not request restricted capabilities. Import accepts local archives up to 256 MB. Refresh All handles confirmed managed apps before the signer. Builds in Files can be replaced in place by importing the newer IPA. Expiration reminders at 48 and 24 hours are opt-in. Refresh remains manual in this build.

## Build 7 · two apps and independent signer renewal

The user reported several days of working use, one usable personal app slot, and the 256 MB ceiling. Build 6 kept receipts even after a phone-side uninstall and offered no way to exclude an old app. This could reintroduce Storage Probe during a refresh. The exact prior device occupancy is unknown.

- Show two managed app positions and the signer. Migrate up to two prior receipts with matching saved archives, preferring non-Probe apps and recent confirmations. **Stop Managing** persists the selection and cancels that app’s reminders. Removing a saved IPA leaves the signing identity and pending record intact. Neither action uninstalls anything. iOS counts other free-development apps too.
- The new **Refresh Signer** action uses only the running signer. Stage a writable copy in protected storage and keep the exact profile identity. Skip the disruptive install if Apple returns no later expiry. The staged stamp, identity, build, profile UUID and expiry must match on relaunch. **Refresh All** looks up each selected app, stops on a missing app or failure, and otherwise submits the signer last. Use the independent button if a failed app blocks renewal.
- One app bundle per IPA. ZIPFoundation 0.9.21 at `e7048f0569f0ba37df26f8357f560b9d25e9a284` reads ZIP64 and streams stored and deflated files with size and CRC checks. The MIT notice ships in the app. Copying and AFC upload use 1 MiB chunks, decompression uses 256 KiB chunks. File work runs off the main actor. Keep 128 MiB spare and budget for two unpacked copies before extraction. No fixed compressed, expanded or resource byte ceiling. Archive metadata limits remain at 200,000 paths, 32 MiB of path text, 1,024 bytes per path and a 4 MiB app plist. Actual feasibility depends on free storage, signing memory, the device and iOS installation services.
- The build verifies the compiled AppIcon, license, unsigned bundle, device platform and checksums. Existing local dependency checkouts from build 6 need a fresh minimuxer checkout to pick up the updated patch. From the repository root, use a fresh clone or move the previous `.build-dependencies/minimuxer` aside before running `bash scripts/build-ipas.sh`.

### Build 7 verification

[Actions run 49048247741](https://github.com/Kbryce0902/personal-signer-ios/actions/runs/49048247741) built source `c175c5a8e5f7dc33f43e84600d56a5536bad676c` with Xcode 27.2 (27B52). The release copy `PersonalSigner-build-7-unsigned.ipa` is 10,558,655 bytes, SHA-256 `b77e37c2d3ecb71d35163bf952053b4491f07b40e08f05fb08982811cf407a12`. The downloaded archive matched GitHub's digest. Running `python3 scripts/verify-ipas.py ../build7/ipas` against the extracted artifact passed all three checksums, arm64 iPhoneOS metadata, no embedded profile, correct build numbers, icon and ZIPFoundation notice. The existing Bonjour delegate isolation warnings need attention before switching the project to Swift 6 language mode.

The host test `bash scripts/test-signer.sh` passed two distinct IPA imports, 257 MiB stored and 520 MiB deflated resources with ZIP64 local headers, unsafe paths, nested extension rejection, CRC mismatch, legacy receipt migration, two selections, duplicates, overflow rejection, pause and persisted retry state. These are synthetic archive and state tests on macOS. The fixtures have no runnable app executable. On-device signing, the AFC upload and renewal still require iPhone testing.

### Next hardware checks

Install over the old signer using iLoader with the same Apple Account and bundle ID options. Keep the old install. Check Apple sign-in, pairing and previous app records. Unplug the phone, power down the PC, reconnect Wi-Fi and LocalDevVPN, and record the old signer expiry. Use **Refresh Signer** while the profile is valid. Reopen, verify the confirmation and a later expiry. If Apple offers no extension, retry before expiry. The phone still needs USB recovery if the signer expires.

Test two distinct app IDs including a real IPA over 256 MiB. Check both apps launch and keep their local values. Try **Refresh All** with both slots assigned, then confirm both receipts and the signer relaunch. Pause a deleted test app and verify it stays paused across launch. Check a tunnel interruption, a reboot, and USB recovery. The user’s general success report does not establish any of these build 7 results.

## Build 8 • link installed apps and renew in place

Build 7 only enrolled an IPA after a confirmed install. A phone could already have both apps installed while the plan showed only one. Its generic .installApp message discarded the iOS reason, so the historical failure cannot be attributed to a specific cause. Keep the existing installations. Test linking an existing second app, then refresh it and verify both apps launch with their data. Only the device can confirm this end to end.

### Recovery and verification

Use iLoader with the same account and bundle ID options to update the signer in place. Do not uninstall it. Connect LocalDevVPN on Wi-Fi, keep the phone unlocked, then tap **Check Installed Apps**. The list covers matches to saved IPAs and reported free profiles. An unmatched profile alone never proves an installation. Use **Link Installed App** under the second saved IPA. Import it first if absent. Verify both apps remain in the plan after restarting Personal Signer. The link itself does not issue a receipt, reset a pending attempt or renew a profile.

Use **Refresh** on each app independently, then **Refresh All**. For an unchanged build on a managed app, the signer can request a profile-only update if the new profile covers the earlier certificates. It checks the returned profile bytes, UUID and installed target after the request. Profile presence cannot prove that iOS will launch the app. Verify launch and retained data separately. Missing or unsuitable profiles and changed builds use the full installation path. Use **Install Saved Build** to force replacement of a same-number build. The signer itself always uses the existing relaunch verification. A failure in the queue still stops it. **Refresh Signer** remains available separately.

The macOS tests cover linking two installed identities, deduplicating aliases, retaining a prior pending job without creating a receipt, persisting both choices, rejecting foreign identities and testing profile eligibility and error mapping. The test app executables are placeholders. The device lookup, Apple provisioning and profile installation services require a real paired iPhone.

### Build 8 artifact

[Actions run 49066759181](https://github.com/Kbryce0902/personal-signer-ios/actions/runs/49066759181) succeeded with Xcode 27.2 on commit `ee22977ffe16986055be0b0b29355b38abb476dd`. The downloaded artifact matched GitHub’s SHA-256. All three IPA checksums and the local verifier passed. The release copy `PersonalSigner-build-8-unsigned.ipa` is 10,598,190 bytes, SHA-256 `75f85f3100c607cfabfeb14fd971ad0044ade33f85b1763e1e3ad92649ad76b2`. The arm64 iPhoneOS executable contains all three new action labels. Hardware verification remains open.

## Build 9 • signing setup

Build 8 allowed IPA imports without pairing or sign-in, yet showed “Ready to sign” for any newly imported archive. If Remove Saved IPA worked and Link Installed App was disabled, the current installation had no detected pairing record. The screenshot alone does not explain why. Sign and Install also needs a valid local Apple session.

Build 9 offers the next setup action on each eligible app and displays the missing requirements at the top. It rechecks protected storage and the Apple session on foreground entry. Linking still needs pairing only. Signing and refresh need both. Neither importing a pairing file nor signing in silently installs an app.

[Actions run 49095714475](https://github.com/Kbryce0902/personal-signer-ios/actions/runs/49095714475) passed with Xcode 27.2 on commit `8b4c63776acb81d98d366de50d3c91cbde491f9d`. The release copy `PersonalSigner-build-9-unsigned.ipa` is 10,611,430 bytes, SHA-256 `f2c5213fd60b35ce0f5c7857942f3f04b119bf1fccbf3b169c1072ea21f7c822`. The Actions archive digest, individual IPA checksums, device platform, build number, unsigned package and compiled setup prompts were verified. All four pairing and sign-in state combinations passed in the host tests. Verify file import, connection, Apple sign-in and both installed apps on the phone.

## Build 10 • investigate an iOS free-app rejection

Build 9 reported only the signer and one custom app after the second app was deleted, yet the installer returned a limit error. The older message hid the identifiers named by iOS and the scan omitted profiles without a matching installation. This is a confirmed reporting gap. The historical third identifier is unknown.

The new report separates matches, unmatched profiles and the last installer response. Review is local. Never assume a profile is unused from its absence in the plan. Removal requires selecting a known app, explicit confirmation, two checks for installed apps, a fresh profile and device check, and a verified protected backup. Keep apps and certificates intact. Real-device behavior is still unverified.

[Actions run 49098326642](https://github.com/Kbryce0902/personal-signer-ios/actions/runs/49098326642) passed with Xcode 27.2 on commit `c274ba13554276198d24b4e7288b34d015b31ec3`. The release copy `PersonalSigner-build-10-unsigned.ipa` is 10,669,189 bytes, SHA-256 `5af05d22c3bbe67f119b18ba3c662b4103d546b307f4f619f9e52abdb437da5a`. The downloaded archive matched GitHub’s digest, and all three IPAs passed local verification. Host tests covered team-prefixed identifier filtering, unmatched record eligibility, active installations, foreign teams, known extensions and missing inventory. The existing Bonjour concurrency warnings remain. For an existing checkout, use a fresh minimuxer checkout with the new patch. A fresh failed install is required to capture any IDs from iOS. Test scan, profile backup and optional restoration with a disposable test app before relying on them. Avoid removing unfamiliar profiles.
