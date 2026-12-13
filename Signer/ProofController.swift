import Foundation
import Minimuxer
import SideSign
import SwiftUI
import UIKit
import UserNotifications

enum SetupFile: String, Identifiable {
    case pairing, ipa, certificate

    var id: String { rawValue }
}

@MainActor
final class ProofController: ObservableObject {
    @Published private(set) var ready = false
    @Published private(set) var busy = false
    @Published private(set) var status = "Open this build on the iPhone with its USB-installed development profile."
    @Published private(set) var pairingImported = false
    @Published private(set) var signedIn = false
    @Published private(set) var apps: [ImportedApp] = []
    @Published private(set) var state = ProofState()
    @Published private(set) var ownExpiration: Date?
    @Published private(set) var verification: TwoFactorRequest?
    @Published private(set) var waitingForRelaunch = false
    @Published private(set) var found: [String: InstalledApp] = [:]
    @Published private(set) var checked = false
    @Published private(set) var checkIncomplete = false
    @Published private(set) var profileReviews: [ProfileReview] = []
    @Published private(set) var lastLimitIDs: [String] = []
    @Published private(set) var lastLimitTarget: String?
    @Published private(set) var restoreIDs: [UUID] = []

    private func resetReport() {
        checked = false
        found = [:]
        profileReviews = []
    }

    func installedName(_ id: String) -> String {
        if id == Bundle.main.bundleIdentifier { return "Personal Signer" }
        if id == ImportedApp.probeBundleID || id.hasPrefix(ImportedApp.probeBundleID + ".") { return "Storage Probe" }
        let suffix = "." + ((try? Self.runningProfile().teamIdentifier) ?? "")
        return apps.first { $0.id == id || $0.id + suffix == id || state.target(for: $0.id)?.bundleID == id }?.name ?? id
    }

    private struct Runtime {
        let files: ProofFiles
        let apple: AppleSigning
        let device: PairedDevice
    }

    private var runtime: Runtime?
    private var verificationContinuation: CheckedContinuation<TwoFactorResponse, Never>?

    var setup: SigningSetup {
        SigningSetup(hasPairing: pairingImported, signedIn: signedIn)
    }

    // Returning from Files or unlocking can change access to protected storage.
    func recheckSetup() {
        guard let runtime, !busy, !waitingForRelaunch, UIApplication.shared.isProtectedDataAvailable else { return }
        let before = setup
        pairingImported = runtime.device.hasPairing
        do {
            let team = try Self.runningProfile().teamIdentifier
            signedIn = try runtime.apple.isSignedIn(teamID: team)
            if setup != before { status = setup.guidance }
        } catch {
            signedIn = false
            status = Self.display(error, fallback: "Couldn’t check Apple sign-in. Unlock the phone and try again.")
        }
    }

    func start() async {
        guard runtime == nil else { return }
        do {
            let files = try ProofFiles()
            let apple = AppleSigning()
            let device = PairedDevice(files: files)
            let profile = try Self.runningProfile()
            let identity = try AppIdentity(profile: profile)
            var saved = try files.readState()
            ownExpiration = profile.expirationDate
            pairingImported = device.hasPairing
            signedIn = try apple.isSignedIn(teamID: identity.teamID)
            apps = try await Task.detached(priority: .userInitiated) {
                try files.cleanStagingOnLaunch()
                return try files.importedApps()
            }.value
            saved.managedIDs = saved.selected(from: apps)
            restoreIDs = Self.backups(files)
            runtime = Runtime(files: files, apple: apple, device: device)
            ready = true
            state = saved
            checkPreviousInstall(profile: profile, files: files)
        } catch {
            status = Self.display(error, fallback: "The saved proof state could not be opened. Unlock the iPhone and reopen the signer.")
        }
    }

