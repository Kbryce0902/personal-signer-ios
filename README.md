# Personal Signer

Native SwiftUI iPhone signer using Apple Personal Team provisioning. Build 5 signed in on an iPhone 18 Pro Max on iOS 27.2.1. The user reported that Storage Probe installed and refreshed with its saved value intact. Build 10 reports iOS app-limit details, guides pairing and sign-in beside each saved IPA and can link two existing apps to the refresh plan without installing either of them again. The signer refreshes last or on its own. See [HANDOFF.md](HANDOFF.md) for hardware coverage.

The signer uses Apple Personal Team provisioning and an iPhone-approved Remote Pairing record. The App Store build of LocalDevVPN supplies the local tunnel. Embedding a Packet Tunnel Provider requires the `com.apple.developer.networking.networkextension` entitlement with the `packet-tunnel-provider` value. The free-signed signer relies on the companion for that capability. Apple sign-in generates authentication metadata locally with AppleAuth. Build 5 and later include that provider and keep its device state in the iOS Keychain. The app has no remote signing or anisette endpoint. [Apple Network Extensions entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.networking.networkextension) · [LocalDevVPN](https://apps.apple.com/us/app/localdevvpn/id6755608044) · [AnisetteKit](https://github.com/mahee96/AnisetteKit/tree/db8b41022697b6c19be8a5f01a1ce834145a2a26)

## Build the unsigned IPAs

Use a Mac with Xcode 27.2, the iPhoneOS SDK, Git and Python 3. The build script checks out pinned local copies of ZIPFoundation, minimuxer and AnisetteKit and verifies the pinned AppleAuth release archive. It applies the [installed-app lookup and streamed upload patch](scripts/minimuxer-app-lookup.patch) to minimuxer and the [native cleanup patch](scripts/anisette-cleanup.patch) to AnisetteKit. Xcode fetches the remaining pinned Swift packages and checksum-pinned frameworks. [Xcode 27.2 release notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_2-release-notes)

```bash
bash scripts/build-ipas.sh
```

Use a fresh clone for build 10, or move the old `.build-dependencies/minimuxer` checkout aside so the updated patch applies. The script runs the macOS archive and selection tests, builds arm64 device bundles with signing turned off, verifies the iPhoneOS Mach-O executables and bundle metadata, and writes these files under `build/ipas`. The **Build unsigned iOS IPAs** GitHub Actions workflow runs the same script on the `xcode-27` runner and supplies the files as an artifact.

| File | Purpose |
| --- | --- |
| `PersonalSigner-proof-unsigned.ipa` | Windows USB first install and recovery |
| `StorageProbe-build-1-unsigned.ipa` | First phone-only install and repeat refresh |
| `StorageProbe-build-2-unsigned.ipa` | In-place update with the same app identity |
| `SHA256SUMS` | Verify the IPAs after copying them |

The unsigned signer bundle ID is `dev.kellen.personalsigner.proof`. The USB installer can append the team ID. The running signer reads and retains the exact provisioned bundle ID, team and application identifier. Storage Probe uses `dev.kellen.personalsigner.storageprobe` across both builds.

Follow [WINDOWS-SETUP.md](WINDOWS-SETUP.md) for first install, pairing and recovery. Complete the device tests in [HANDOFF.md](HANDOFF.md) before use with AetherMedia.

Apple Personal Teams support three active development apps per device and seven-day profiles. The signer and Storage Probe use one slot each. Use the actual Apple profile expiry shown in the app. An install can return the same expiry when Apple reuses a profile. [Apple Personal Team limits](https://developer.apple.com/help/account/basics/about-your-developer-account/)

## Import and refresh your apps

An IPA can be imported before signing setup is complete. **Finish setup** and the action under each saved IPA tell you what is missing. A pairing record enables linking. A pairing record and Apple sign-in enable signing. Both operations check the connection when you use them. See [setup recovery](WINDOWS-SETUP.md#if-you-can-import-ipas-but-cannot-sign).

1. Update over the current signer with the same iLoader account and bundle settings. Connect LocalDevVPN, unlock the phone and check the pairing and sign-in.
2. For an app already on the phone, choose **Check Installed Apps**. Under **Saved IPAs**, import the matching IPA if needed. Choose **Link Installed App**. This verifies the target before adding it to the plan and leaves the current installation and expiry alone. For a new app, use **Sign and Install**. Use separate, single-app IPAs without extensions or nested apps. Bundled frameworks are supported.
3. If an old app is in the plan, use **Stop Managing**. That pauses refreshes and reminders while retaining the archive and identity. **Remove Saved IPA** frees archive storage. Neither action removes the installed app or frees its actual iOS slot. Count Storage Probe and other installed free-development apps when planning space. Deleting an app from iOS can erase its data.
4. Choose **Refresh Signer** to renew only this app before expiration. **Refresh All** processes the two managed apps first. A failed app stops the queue. The separate signer button still works independently. Reopen after a self-update and check the confirmation and new expiration. If Apple returns the same expiration, try later while the signer is still valid.
5. **Enable Expiration Reminders** schedules local notifications 48 and 24 hours before expiration. Refresh is manual. Keep the app open and the phone unlocked while it works.

### What Refresh verifies

**Check Installed Apps** compares the user app list and direct app lookups with free profiles and known app identifiers. Development signing metadata alone cannot determine which apps iOS counts. The inventory stays local. A limit rejection triggers a new scan. [Profile review and recovery](WINDOWS-SETUP.md#if-ios-reports-the-free-app-limit) describes optional single-profile removal for a deleted app. The results can be partial. The plan counts linked apps, and the phone determines whether it has room for a new installation.

**Refresh** can update a managed app's profile in place when its build, identity and signing certificates match. The signer reads back the profile and checks the installed build before recording a confirmation. A confirmed profile can have the same expiry. Test launch separately. If the profile cannot be verified, the signer can fall back to an in-place installation. For a replacement IPA with the same build number, tap **Install Saved Build**. Updates with higher build numbers take the full install path.

The old IPA and individual resource caps are removed. Allow room for the saved IPA and at least two unpacked copies plus 128 MiB before installation. iOS may need more. Signing memory, archive metadata checks, framework compatibility and the iOS installer still apply. The [App Store upload table](https://developer.apple.com/help/app-store-connect/reference/app-uploads/maximum-build-file-sizes/) does not establish a universal development IPA limit.

## Source and licenses

The original project code is available under AGPL-3.0-only. The linked source revisions are in `Package.resolved` and `scripts/fetch-build-dependencies.sh`. If distributing binaries, include complete corresponding source, build inputs and notices for the linked software. Consult the pinned license texts and framework build recipes.

| Component | Role | Source |
| --- | --- | --- |
| ZIPFoundation | Streaming IPA extraction | [MIT 0.9.21](https://github.com/weichsel/ZIPFoundation/tree/e7048f0569f0ba37df26f8357f560b9d25e9a284) |
| SideSign | Apple developer portal, profiles and signing | [Pinned GPL-3.0 source](https://github.com/SideStore/SideSign/tree/752d1ef602aa792a432ffa1e71646dc1ecf7363c) |
| AppleAuth | Local Apple authentication metadata in build 5 | [MIT source at v0.1.3](https://github.com/apple-auth/apple-auth/tree/v0.1.3) |
| AnisetteKit | SideSign header types and compatibility | [Pinned AGPL-3.0 source](https://github.com/mahee96/AnisetteKit/tree/db8b41022697b6c19be8a5f01a1ce834145a2a26) |
| minimuxer | Trusted pairing and developer installation | [Pinned AGPL-3.0 source](https://github.com/SideStore/minimuxer/tree/12be70dc2627307a16bfd2dc7a009080d5bec909) |
| iLoader | Separate Windows USB bootstrap and recovery tool | [v2.4.2 MIT source](https://github.com/nab138/iloader/tree/v2.4.2) |
| LocalDevVPN | Separate App Store-signed local tunnel | [App Store listing](https://apps.apple.com/us/app/localdevvpn/id6755608044) |

This project is for development sideloading.
