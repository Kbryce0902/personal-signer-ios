import Foundation
import Security
import ZIPFoundation
#if !SIGNER_TEST
import SideSign
#endif

enum ProofIssue: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

struct AppIdentity: Codable, Equatable {
    let bundleID: String
    let teamID: String
    let applicationID: String

    init(bundleID: String, teamID: String, applicationID: String) {
        self.bundleID = bundleID
        self.teamID = teamID
        self.applicationID = applicationID
    }

    #if !SIGNER_TEST
    init(profile: ProvisioningProfile) throws {
        guard let applicationID = profile.entitlements["application-identifier"] as? String,
              !applicationID.contains("*"),
              applicationID.hasSuffix("." + profile.bundleIdentifier),
              !profile.teamIdentifier.isEmpty else {
            throw ProofIssue.message("The development profile has no exact app identity.")
        }
        self.bundleID = profile.bundleIdentifier
        self.teamID = profile.teamIdentifier
        self.applicationID = applicationID
    }
    #endif
}

struct AppBuildNumber: Codable, Comparable, CustomStringConvertible {
    let value: String
    private let components: [Int]

    init?(_ value: String) {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count), value.utf8.count <= 30,
              value.utf8.allSatisfy({ $0 == 46 || (48...57).contains($0) }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == parts.count else { return nil }
        self.value = value
        self.components = numbers + Array(repeating: 0, count: 3 - numbers.count)
    }

    var description: String { value }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? (try? container.decode(Int.self)).map(String.init)
        guard let raw, let value = Self(raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid bundle build number")
        }
        self = value
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.components == rhs.components }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.components.lexicographicallyPrecedes(rhs.components)
    }
}

struct ImportedApp: Equatable, Identifiable {
    static let probeBundleID = "dev.kellen.personalsigner.storageprobe"

    let name: String
    let bundleID: String
    let build: AppBuildNumber

    var id: String { bundleID }

    static func supportsBundleID(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        return value.utf8.count <= 255 && parts.count >= 2 && parts.allSatisfy { !$0.isEmpty }
            && value.utf8.allSatisfy { $0 == 45 || $0 == 46 || (48...57).contains($0)
                || (65...90).contains($0) || (97...122).contains($0) }
    }
}

struct InstallReceipt: Codable, Equatable {
    let identity: AppIdentity
    let build: AppBuildNumber
    let profileID: UUID
    let expiresAt: Date
    let confirmedAt: Date
}

struct PendingInstall: Codable, Equatable {
    let stamp: UUID
    let isSigner: Bool
    let identity: AppIdentity
    let build: AppBuildNumber
    let profileID: UUID
    let expiresAt: Date
    let previousExpiration: Date?
    var sourceBundleID: String?

    func receipt(at date: Date = Date()) -> InstallReceipt {
        InstallReceipt(
            identity: identity, build: build, profileID: profileID,
            expiresAt: expiresAt, confirmedAt: date
        )
    }
}

struct ProofState: Codable {
    var deviceUDID: String?
    static let capacity = 2
    // Nil is the build 5/6 format. An empty array explicitly opts out of every app.
    var managedIDs: [String]?
    // A link identifies a verified installed copy. It is not an installation receipt.
    var linkedApps: [String: AppIdentity]?

    func target(for id: String) -> AppIdentity? {
        linkedApps?[id] ?? receipt(for: id)?.identity ?? pendingInstall(for: id)?.identity
    }

    func checkTarget(_ target: String, for source: String, signer: AppIdentity) throws {
        guard (target == source || target == source + "." + signer.teamID),
              target.lowercased() != signer.bundleID.lowercased() else {
            throw ProofIssue.message("This IPA doesn’t match the installed app identifier.")
        }
        for id in managedIDs ?? [] where id != source {
            if (self.target(for: id)?.bundleID ?? id).lowercased() == target.lowercased() {
                throw ProofIssue.message("Another saved IPA already manages that installed app.")
            }
        }
    }