    func importFile(_ kind: SetupFile, url: URL, certificatePassword: String = "") async {
        await run("Reading the selected file…", fallback: "The file could not be imported. Check its format and try again.") { runtime in
            switch kind {
            case .pairing:
                try runtime.device.importPairing(from: url)
                pairingImported = true
                resetReport()
                lastLimitIDs = []
                lastLimitTarget = nil
                status = "Pairing record imported. Connect LocalDevVPN and tap Check Connection. " + (signedIn ? "" : setup.guidance)
            case .ipa:
                let signer = try AppIdentity(profile: Self.runningProfile())
                let files = runtime.files
                let app = try await Task.detached(priority: .userInitiated) {
                    try files.importIPA(from: url, signerBundleID: signer.bundleID)
                }.value
                apps.removeAll { $0.bundleID == app.bundleID }
                apps.append(app)
                let next = setup.canSign
                    ? (isManaged(app) ? "Tap Refresh for a newer build." : "Link the installed copy or sign and install a new app.")
                    : setup.guidance
                status = "Saved \(app.name). \(next)"
            case .certificate:
                let bytes = try ProofFiles.readImport(url, maxBytes: 1024 * 1024)
                let identity = try AppIdentity(profile: Self.runningProfile())
                try await runtime.apple.importCertificate(data: bytes, password: certificatePassword, teamID: identity.teamID)
                status = "Personal Team development certificate stored in the Keychain."
            }
        }
    }

    func checkAppleSetup() async {
        await run("Checking local Apple authentication…", fallback: "The local Apple authentication check failed.") { runtime in
            try await runtime.apple.checkLocalAuthentication()
            status = "Local Apple authentication is ready. Sign in with your Apple Account."
        }
    }

    func signIn(appleID: String, password: String) async {
        await run("Signing in with Apple…", fallback: "Apple sign-in failed. Verify the account and network, then retry.") { runtime in
            let identity = try AppIdentity(profile: Self.runningProfile())
            try await runtime.apple.signIn(appleID: appleID, password: password, teamID: identity.teamID) { [weak self] request in
                guard let self else { return .cancel }
                return await self.waitForVerification(request)
            }
            signedIn = true
            status = "Signed in to the same Personal Team that installed this signer."
        }
    }

    func answerVerification(_ response: TwoFactorResponse) {
        let continuation = verificationContinuation
        verificationContinuation = nil
        verification = nil
        continuation?.resume(returning: response)
    }

    func verifyConnection(peer: String, port: String) async {
        await run("Checking the local paired connection…", fallback: "The paired device didn't respond. Unlock the iPhone, connect LocalDevVPN and Wi-Fi, and check the Remote Pairing port.") { runtime in
            _ = try await connect(runtime, peer: peer, port: port, profile: Self.runningProfile())
            status = "This iPhone answered through the trusted local pairing."
        }
    }

    var installedApps: [ImportedApp] {
        (state.managedIDs ?? []).compactMap { id in apps.first { $0.bundleID == id } }
    }

    func isManaged(_ app: ImportedApp) -> Bool {
        state.managedIDs?.contains(app.bundleID) == true
    }

    func checkInstalled(peer: String, port: String) async {
        await run("Checking this iPhone…", fallback: "Couldn’t read the installed apps. Check the tunnel and retry.") { runtime in
            resetReport()
            let profile = try Self.runningProfile()
            _ = try await connect(runtime, peer: peer, port: port, profile: profile)
            try await scan(runtime, signer: AppIdentity(profile: profile))
            status = "Found \(found.count) app matches and \(profileReviews.count) unmatched profiles. Only iOS determines the app limit."
        }
    }

    private func savedIDs(_ signer: AppIdentity) -> Set<String> {
        var ids = Set([ImportedApp.probeBundleID] + apps.map(\.id) + (state.apps?.keys.map { $0 } ?? []))
        for id in Array(ids) {
            let alternate = id + "." + signer.teamID
            if ImportedApp.supportsBundleID(alternate) { ids.insert(alternate) }
        }
        return ids
    }

    private var protectedIDs: Set<String> {
        let ids = state.managedIDs ?? []
        return Set(ids + ids.compactMap { state.target(for: $0)?.bundleID })
    }

