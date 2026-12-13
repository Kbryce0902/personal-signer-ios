import Foundation

@main
enum SignerTests {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let files = ProofFiles(testRoot: root)
        let app = try files.importIPA(from: root.appendingPathComponent("large.ipa"), signerBundleID: "test.signer")
        let second = try files.importIPA(from: root.appendingPathComponent("other.ipa"), signerBundleID: "test.signer")
        let saved = try files.importedApps()
        precondition(saved.count == 2 && saved.contains(app) && saved.contains(second))
        let stage = try files.newStagingDirectory()
        let result = try files.inspectIPA(at: files.ipaURL(for: app.id), extractTo: stage)
        precondition(app == result)
        for (file, count) in [("stored", 257), ("deflated", 520)] {
            let size = try stage.appendingPathComponent("Payload/Sample.app/" + file)
                .resourceValues(forKeys: [.fileSizeKey]).fileSize
            precondition(size == count * 1024 * 1024)
        }
        print("PASS: 257 MiB stored and 520 MiB deflated resources, ZIP64 local headers, two distinct IPA imports")
        for invalid in ["unsafe", "nested", "crc"] {
            let temp = try files.newStagingDirectory()
            do {
                _ = try files.inspectIPA(at: root.appendingPathComponent(invalid + ".ipa"), extractTo: temp)
                fatalError("Accepted invalid fixture")
            } catch is ProofIssue {}
        }
        print("PASS: unsafe path, extension and corrupt CRC rejected")
        var old = ProofState()
        let stamp = UUID()
        for item in saved {
            let id = AppIdentity(bundleID: item.id, teamID: "TEST", applicationID: "TEST." + item.id)
            let pending = PendingInstall(stamp: stamp, isSigner: false, identity: id, build: item.build,
                                         profileID: UUID(), expiresAt: Date(), previousExpiration: nil, sourceBundleID: item.id)
            old.record(pending.receipt(), for: item.id)
            old.setPending(pending, for: item.id)
        }
        try files.save(old)
        var state = try files.readState()
        state.managedIDs = state.selected(from: saved)
        precondition(Set(state.managedIDs ?? []) == Set(saved.map(\.id)))
        try state.enroll(app.id)
        do { try state.enroll("test.third"); fatalError("Overbooked") } catch is ProofIssue {}
        state.managedIDs?.removeAll { $0 == app.id }
        try files.save(state)
        let reloaded = try files.readState()
        precondition(reloaded.selected(from: saved) == [second.id])
        precondition(reloaded.receipt(for: app.id) != nil && reloaded.pendingInstall(for: second.id)?.stamp == stamp)
        print("PASS: legacy receipts, two slots, duplicate, overflow, pause, retry state and persistence")
    }
}