    mutating func link(_ source: String, identity: AppIdentity, signer: AppIdentity) throws {
        try checkTarget(identity.bundleID, for: source, signer: signer)
        guard identity.teamID == signer.teamID,
              identity.applicationID == signer.teamID + "." + identity.bundleID,
              receipt(for: source).map({ $0.identity == identity }) ?? true,
              linkedApps?[source].map({ $0 == identity }) ?? true else {
            throw ProofIssue.message("The installed identity differs from this app’s original signing team or bundle ID. Keep the existing app.")
        }
        try enroll(source)
        var links = linkedApps ?? [:]
        links[source] = identity
        linkedApps = links
    }

    func selected(from apps: [ImportedApp]) -> [String] {
        let known = Set(apps.map(\.bundleID))
        let legacy = apps.compactMap { app -> String? in
            receipt(for: app.bundleID) == nil ? nil : app.bundleID
        }.sorted { left, right in
            if left == ImportedApp.probeBundleID { return false }
            if right == ImportedApp.probeBundleID { return true }
            return (receipt(for: left)?.confirmedAt ?? .distantPast) > (receipt(for: right)?.confirmedAt ?? .distantPast)
        }
        return Array((managedIDs ?? legacy).filter { known.contains($0) }.prefix(Self.capacity))
    }

    mutating func enroll(_ id: String) throws {
        var ids = managedIDs ?? []
        if ids.contains(id) { return }
        guard ids.count < Self.capacity else {
            throw ProofIssue.message("Both app slots are managed. Stop managing an old app first. iOS counts all installed free-development apps, including Storage Probe.")
        }
        ids.append(id)
        managedIDs = ids
    }

    var probe: InstallReceipt?
    var apps: [String: InstallReceipt]?

    func receipt(for bundleID: String) -> InstallReceipt? {
        apps?[bundleID] ?? (bundleID == ImportedApp.probeBundleID ? probe : nil)
    }

    mutating func record(_ receipt: InstallReceipt, for bundleID: String) {
        var records = apps ?? [:]
        records[bundleID] = receipt
        apps = records
        if bundleID == ImportedApp.probeBundleID { probe = nil }
    }
    var signer: InstallReceipt?
    var pending: PendingInstall?
    var pendingApps: [String: PendingInstall]?

    func pendingInstall(for bundleID: String) -> PendingInstall? {
        if let job = pendingApps?[bundleID] { return job }
        guard let pending, !pending.isSigner,
              (pending.sourceBundleID ?? ImportedApp.probeBundleID) == bundleID else { return nil }
        return pending
    }

    mutating func setPending(_ install: PendingInstall?, for bundleID: String) {
        var jobs = pendingApps ?? [:]
        jobs[bundleID] = install
        pendingApps = jobs
        if let pending, !pending.isSigner,
           (pending.sourceBundleID ?? ImportedApp.probeBundleID) == bundleID {
            self.pending = nil
        }
    }
}

enum SigningSetup: Equatable {
    case needsPairing, needsAccount, ready

    init(hasPairing: Bool, signedIn: Bool) {
        self = !hasPairing ? .needsPairing : (signedIn ? .ready : .needsAccount)
    }

    var canLink: Bool { self != .needsPairing }
    var canSign: Bool { self == .ready }

    var nextStep: String? {
        switch self {
        case .needsPairing: return "Pairing required"
        case .needsAccount: return "Sign-in required"
        case .ready: return nil
        }
    }

    var guidance: String {
        switch self {
        case .needsPairing:
            return "Import this iPhone’s Remote Pairing file to link or install apps. If you need a new file, connect by USB and use Manage Pairing File → Export in iLoader."
        case .needsAccount:
            return "Sign in with the Apple Account used in iLoader to sign or refresh. You can already link installed apps."
        case .ready:
            return "Keep LocalDevVPN connected and the iPhone unlocked while linking or refreshing."
        }
    }
}

struct ProfileReview: Identifiable {
    let id: UUID
    let bundleID: String
    let expiration: Date
    let removable: Bool