    private func scan(_ runtime: Runtime, signer: AppIdentity) async throws {
        resetReport()
        let profiles = try? await runtime.device.freeProfiles()
        let inventory = try? await runtime.device.inventory()
        let own = signer.bundleID
        let known = savedIDs(signer)
        let listed = lastLimitIDs.map { String($0.dropFirst(11)) }
        let profileIDs = Set((profiles ?? []).map(\.bundleIdentifier))
        var ids = known.union(profileIDs).union(listed).union([own])
        for (id, development) in inventory ?? [:] where development { ids.insert(id) }
        var incomplete = !profileIDs.contains(own) || inventory?[own] == nil
        var results = [String: InstalledApp]()
        var absent = Set<String>()
        for id in ids.sorted() {
            do {
                if let app = try await runtime.device.installedApp(bundleID: id) {
                    guard app.bundleID == id else { incomplete = true; continue }
                    results[id] = app
                } else if inventory?[id] != nil {
                    incomplete = true
                    results[id] = InstalledApp(bundleID: id, applicationID: nil, teamID: nil, build: nil)
                } else {
                    absent.insert(id)
                }
            } catch { incomplete = true }
        }
        guard results[own] != nil else {
            throw ProofIssue.message("iOS didn’t return the running signer. Reconnect LocalDevVPN and check again.")
        }
        found = results
        checkIncomplete = incomplete
        profileReviews = (profiles ?? []).compactMap { profile -> ProfileReview? in
            let id = profile.bundleIdentifier
            guard absent.contains(id) else { return nil }
            let removable = !incomplete && (try? AppIdentity(profile: profile)).map { identity in
                ProfileReview.eligible(identity, signer: signer, inventory: inventory, protected: protectedIDs,
                                       known: known, lookupAbsent: true)
            } == true
            return ProfileReview(id: profile.uuid, bundleID: id, expiration: profile.expirationDate, removable: removable)
        }.sorted { $0.bundleID < $1.bundleID }
        checked = true
    }

    private static func backupFolder(_ files: ProofFiles) -> URL {
        files.root.appendingPathComponent("ProfileRecovery", isDirectory: true)
    }

    private static func backups(_ files: ProofFiles) -> [UUID] {
        let entries = try? FileManager.default.contentsOfDirectory(at: backupFolder(files), includingPropertiesForKeys: nil)
        return (entries ?? []).filter { $0.pathExtension == "mobileprovision" }.compactMap {
            UUID(uuidString: $0.deletingPathExtension().lastPathComponent)
        }
    }

    private static func backup(_ files: ProofFiles, id: UUID) -> URL {
        backupFolder(files).appendingPathComponent(id.uuidString + ".mobileprovision")
    }

    func backupName(_ id: UUID) -> String {
        guard let runtime else { return id.uuidString }
        return (try? ProvisioningProfile(fileURL: Self.backup(runtime.files, id: id)))?.bundleIdentifier ?? id.uuidString
    }

    func removeUnmatched(_ review: ProfileReview, peer: String, port: String) async {
        await run("Rechecking the selected profile…", fallback: "Removal couldn’t be verified. Check Installed Apps again before retrying.") { runtime in
            let running = try Self.runningProfile()
            let signer = try AppIdentity(profile: running)
            let udid = try await connect(runtime, peer: peer, port: port, profile: running)
            try await scan(runtime, signer: signer)
            guard review.removable, review.id != running.uuid,
                  profileReviews.contains(where: { $0.id == review.id && $0.bundleID == review.bundleID && $0.removable }),
                  let profile = try await runtime.device.freeProfiles().first(where: { $0.uuid == review.id }),
                  profile.bundleIdentifier == review.bundleID, profile.teamIdentifier == signer.teamID,
                  profile.deviceIDs.contains(where: { AppleSigning.sameUDID($0, udid) }),
                  try await runtime.device.installedApp(bundleID: review.bundleID) == nil else {
                throw ProofIssue.message("The profile is protected or the device changed. Nothing was removed.")
            }
            let folder = Self.backupFolder(runtime.files)
            try ProofFiles.makeDirectory(folder)
            let url = Self.backup(runtime.files, id: profile.uuid)
            try ProofFiles.write(profile.data, to: url)
            guard try Data(contentsOf: url) == profile.data else {
                throw ProofIssue.message("Backup verification failed. Nothing was removed.")
            }
            restoreIDs = Self.backups(runtime.files)
            resetReport()
            try await runtime.device.removeProfile(profile.uuid)
            let after = try await runtime.device.freeProfiles()
            guard after.contains(where: { $0.bundleIdentifier == signer.bundleID }),
                  !after.contains(where: { $0.uuid == profile.uuid }) else {
                throw ProofIssue.message("Couldn’t verify removal. A protected backup is available.")
            }
            try? await scan(runtime, signer: signer)
            status = "Removed the selected profile for \(profile.bundleIdentifier). Retry Sign and Install to check the limit."
        }
    }

