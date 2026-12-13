import Foundation

@main
enum SignerTests {
    static func main() throws {
        for paired in [false, true] {
            for signed in [false, true] {
                let setup = SigningSetup(hasPairing: paired, signedIn: signed)
                precondition(setup.canLink == paired)
                precondition(setup.canSign == (paired && signed))
                precondition((setup.nextStep == nil) == setup.canSign)
                precondition(setup == (!paired ? .needsPairing : (signed ? .ready : .needsAccount)))
            }
        }
        print("PASS: missing pairing, signed-in only, linking without sign-in and fully ready states")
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

        let signer = AppIdentity(bundleID: "test.signer.TEST", teamID: "TEST", applicationID: "TEST.test.signer.TEST")
        let original = AppIdentity(bundleID: app.id, teamID: "TEST", applicationID: "TEST." + app.id)
        let suffixed = AppIdentity(bundleID: second.id + ".TEST", teamID: "TEST", applicationID: "TEST." + second.id + ".TEST")
        var recovered = ProofState()
        try recovered.link(app.id, identity: original, signer: signer)
        let retry = PendingInstall(stamp: stamp, isSigner: false, identity: AppIdentity(
            bundleID: second.id, teamID: "TEST", applicationID: "TEST." + second.id),
            build: second.build, profileID: UUID(), expiresAt: Date(), previousExpiration: nil, sourceBundleID: second.id)
        recovered.setPending(retry, for: second.id)
        try recovered.link(second.id, identity: suffixed, signer: signer)
        try recovered.link(second.id, identity: suffixed, signer: signer)
        try files.save(recovered)
        let paired = try files.readState()
        precondition(paired.selected(from: saved) == [app.id, second.id])
        precondition(paired.receipt(for: second.id) == nil && paired.pendingInstall(for: second.id) == retry)
        precondition(paired.target(for: second.id) == suffixed && paired.target(for: app.id) == original)
        do { try recovered.link(suffixed.bundleID, identity: suffixed, signer: signer); fatalError("Aliased target") } catch is ProofIssue {}
        var empty = ProofState()
        do { try empty.link(signer.bundleID, identity: signer, signer: signer); fatalError("Self") } catch is ProofIssue {}
        let foreign = AppIdentity(bundleID: app.id, teamID: "OTHER", applicationID: "OTHER." + app.id)
        do { try empty.link(app.id, identity: foreign, signer: signer); fatalError("Foreign identity") } catch is ProofIssue {}
        precondition(empty.managedIDs == nil)
        precondition(InstallFeedback.canRenew(installed: "1.2", requested: app.build, oldKeys: ["A"], newKeys: ["A","B"]))
        precondition(!InstallFeedback.canRenew(installed: "1.1", requested: app.build, oldKeys: ["A"], newKeys: ["A"]))
        precondition(!InstallFeedback.canRenew(installed: "1.2", requested: app.build, oldKeys: ["A"], newKeys: ["B"]))
        precondition(!InstallFeedback.canRenew(installed: "1.2", requested: app.build, oldKeys: [], newKeys: ["A"]))
        precondition(InstallFeedback.detail("maximum number of installed apps using a free developer profile").contains("app limit"))
        precondition(InstallFeedback.detail("0xE8008029").contains("signature version"))
        precondition(!InstallFeedback.detail("unexpected /private/tmp/app someone@example.com").contains("example.com"))
        print("PASS: recovered second link, pending target, persistence, identity guards, renewal eligibility and installer errors")
    }
}