    // Never infer absence from a failed lookup or from the refresh plan alone.
    static func eligible(_ identity: AppIdentity, signer: AppIdentity, inventory: [String: Bool]?,
                         protected: Set<String>, known: Set<String>, lookupAbsent: Bool) -> Bool {
        guard lookupAbsent, let inventory, inventory[signer.bundleID] != nil,
              identity.teamID == signer.teamID,
              identity.applicationID == signer.teamID + "." + identity.bundleID,
              ImportedApp.supportsBundleID(identity.bundleID),
              known.contains(identity.bundleID) else { return false }
        let target = identity.bundleID.lowercased()
        let excluded = protected.union(inventory.keys).union([signer.bundleID, "dev.kellen.personalsigner.proof"])
        return !excluded.contains { value in
            let other = value.lowercased()
            return target == other || target.hasPrefix(other + ".") || other.hasPrefix(target + ".")
        }
    }
}

enum InstallFeedback {
    static func isLimit(_ reason: String) -> Bool {
        let lower = reason.lowercased()
        guard !lower.contains("maximum app id"), !lower.contains("maximum number of app ids") else { return false }
        return lower.contains("maximum number of installed apps") || lower.contains("maximum number of apps")
            || lower.contains("maximum number of free") || lower.contains("freeapplimit")
    }

    // Extract only app identifiers. The proxy can include paths and device info in the same error.
    static func listedIDs(_ reason: String) -> [String] {
        guard isLimit(reason) else { return [] }
        let text = String(reason.prefix(16384))
        let pattern = #"(?<![A-Za-z0-9_.@/-])[A-Z0-9]{10}\.[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+(?![A-Za-z0-9_.@/-])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ids = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match -> String? in
            guard let r = Range(match.range, in: text) else { return nil }
            let value = String(text[r])
            return ImportedApp.supportsBundleID(String(value.dropFirst(11))) ? value : nil
        }
        return Array(Set(ids).sorted().prefix(20))
    }


    static func detail(_ reason: String) -> String {
        let lower = reason.lowercased()
        if isLimit(reason) {
            let extra = listedIDs(reason).isEmpty ? " No team-prefixed app IDs were returned." : ""
            return "iOS reported its free app limit." + extra + " Review the device report below."
        }
        if lower.contains("0xe8008029") || lower.contains("signature version") {
            return "iOS rejected the code signature version (0xE8008029). Rebuild the IPA with a current toolchain."
        }
        if lower.contains("application-identifier") || lower.contains("application identifier") || lower.contains("upgrade's") {
            return "iOS rejected the update’s application identifier. Check the original account and bundle ID. Keep the installed app."
        }
        if lower.contains("0xe8008016") || lower.contains("invalid entitlements") {
            return "The app’s entitlements don’t match its profile. Check the app’s signing capabilities."
        }
        if lower.contains("0xe8008015") || lower.contains("valid provisioning profile") {
            return "iOS found no matching provisioning profile. Sign in again with the original Apple Account and retry."
        }
        if lower.contains("no space left") || lower.contains("insufficient storage") {
            return "iOS ran out of space during installation."
        }
        // Display the installation proxy's bounded reason only. Never pass Apple account errors here.
        let plain = String(reason.prefix(1400))
            .replacingOccurrences(of: #"(?i)(?:file:)?/[^\s()]+|[a-f0-9]{24,}|[\w.+-]+@[\w.-]+"#, with: "…", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return "Installer reported “" + String(plain.prefix(550)) + "”. Check Installed Apps before retrying."
    }

    static func canRenew(installed: String?, requested: AppBuildNumber, oldKeys: Set<String>, newKeys: Set<String>) -> Bool {
        guard let installed, installed == requested.value, !oldKeys.isEmpty else { return false }
        return oldKeys.isSubset(of: newKeys)
    }
}

struct ProofFiles {
    static let profileName = "embedded.mobileprovision"
    static let stampName = "PersonalSignerInstallStamp.txt"

    let root: URL
    #if SIGNER_TEST
    init(testRoot: URL) { self.root = testRoot }
    #endif