    func restoreProfile(_ id: UUID, peer: String, port: String) async {
        await run("Restoring the selected profile…", fallback: "Restoration couldn’t be verified. The backup was kept.") { runtime in
            let running = try Self.runningProfile()
            let signer = try AppIdentity(profile: running)
            let udid = try await connect(runtime, peer: peer, port: port, profile: running)
            let url = Self.backup(runtime.files, id: id)
            let profile = try ProvisioningProfile(fileURL: url)
            guard profile.uuid == id, profile.isFreeProvisioningProfile, profile.teamIdentifier == signer.teamID,
                  profile.bundleIdentifier != signer.bundleID, profile.expirationDate > Date(),
                  profile.deviceIDs.contains(where: { AppleSigning.sameUDID($0, udid) }) else {
                throw ProofIssue.message("The backup is expired or incompatible. Keep your apps installed.")
            }
            let current = try await runtime.device.freeProfiles()
            guard !current.contains(where: { $0.bundleIdentifier == profile.bundleIdentifier && $0.uuid != id }) else {
                throw ProofIssue.message("Another profile exists for this app. The backup was left untouched.")
            }
            if !current.contains(where: { $0.data == profile.data }) { try await runtime.device.renew(profile) }
            guard try await runtime.device.freeProfiles().contains(where: { $0.data == profile.data }) else {
                throw ProofIssue.message("Restoration couldn’t be verified. The backup was kept.")
            }
            try FileManager.default.removeItem(at: url)
            restoreIDs = Self.backups(runtime.files)
            resetReport()
            status = "Verified the restored profile for \(profile.bundleIdentifier)."
        }
    }

    // Look up both forms even after a failed attempt. A pending receipt is not evidence of an install.
    private func locate(_ app: ImportedApp, device: PairedDevice, signer: AppIdentity) async throws -> InstalledApp? {
        let alternateID = app.id + "." + signer.teamID
        let original = try await device.installedApp(bundleID: app.id)
        let suffixed = ImportedApp.supportsBundleID(alternateID)
            ? try await device.installedApp(bundleID: alternateID) : nil
        guard original == nil || suffixed == nil else {
            throw ProofIssue.message("Two installed copies of \(app.name) match. Use the IPA with the exact installed bundle ID.")
        }
        return original ?? suffixed
    }

    func link(_ app: ImportedApp, peer: String, port: String) async {
        await run("Finding \(app.name)…", fallback: "Couldn’t link the app. Check the tunnel and try again.") { runtime in
            let profile = try Self.runningProfile()
            let signer = try AppIdentity(profile: profile)
            _ = try await connect(runtime, peer: peer, port: port, profile: profile)
            guard let installed = try await locate(app, device: runtime.device, signer: signer) else {
                throw ProofIssue.message("No installed copy of \(app.name) matched. Check its bundle ID or use Sign and Install.")
            }
            let prior = state.receipt(for: app.id)?.identity
            let trusted = prior?.bundleID == installed.bundleID ? prior : nil
            guard let applicationID = installed.applicationID ?? trusted?.applicationID,
                  installed.teamID.map({ $0 == signer.teamID }) ?? true else {
                throw ProofIssue.message("Couldn’t verify \(app.name)’s installed signing identity. Keep it installed and check the original account.")
            }
            let identity = AppIdentity(bundleID: installed.bundleID, teamID: signer.teamID, applicationID: applicationID)
            var updated = state
            try updated.link(app.id, identity: identity, signer: signer)
            try saveState(updated, files: runtime.files)
            found[installed.bundleID] = installed
            status = "Linked \(app.name) without reinstalling. Its expiration hasn’t changed. Tap Refresh to renew it."
        }
    }

    func stopManaging(_ app: ImportedApp) {
        guard let runtime, !busy, !waitingForRelaunch else { return }
        do {
            var next = state
            next.managedIDs?.removeAll { $0 == app.bundleID }
            try saveState(next, files: runtime.files)
            UNUserNotificationCenter.current().removePendingNotificationRequests(
                withIdentifiers: [48, 24].map { "expires.\(app.bundleID).\($0)" })
            status = "\(app.name) is out of Refresh All. Its IPA and signing identity are saved. An installed copy still counts toward iOS’s limit."
        } catch {
            status = "Couldn’t save the change. Try again after unlocking the iPhone."
        }
    }

    func removeArchive(_ app: ImportedApp) {
        guard let runtime, !busy, !waitingForRelaunch, !isManaged(app) else { return }
        do {
            try FileManager.default.removeItem(at: runtime.files.ipaURL(for: app.bundleID))
            apps.removeAll { $0.bundleID == app.bundleID }
            status = "Removed the saved IPA. Any installed copy and its data are unchanged."
        } catch {
            status = "Couldn’t remove that saved IPA. Unlock the iPhone and retry."
        }
    }

    func install(_ app: ImportedApp, peer: String, port: String, reinstall: Bool = false) async {
        await run("Connecting to this iPhone…", fallback: "The install was not confirmed. Check the local tunnel and Apple sign-in, then retry.") { runtime in
            var plan = state
            try plan.enroll(app.bundleID)
            let profile = try Self.runningProfile()
            let udid = try await connect(runtime, peer: peer, port: port, profile: profile)
            try await install(app, runtime: runtime, udid: udid, signer: AppIdentity(profile: profile), reinstall: reinstall)
        }
    }

    func refresh(peer: String, port: String, signerOnly: Bool) async {
        await run("Connecting to this iPhone…", fallback: "Refresh stopped. Check Apple sign-in and the tunnel, then retry.") { runtime in
            let profile = try Self.runningProfile()
            let signer = try AppIdentity(profile: profile)
            let udid = try await connect(runtime, peer: peer, port: port, profile: profile)
            if !signerOnly {
                for app in installedApps {
                    do {
                        try await install(app, runtime: runtime, udid: udid, signer: signer, requireInstalled: true)
                    } catch {
                        let detail = Self.display(error, fallback: "Installation was not confirmed. Check the tunnel and retry.")
                        throw ProofIssue.message("\(app.name) stopped the queue. \(detail) You can still tap Refresh Signer separately.")
                    }
                }
            }
            try await performInstall(
                runtime, build: Self.runningBuildNumber(), bundleID: signer.bundleID,
                name: "Personal Signer", udid: udid, signerIdentity: signer,
                expectedIdentity: signer, installed: nil, sourceBundleID: nil
            )
        }
    }

    private func install(_ app: ImportedApp, runtime: Runtime, udid: String, signer: AppIdentity, requireInstalled: Bool = false, reinstall: Bool = false) async throws {
        let receipt = state.receipt(for: app.bundleID)
        let pending = state.pendingInstall(for: app.bundleID)
        let pinned = state.target(for: app.id)
        status = "Checking the installed identity for \(app.name)…"
        let installed = try await locate(app, device: runtime.device, signer: signer)
        let targetID = installed?.bundleID ?? pinned?.bundleID ?? app.bundleID
        if let pinned, targetID != pinned.bundleID {
            throw ProofIssue.message("The installed copy of \(app.name) differs from the saved target. Check Installed Apps and link the original copy.")
        }
        if let installed, pinned == nil, installed.applicationID?.isEmpty != false {
            throw ProofIssue.message("iOS did not report the signing identity for \(app.name). Keep the installed copy and use its original signing tool for updates.")
        }
        if requireInstalled && installed == nil {
            throw ProofIssue.message("iOS couldn't find this app. Stop Managing it if removed, or refresh it individually to reinstall.")
        }
        try state.checkTarget(targetID, for: app.id, signer: signer)
        if let installed {
            guard installed.bundleID == targetID,
                  installed.teamID.map({ $0 == signer.teamID }) ?? true,
                  installed.applicationID.map({ id in
                      id.hasSuffix("." + targetID) && (pinned == nil || pinned?.applicationID == id)
                  }) ?? true else {
                throw ProofIssue.message("The installed copy of \(app.name) has a different signing identity. Keep it installed and use the original Apple Account and bundle ID.")
            }
            if let raw = installed.build, let current = AppBuildNumber(raw), app.build < current {
                throw ProofIssue.message("Import build \(current) or newer for \(app.name).")
            }
        }
        if let minimum = [receipt?.build, pending?.build].compactMap({ $0 }).max(), app.build < minimum {
            throw ProofIssue.message("Import build \(minimum) or newer for \(app.name).")
        }

        try await performInstall(
            runtime, build: app.build, bundleID: targetID, name: app.name, udid: udid,
            signerIdentity: signer, expectedIdentity: pinned, installed: installed, sourceBundleID: app.bundleID, reinstall: reinstall
        )
    }