    init() throws {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        )
        var root = base.appendingPathComponent("PersonalSigner", isDirectory: true)
        try Self.makeDirectory(root)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        self.root = root
    }

    var stateURL: URL { root.appendingPathComponent("state.json") }
    var pairingURL: URL { root.appendingPathComponent("pairing.plist") }
    private var importsDirectory: URL { root.appendingPathComponent("Imports", isDirectory: true) }

    func ipaURL(for bundleID: String) -> URL {
        importsDirectory.appendingPathComponent(bundleID + ".ipa")
    }

    func importedApps() throws -> [ImportedApp] {
        try Self.makeDirectory(importsDirectory)
        let legacy = root.appendingPathComponent("StorageProbe.ipa")
        let probe = ipaURL(for: ImportedApp.probeBundleID)
        let fm = FileManager.default
        if fm.fileExists(atPath: legacy.path), !fm.fileExists(atPath: probe.path) {
            try fm.moveItem(at: legacy, to: probe)
        }
        return try fm.contentsOfDirectory(at: importsDirectory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "ipa" }
            .compactMap { try? inspectIPA(at: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func readState() throws -> ProofState {
        guard FileManager.default.fileExists(atPath: stateURL.path) else {
            return ProofState()
        }
        return try JSONDecoder().decode(ProofState.self, from: Data(contentsOf: stateURL))
    }

    func save(_ state: ProofState) throws {
        try Self.write(JSONEncoder().encode(state), to: stateURL)
    }

    func newStagingDirectory() throws -> URL {
        let location = root.appendingPathComponent("Staging", isDirectory: true)
        try Self.makeDirectory(location)
        let job = location.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try Self.makeDirectory(job)
        return job
    }

    func cleanStagingOnLaunch() throws {
        let location = root.appendingPathComponent("Staging", isDirectory: true)
        if FileManager.default.fileExists(atPath: location.path) {
            try FileManager.default.removeItem(at: location)
        }
    }

    static func makeDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete, .posixPermissions: 0o700]
        )
    }

    static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    static func readImport(_ url: URL, maxBytes: Int) throws -> Data {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize,
              size > 0, size <= maxBytes else {
            throw ProofIssue.message("Choose a regular file within the proof build's size limit.")
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let bytes = try file.read(upToCount: maxBytes + 1) ?? Data()
        guard !bytes.isEmpty, bytes.count <= maxBytes else {
            throw ProofIssue.message("The selected file is empty or too large.")
        }
        return bytes
    }

    func importIPA(from url: URL, signerBundleID: String) throws -> ImportedApp {
        guard url.pathExtension.lowercased() == "ipa" else {
            throw ProofIssue.message("Choose an .ipa file from Files.")
        }
        let stage = try newStagingDirectory()
        defer { try? FileManager.default.removeItem(at: stage) }
        let candidate = stage.appendingPathComponent("import.ipa")
        try copyIPA(from: url, to: candidate)
        let app = try inspectIPA(at: candidate)
        guard app.bundleID.caseInsensitiveCompare(signerBundleID) != .orderedSame,
              app.bundleID.caseInsensitiveCompare("dev.kellen.personalsigner.proof") != .orderedSame else {
            throw ProofIssue.message("Tap Refresh Signer to renew Personal Signer directly.")
        }
        try Self.makeDirectory(importsDirectory)
        let fm = FileManager.default
        let destination = ipaURL(for: app.bundleID)
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: candidate)
        } else {
            try fm.moveItem(at: candidate, to: destination)
        }
        return app
    }

    private func copyIPA(from source: URL, to destination: URL) throws {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        let values = try source.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0 else {
            throw ProofIssue.message("Download the IPA in Files first and choose a nonempty local file.")
        }
        try requireSpace(UInt64(size))
        try Self.write(Data(), to: destination)
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        var total = 0
        while let block = try input.read(upToCount: 1024 * 1024), !block.isEmpty {
            total += block.count
            guard total <= size else { throw ProofIssue.message("The IPA changed during import. Retry.") }
            try output.write(contentsOf: block)
        }
        guard total == size else { throw ProofIssue.message("The IPA changed while being copied. Import it again.") }
        try output.synchronize()
    }

    // Budget for the working copy and AFC staging on this same iPhone.
    // iOS can still need additional space for installing the replacement.
    private func requireSpace(_ bytes: UInt64, copies: UInt64 = 1) throws {
        let remaining = try root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        let reserve: UInt64 = 128 * 1024 * 1024
        guard let remaining, remaining > 0 else {
            throw ProofIssue.message("Couldn't check iPhone storage. Unlock the device and retry.")
        }
        let available = UInt64(remaining)
        guard available > reserve, bytes <= (available - reserve) / copies else {
            let formatted = ByteCountFormatter.string(fromByteCount: remaining, countStyle: .file)
            throw ProofIssue.message("Only \(formatted) available. Free space for the IPA, unpacked app and installation copy, then retry.")
        }
    }

    private static func stream(_ entry: ZIPFoundation.Entry, in archive: ZIPFoundation.Archive,
                               consume: (Data) throws -> Void) throws {
        var remaining = entry.uncompressedSize
        let crc = try archive.extract(entry, bufferSize: 256 * 1024) { block in
            guard UInt64(block.count) <= remaining else {
                throw ProofIssue.message("An IPA file expanded beyond its declared size.")
            }
            remaining -= UInt64(block.count)
            try consume(block)
        }
        guard remaining == 0, crc == entry.checksum else {
            throw ProofIssue.message("An IPA file failed its size or checksum check. Download the original again.")
        }
    }

    func inspectIPA(at ipa: URL, extractTo destination: URL? = nil) throws -> ImportedApp {
        let reader = try ZIPFoundation.Archive(url: ipa, accessMode: .read)
        var appRoot: String?
        var names = Set<String>()
        var total: UInt64 = 0
        var info: ZIPFoundation.Entry?
        var pathBytes = 0
        let archiveSize = UInt64(try ipa.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        for entry in reader {
            let name = try Self.safeName(entry)
            pathBytes += name.utf8.count
            guard names.count < 200_000, pathBytes <= 32 * 1024 * 1024,
                  entry.compressedSize <= archiveSize, entry.uncompressedSize <= Int64.max else {
                throw ProofIssue.message("The IPA has invalid sizes or too many file paths.")
            }
            guard names.insert(name.lowercased()).inserted else {
                throw ProofIssue.message("The IPA contains duplicate paths.")
            }
            let parts = name.split(separator: "/")
            if let root = parts.first, ["SwiftSupport", "Symbols", "iTunesMetadata.plist", "iTunesArtwork", "iTunesArtwork@2x"].contains(root) {
                continue
            }
            guard parts.first == "Payload" else {
                throw ProofIssue.message("Use an IPA with a single app under Payload.")
            }
            if parts.count == 1 && entry.type == .directory { continue }
            guard parts.count >= 2, parts[1].hasSuffix(".app"),
                  !parts.dropFirst(2).contains(where: {
                      $0.lowercased().hasSuffix(".appex") || $0.lowercased().hasSuffix(".app")
                  }) else {
                throw ProofIssue.message("Export each app as a separate IPA without extensions or nested apps. You can manage two separate IPAs.")
            }
            let root = parts.prefix(2).joined(separator: "/")
            guard appRoot == nil || appRoot == root else {
                throw ProofIssue.message("Export each app as a separate IPA, then import both.")
            }
            appRoot = root
            guard entry.uncompressedSize <= UInt64(Int64.max) - total else {
                throw ProofIssue.message("The unpacked size is invalid.")
            }
            total += entry.uncompressedSize
            if name == root + "/Info.plist" { info = entry }
        }
        guard let appRoot, let info, info.type == .file, info.uncompressedSize <= 4 * 1024 * 1024 else {
            throw ProofIssue.message("The IPA is missing a valid app Info.plist.")
        }
        var plist = Data()
        try Self.stream(info, in: reader) { plist.append($0) }
        let metadata = try Self.readAppInfo(plist)
        guard let destination else { return metadata }
        try requireSpace(total, copies: 2)
        for entry in reader {
            let name = try Self.safeName(entry)
            guard name == appRoot || name.hasPrefix(appRoot + "/") else { continue }
            let target = destination.appendingPathComponent(name, isDirectory: entry.type == .directory)
            if entry.type == .directory {
                try Self.makeDirectory(target)
                continue
            }
            try Self.makeDirectory(target.deletingLastPathComponent())
            try Data().write(to: target, options: [.withoutOverwriting, .completeFileProtection])
            let handle = try FileHandle(forWritingTo: target)
            defer { try? handle.close() }
            try Self.stream(entry, in: reader) { try handle.write(contentsOf: $0) }
            let permissions = (entry.fileAttributes[.posixPermissions] as? NSNumber)?.intValue ?? 0o644
            try FileManager.default.setAttributes(
                [.posixPermissions: (permissions & 0o755) | 0o600], ofItemAtPath: target.path
            )
        }
        return metadata
    }

    // The installed bundle can carry read-only modes. Only mutate the private staged copy.
    func stageSigner(from bundle: URL, at app: URL) throws {
        let fm = FileManager.default
        try fm.copyItem(at: bundle, to: app)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: app.path)
        guard let items = fm.enumerator(at: app, includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey]) else {
            throw ProofIssue.message("Couldn't prepare the installed signer. Retry after checking storage.")
        }
        for case let url as URL in items {
            let flags = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            guard flags.isSymbolicLink != true else { throw ProofIssue.message("Unexpected link in the signer bundle.") }
            let permissions = (try fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0
            let mode = flags.isDirectory == true ? 0o700 : (permissions & 0o755) | 0o600
            try fm.setAttributes([.posixPermissions: mode, .protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        }
    }

    func setBundleID(_ bundleID: String, for app: URL) throws {
        let url = app.appendingPathComponent("Info.plist")
        let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), options: [], format: nil)
        guard var dictionary = info as? [String: Any] else {
            throw ProofIssue.message("The app’s Info.plist is invalid.")
        }
        dictionary["CFBundleIdentifier"] = bundleID
        let data = try PropertyListSerialization.data(fromPropertyList: dictionary, format: .binary, options: 0)
        try Self.write(data, to: url)
    }

    private static func safeName(_ entry: ZIPFoundation.Entry) throws -> String {
        let raw = entry.path
        let name = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        let components = name.split(separator: "/", omittingEmptySubsequences: false)
        guard !name.isEmpty, !name.contains("\\"), !name.contains("\0"),
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
              entry.type != .symlink, name.utf8.count <= 1024 else {
            throw ProofIssue.message("The archive contains an unsafe path or file type.")
        }
        return name
    }

    private static func readAppInfo(_ data: Data) throws -> ImportedApp {
        guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let bundleID = info["CFBundleIdentifier"] as? String,
              ImportedApp.supportsBundleID(bundleID),
              let rawBuild = info["CFBundleVersion"] as? String,
              let build = AppBuildNumber(rawBuild),
              let executable = info["CFBundleExecutable"] as? String, !executable.isEmpty,
              !executable.contains("/"), !executable.contains("\\"),
              executable != ".", executable != ".." else {
            throw ProofIssue.message("The IPA must have a valid iOS bundle identifier, executable and numeric build version.")
        }
        if let platforms = info["CFBundleSupportedPlatforms"] as? [String], !platforms.contains("iPhoneOS") {
            throw ProofIssue.message("Export a device IPA built for iPhoneOS.")
        }
        let label = info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String ?? bundleID
        let name = String(label.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(80))
        return ImportedApp(name: name.isEmpty ? bundleID : name, bundleID: bundleID, build: build)
    }
}

enum SignerKeychain {
    private static let service = "dev.kellen.personalsigner.secrets"

    static func read(_ account: String) throws -> Data? {
        var query = identity(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else {
            throw ProofIssue.message("Unlock this iPhone and try again. The signing Keychain could not be read.")
        }
        return data
    }

    static func write(_ value: Data, account: String) throws {
        let query = identity(account)
        let changes = [kSecValueData as String: value]
        var status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = value
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw ProofIssue.message("The signing Keychain could not securely save the new state.")
        }
    }

    private static func identity(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false
        ]
    }
}