    private func performInstall(
        _ runtime: Runtime, build: AppBuildNumber, bundleID: String, name: String, udid: String,
        signerIdentity: AppIdentity, expectedIdentity: AppIdentity?, installed: InstalledApp?,
        sourceBundleID: String?, reinstall: Bool = false
    ) async throws {
        let isSigner = sourceBundleID == nil
        status = "Preparing \(name)…"
        let files = runtime.files
        let stage = try files.newStagingDirectory()
        defer { try? FileManager.default.removeItem(at: stage) }

        let app: URL
        if let sourceBundleID {
            let info = try await Task.detached(priority: .userInitiated) {
                try files.inspectIPA(at: files.ipaURL(for: sourceBundleID), extractTo: stage)
            }.value
            guard info.build == build, info.bundleID == sourceBundleID else {
                throw ProofIssue.message("The selected IPA changed. Import the intended build again.")
            }
            let payload = stage.appendingPathComponent("Payload", isDirectory: true)
            let candidates = try FileManager.default.contentsOfDirectory(
                at: payload, includingPropertiesForKeys: [.isDirectoryKey]
            ).filter { $0.pathExtension == "app" }
            guard let only = candidates.first, candidates.count == 1 else {
                throw ProofIssue.message("The IPA must contain one app.")
            }
            app = only
            if sourceBundleID != bundleID {
                try files.setBundleID(bundleID, for: app)
            }
        } else {
            app = stage.appendingPathComponent("PersonalSigner.app", isDirectory: true)
            let source = Bundle.main.bundleURL
            try await Task.detached(priority: .userInitiated) {
                try files.stageSigner(from: source, at: app)
            }.value
        }

        let stamp = UUID()
        try ProofFiles.write(Data(stamp.uuidString.utf8), to: app.appendingPathComponent(ProofFiles.stampName))
        status = "Obtaining Apple provisioning for \(name)…"
        let signing = try await runtime.apple.prepare(
            name: name, bundleID: bundleID, udid: udid,
            bootstrapIdentity: signerIdentity, existingIdentity: expectedIdentity,
            installedApplicationID: installed?.applicationID
        )
        let profile = signing.profile
        var profileFallback = false
        if !reinstall, let sourceBundleID, state.managedIDs?.contains(sourceBundleID) == true,
           let installed, installed.build == build.value,
           let oldProfiles = try? await runtime.device.freeProfiles() {
            let identity = try AppIdentity(profile: profile)
            let matching = oldProfiles.filter { (try? AppIdentity(profile: $0)) == identity }
            let oldKeys = Set(matching.flatMap { $0.certificates.map { $0.serialNumber.lowercased() } })
            let newKeys = Set(profile.certificates.filter { $0.expiryDate > Date() }.map { $0.serialNumber.lowercased() })
            if InstallFeedback.canRenew(installed: installed.build, requested: build, oldKeys: oldKeys, newKeys: newKeys),
               let latest = matching.map(\.expirationDate).max(), profile.expirationDate >= latest {
                status = "Renewing \(name)’s profile in place…"
                let alreadyPresent = matching.contains { $0.uuid == profile.uuid && $0.data == profile.data }
                // An interrupted response can follow a successful write. Always verify the device state.
                if !alreadyPresent { try? await runtime.device.renew(profile) }
                if let currentProfiles = try? await runtime.device.freeProfiles(),
                   currentProfiles.contains(where: { $0.uuid == profile.uuid && $0.data == profile.data }),
                   let current = try? await runtime.device.installedApp(bundleID: bundleID),
                   current.bundleID == bundleID, current.build == build.value,
                   current.teamID.map({ $0 == identity.teamID }) ?? true,
                   current.applicationID.map({ $0 == identity.applicationID }) ?? true {
                    var updated = state
                    updated.record(InstallReceipt(identity: identity, build: build, profileID: profile.uuid,
                                                  expiresAt: profile.expirationDate, confirmedAt: Date()), for: sourceBundleID)
                    updated.setPending(nil, for: sourceBundleID)
                    try saveState(updated, files: files)
                    await scheduleReminders(name: name, id: sourceBundleID, expiration: profile.expirationDate)
                    status = profile.expirationDate > latest
                        ? "Verified a later profile for \(name). Open it to check launch."
                        : "Verified \(name)’s profile. Its expiration hasn’t advanced."
                    return
                }
                profileFallback = true
            }
        }
        if isSigner, let ownExpiration, profile.expirationDate <= ownExpiration {
            status = "Apple returned no later expiry for Personal Signer. The running copy is unchanged. Retry before it expires."
            return
        }
        status = "Signing \(name)…"
        try await signing.sign(app)
        let pending = PendingInstall(
            stamp: stamp, isSigner: isSigner, identity: try AppIdentity(profile: profile),
            build: build, profileID: profile.uuid, expiresAt: profile.expirationDate,
            previousExpiration: sourceBundleID.flatMap { state.receipt(for: $0)?.expiresAt } ?? (isSigner ? ownExpiration : nil),
            sourceBundleID: sourceBundleID
        )
        let stagingID = "dev.kellen.personalsigner." + stamp.uuidString
        status = "Sending \(name) to the paired installer…"
        try await runtime.device.stage(app, as: stagingID)
        var next = state
        if let sourceBundleID {
            next.setPending(pending, for: sourceBundleID)
        } else {
            next.pending = pending
        }
        try saveState(next, files: files)
        status = "Waiting for iOS to install \(name)…"
        do {
            try await runtime.device.install(stagingID: stagingID, appName: app.lastPathComponent)
        } catch {
            if let issue = error as? MinimuxerError, case .installApp(let reason) = issue,
               InstallFeedback.isLimit(reason) {
                lastLimitIDs = InstallFeedback.listedIDs(reason)
                lastLimitTarget = bundleID
                status = "iOS reported the app limit. Checking installed apps and profiles…"
                try? await scan(runtime, signer: signerIdentity)
            }
            let detail = Self.display(error, fallback: "The installer didn’t confirm completion.")
            let prefix = profileFallback ? "Profile renewal couldn’t be verified. " : ""
            throw ProofIssue.message("\(name) · \(prefix)\(detail)")
        }
        resetReport()
        if lastLimitTarget == bundleID { lastLimitTarget = nil; lastLimitIDs = [] }

        guard let sourceBundleID else {
            waitingForRelaunch = true
            status = "iOS reported completion. Reopen Personal Signer to verify the running copy."
            return
        }
        try next.enroll(sourceBundleID)
        next.record(pending.receipt(), for: sourceBundleID)
        next.setPending(nil, for: sourceBundleID)
        try saveState(next, files: files)
        await scheduleReminders(name: name, id: sourceBundleID, expiration: pending.expiresAt)
        if let previous = pending.previousExpiration, pending.expiresAt <= previous {
            status = "iOS confirmed \(name). The profile expiration didn't advance."
        } else {
            status = "iOS confirmed \(name). Open it to verify the installed copy."
        }
    }

    private func checkPreviousInstall(profile: ProvisioningProfile, files: ProofFiles) {
        guard let pending = state.pending else {
            status = setup.guidance
            return
        }
        guard pending.isSigner else {
            status = "An app installation was interrupted. Retry that app with the same build."
            return
        }
        let stampURL = Bundle.main.bundleURL.appendingPathComponent(ProofFiles.stampName)
        let actualStamp = try? String(contentsOf: stampURL, encoding: .utf8)
        guard actualStamp == pending.stamp.uuidString,
              (try? AppIdentity(profile: profile)) == pending.identity,
              (try? Self.runningBuildNumber()) == pending.build,
              profile.uuid == pending.profileID,
              profile.expirationDate == pending.expiresAt else {
            status = "The running signer doesn't match the pending self-refresh. Retry the queue or recover over USB."
            return
        }
        do {
            var next = state
            next.signer = pending.receipt()
            next.pending = nil
            try saveState(next, files: files)
            if let previous = pending.previousExpiration, pending.expiresAt <= previous {
                status = "Signer relaunch verified. The profile expiration didn't advance."
            } else {
                status = "Signer self-refresh verified after relaunch."
            }
        } catch {
            status = "The signer relaunched, but the receipt couldn't be saved. Reopen again to retry verification."
        }
    }

    private func connect(
        _ runtime: Runtime, peer: String, port: String, profile: ProvisioningProfile
    ) async throws -> String {
        let settings = try TunnelSettings(peer: peer, port: port)
        let device = try await runtime.device.connect(
            settings: settings, bootstrapProfile: profile, pinnedUDID: state.deviceUDID
        )
        if state.deviceUDID == nil {
            var next = state
            next.deviceUDID = device
            try saveState(next, files: runtime.files)
        }
        return device
    }

    func enableReminders() async {
        guard !busy else { return }
        let center = UNUserNotificationCenter.current()
        do {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                status = "Allow Personal Signer notifications in iPhone Settings to receive expiration reminders."
                return
            }
            await updateReminders()
            status = "Expiration reminders are enabled."
        } catch {
            status = "Expiration reminders could not be enabled."
        }
    }

    func updateReminders() async {
        if let ownExpiration {
            await scheduleReminders(name: "Personal Signer", id: "signer", expiration: ownExpiration)
        }
        for app in installedApps {
            if let receipt = state.receipt(for: app.bundleID) {
                await scheduleReminders(name: app.name, id: app.bundleID, expiration: receipt.expiresAt)
            }
        }
    }

    private func scheduleReminders(name: String, id: String, expiration: Date) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let hours = [48, 24]
        let requestIDs = hours.map { "expires.\(id).\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: requestIDs)
        for (hoursRemaining, requestID) in zip(hours, requestIDs) {
            let interval = expiration.timeIntervalSinceNow - Double(hoursRemaining * 3600)
            guard interval >= 1 else { continue }
            let content = UNMutableNotificationContent()
            content.title = "\(name) expires in \(hoursRemaining) hours"
            content.body = "Open Personal Signer to refresh it."
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: requestID, content: content, trigger: trigger))
        }
    }

    private func saveState(_ updated: ProofState, files: ProofFiles) throws {
        try files.save(updated)
        state = updated
    }

    private func waitForVerification(_ request: TwoFactorRequest) async -> TwoFactorResponse {
        await withCheckedContinuation { continuation in
            verificationContinuation = continuation
            verification = request
        }
    }

    private func run(
        _ heading: String, fallback: String, _ operation: (Runtime) async throws -> Void
    ) async {
        guard let runtime, !busy, !waitingForRelaunch else { return }
        busy = true
        status = heading
        let oldTimer = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        defer {
            UIApplication.shared.isIdleTimerDisabled = oldTimer
            busy = false
        }
        do {
            try await operation(runtime)
        } catch {
            status = Self.display(error, fallback: fallback)
        }
    }

    private static func runningProfile() throws -> ProvisioningProfile {
        let url = Bundle.main.bundleURL.appendingPathComponent(ProofFiles.profileName)
        guard let profile = try? ProvisioningProfile(fileURL: url),
              profile.isFreeProvisioningProfile,
              profile.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw ProofIssue.message("Use the copy installed over USB with your free Apple Account development profile.")
        }
        return profile
    }

    private static func runningBuildNumber() throws -> AppBuildNumber {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              let build = AppBuildNumber(raw) else {
            throw ProofIssue.message("The running signer's build number is invalid.")
        }
        return build
    }

    private static func display(_ error: Error, fallback: String) -> String {
        if let issue = error as? ProofIssue { return issue.localizedDescription }
        if let issue = error as? CocoaError, issue.code == .fileWriteOutOfSpace {
            return "The iPhone ran out of storage. Free space for staging and installing the app, then retry."
        }
        if let issue = error as? DeveloperPortalError {
            switch issue {
            case .incorrectCredentials, .appSpecificPasswordRequired, .authenticationHandshakeFailed:
                return "Apple couldn't complete sign-in. Check the Apple Account, password, and verification method."
            case .maximumAppIDLimitReached:
                return "Apple's Personal Team App ID limit was reached. Wait for an App ID to expire or free one you own."
            case .tooManyCertificates:
                return "Apple's certificate limit was reached. Import the existing development certificate from your USB installer."
            case .bundleIdentifierUnavailable:
                return "The app’s bundle ID is unavailable to this Personal Team. Check that the same signed identity is in use."
            case .accountRepairRequired:
                return "Apple requires an account action. Complete it on Apple's account website and sign in again."
            case .userCancelled:
                return "Apple sign-in canceled."
            default:
                return fallback
            }
        }
        if let issue = error as? ServerError, case .underlyingError(let code, _) = issue,
           code == 401 || code == 403 {
            return "Apple rejected the session. Sign in again and retry."
        }
        if let issue = error as? MinimuxerError {
            let diagnostic = issue.localizedDescription.lowercased()
            if diagnostic.contains("1016") || diagnostic.contains("not been unlocked") {
                return "Unlock the iPhone, keep it awake, and retry."
            }
            switch issue {
            case .pairingNotLoaded, .invalidPairing:
                return "The pairing couldn't be authenticated. Export a new Remote Pairing record over USB."
            case .noConnection, .notReachable, .noVPN, .invalidVPN, .noDevice:
                return "Connect LocalDevVPN and Wi-Fi, unlock the iPhone, and check the Remote Pairing port."
            case .lookupApps:
                return "Couldn't check the installed app identity. Unlock the iPhone and reconnect LocalDevVPN before retrying."
            case .installApp(let reason):
                return InstallFeedback.detail(reason)
            default:
                return fallback
            }
        }
        return fallback
    }
}
