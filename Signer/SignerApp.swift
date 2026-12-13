import Foundation
import SideSign
import SwiftUI
import UniformTypeIdentifiers

@main
struct SignerApp: App {
    var body: some Scene {
        WindowGroup { SignerView() }
    }
}

@MainActor
private struct SignerView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var proof = ProofController()
    @StateObject private var discovery = PairingDiscovery()
    @AppStorage("tunnel-peer") private var peer = "10.7.0.1"
    @AppStorage("pairing-port") private var port = "49152"
    @State private var appleID = ""
    @State private var password = ""
    @State private var code = ""
    @State private var certificatePassword = ""
    @State private var fileKind: SetupFile?
    @State private var showImporter = false
    @State private var showDiscovery = false
    @State private var showAccount = false
    @State private var removing: ImportedApp?
    @State private var selectedProfile: ProfileReview?

    var body: some View {
        NavigationStack {
            Form {
                if proof.ready && !proof.waitingForRelaunch && !canInstall {
                    Section("Finish setup") {
                        Label(proof.pairingImported ? "Pairing record saved" : "Pairing record missing",
                              systemImage: proof.pairingImported ? "checkmark.circle.fill" : "exclamationmark.circle")
                        Label(proof.signedIn ? "Signed in" : "Apple sign-in required",
                              systemImage: proof.signedIn ? "checkmark.circle.fill" : "exclamationmark.circle")
                        Text(proof.setup.guidance).font(.footnote)
                        setupAction
                    }
                    .disabled(disabled)
                }
                Section {
                    HStack {
                        Label("Refresh plan", systemImage: "square.stack.3d.up.fill")
                            .font(.headline)
                        Spacer()
                        Text("\(proof.installedApps.count) of 2 apps").monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    ForEach(0..<ProofState.capacity, id: \.self) { index in
                        if index < proof.installedApps.count {
                            Label(proof.installedApps[index].name, systemImage: "\(index + 1).circle.fill")
                        } else {
                            Button { importFile(.ipa) } label: {
                                Label("Import IPA for app \(index + 1)", systemImage: "plus.circle")
                            }
                        }
                    }
                    Label("Personal Signer · last", systemImage: "checkmark.seal.fill")
                    Button {
                        Task { await proof.refresh(peer: peer, port: port, signerOnly: false) }
                    } label: {
                        Label("Refresh All", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canInstall)
                } footer: {
                    Text("This plan counts linked apps. To add an app already on your phone, use Link Installed App under its saved IPA. Keep LocalDevVPN connected and reopen the signer after it updates.")
                }
                .disabled(disabled)

                Section("Status") {
                    if proof.busy { ProgressView() }
                    Text(proof.status)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("proof-status")
                    Button("Check Installed Apps") {
                        Task { await proof.checkInstalled(peer: peer, port: port) }
                    }
                    .disabled(disabled || !proof.pairingImported)
                    if proof.checked {
                        Text("Installed app matches").font(.headline)
                        ForEach(proof.found.keys.sorted(), id: \.self) { id in
                            VStack(alignment: .leading) {
                                Text(proof.installedName(id))
                                Text(id).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Text(proof.checkIncomplete
                             ? "Partial results. Some profiles or apps couldn’t be checked."
                             : "Matches include saved IPAs and developer apps. This list alone cannot confirm free slots.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }

                deviceReport

                Section("Personal Signer") {
                    if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
                        LabeledContent("Signer build", value: build)
                    }
                    if let expiration = proof.ownExpiration {
                        LabeledContent("Signer expires") { Text(expiration, format: .dateTime) }
                    }
                    if let bundleID = Bundle.main.bundleIdentifier {
                        Text(bundleID).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let verified = proof.state.signer {
                        LabeledContent("Signer confirmed") { Text(verified.confirmedAt, format: .dateTime) }
                    }
                    Button {
                        Task { await proof.refresh(peer: peer, port: port, signerOnly: true) }
                    } label: {
                        Label("Refresh Signer", systemImage: "arrow.clockwise.circle")
                    }
                    .disabled(disabled || !canInstall)
                }

                if let request = proof.verification {
                    verificationSection(request)
                }

                ForEach(proof.installedApps) { app in
                    appSection(app)
                }
                Section("Saved IPAs") {
                    Button("Import IPA") { importFile(.ipa) }
                    Button("Enable Expiration Reminders") {
                        Task { await proof.enableReminders() }
                    }
                }
                .disabled(disabled)
                ForEach(proof.apps.filter { !proof.isManaged($0) }) { app in
                    appSection(app)
                }

                Section("Device connection") {
                    Button(proof.pairingImported ? "Replace Pairing Record" : "Import Pairing Record") {
                        importFile(.pairing)
                    }
                    TextField("LocalDevVPN peer", text: $peer)
                        .keyboardType(.decimalPad)
                        .autocorrectionDisabled()
                    TextField("Remote Pairing port", text: $port)
                        .keyboardType(.numberPad)
                    Button("Find Remote Pairing Ports") { showDiscovery = true }
                    Button("Check Connection") {
                        Task { await proof.verifyConnection(peer: peer, port: port) }
                    }
                    .disabled(!proof.pairingImported)
                }
                .disabled(disabled)

                Section("Apple Account") {
                    Button("Check Apple Setup") {
                        Task { await proof.checkAppleSetup() }
                    }
                    Button(proof.signedIn ? "Sign In Again" : "Sign In") { showAccount = true }
                    if proof.signedIn {
                        SecureField("Certificate password, if needed", text: $certificatePassword)
                        Button("Import My Development Certificate") { importFile(.certificate) }
                    }
                }
                .disabled(disabled)

            }
            .navigationTitle("Personal Signer")
            .task {
                await proof.start()
                await proof.updateReminders()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { proof.recheckSetup() }
            }
            .alert(item: $removing) { app in
                Alert(title: Text("Remove saved IPA for \(app.name)?"),
                      message: Text("This removes the local archive only. Import it again to resume refreshes. Your installed app and its data stay on the phone."),
                      primaryButton: .destructive(Text("Remove IPA")) { proof.removeArchive(app) },
                      secondaryButton: .cancel())
            }
            .sheet(isPresented: $showDiscovery) { discoverySheet }
            .sheet(isPresented: $showAccount, onDismiss: { password = "" }) { accountSheet }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item]) { result in
                guard let kind = fileKind else { return }
                fileKind = nil
                if case .success(let url) = result {
                    let secret = kind == .certificate ? certificatePassword : ""
                    if kind == .certificate { certificatePassword = "" }
                    Task { await proof.importFile(kind, url: url, certificatePassword: secret) }
                }
            }
        }
    }

    @ViewBuilder
    private var deviceReport: some View {
        if let target = proof.lastLimitTarget {
            Section("Last iOS limit response") {
                Text("While installing " + target).font(.subheadline)
                if proof.lastLimitIDs.isEmpty {
                    Text("No app IDs could be read from the installer response.")
                } else {
                    ForEach(proof.lastLimitIDs, id: \.self) { id in
                        let bundle = String(id.dropFirst(11))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(proof.installedName(bundle))
                            Text(id).font(.caption).textSelection(.enabled).foregroundStyle(.secondary)
                            if proof.checked && proof.found[bundle] == nil {
                                Label("No installed match", systemImage: "questionmark.circle")
                                    .font(.footnote).foregroundStyle(.orange)
                            }
                        }
                    }
                }
                Text("These entries came from the last rejection. Retry after a change to get a new response.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        if proof.checked && !proof.profileReviews.isEmpty {
            Section("Unmatched profiles") {
                Text("These free profiles have no matching app in the scan. Extensions can also appear here. Only remove a profile for an app you know you deleted.")
                    .font(.footnote)
                ForEach(proof.profileReviews) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(proof.installedName(item.bundleID))
                        Text(item.bundleID).font(.caption).textSelection(.enabled)
                        Text("Profile expiry \(item.expiration.formatted())")
                            .font(.caption).foregroundStyle(.secondary)
                        if item.removable {
                            Button("Review Profile") { selectedProfile = item }
                                .buttonStyle(.borderless)
                        } else {
                            Label("Read only", systemImage: "lock").font(.caption)
                        }
                    }
                }
            }
            .disabled(disabled || !proof.pairingImported)
            .alert(item: $selectedProfile) { item in
                Alert(title: Text("Remove this profile?"),
                      message: Text("\(item.bundleID)\n\nConfirm only if you deleted this app. A missed app or extension could stop launching. A local backup will be saved first. Expired profiles cannot be restored."),
                      primaryButton: .destructive(Text("Back Up and Remove Profile")) {
                          Task { await proof.removeUnmatched(item, peer: peer, port: port) }
                      }, secondaryButton: .cancel())
            }
        }
        if !proof.restoreIDs.isEmpty {
            Section("Profile backups") {
                ForEach(proof.restoreIDs, id: \.self) { id in
                    Button("Restore " + proof.backupName(id)) {
                        Task { await proof.restoreProfile(id, peer: peer, port: port) }
                    }
                }
                Text("Restore only if needed. iOS can reject expired or incompatible profiles.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .disabled(disabled || !proof.pairingImported)
        }
    }

    private var disabled: Bool {
        !proof.ready || proof.busy || proof.waitingForRelaunch
    }

    private var canInstall: Bool {
        proof.setup.canSign
    }

    @ViewBuilder
    private var setupAction: some View {
        switch proof.setup {
        case .needsPairing:
            Button { importFile(.pairing) } label: {
                Label("Import Pairing Record", systemImage: "doc.badge.plus")
            }
        case .needsAccount:
            Button { showAccount = true } label: {
                Label("Sign In", systemImage: "person.crop.circle")
            }
        case .ready:
            EmptyView()
        }
    }

    private func appSection(_ app: ImportedApp) -> some View {
        let receipt = proof.state.receipt(for: app.bundleID)
        let pending = proof.state.pendingInstall(for: app.bundleID)
        let managed = proof.isManaged(app)
        return Section(app.name) {
            Text(app.bundleID).font(.footnote).foregroundStyle(.secondary)
            if let target = proof.state.target(for: app.id), target.bundleID != app.id {
                LabeledContent("Signed bundle ID", value: target.bundleID)
            }
            LabeledContent("Imported build", value: app.build.description)
            if let receipt {
                LabeledContent("Last confirmed build", value: receipt.build.description)
                LabeledContent("Expires") { Text(receipt.expiresAt, format: .dateTime) }
                LabeledContent("Last confirmed") { Text(receipt.confirmedAt, format: .dateTime) }
                LabeledContent("Status", value: pending != nil ? "Retry needed" : (!managed ? "Paused" : (receipt.expiresAt > Date() ? "Managed" : "Expired")))
            } else {
                let savedStatus = managed ? "Linked · refresh to verify" : (pending == nil ? "Imported" : "Retry needed")
                LabeledContent("Status", value: proof.setup.nextStep ?? savedStatus)
            }
            if managed || proof.installedApps.count < ProofState.capacity {
                if !managed && proof.setup.canLink {
                    Button("Link Installed App") {
                        Task { await proof.link(app, peer: peer, port: port) }
                    }
                }
                if canInstall {
                    Button(managed ? "Refresh" : (receipt == nil ? "Sign and Install" : "Install and Resume")) {
                        Task { await proof.install(app, peer: peer, port: port) }
                    }
                } else {
                    Text(proof.setup.guidance).font(.footnote).foregroundStyle(.secondary)
                    setupAction
                }
            } else {
                Text("Both app slots are assigned. Stop managing one to switch apps.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if managed {
                if canInstall {
                    Button("Install Saved Build") {
                        Task { await proof.install(app, peer: peer, port: port, reinstall: true) }
                    }
                    Text("Refresh can renew the profile alone. To replace the app with a different IPA of the same build number, use Install Saved Build.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("Stop Managing") { proof.stopManaging(app) }
                Text("Keeps the app and its data. This only removes it from Refresh All and reminders.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Button("Remove Saved IPA", role: .destructive) { removing = app }
            }
        }
        .disabled(disabled)
    }

    private func importFile(_ kind: SetupFile) {
        fileKind = kind
        showImporter = true
    }

    private var discoverySheet: some View {
        NavigationStack {
            List {
                if discovery.ports.isEmpty {
                    Text("No Remote Pairing ports found yet. Keep Wi-Fi and LocalDevVPN connected and allow Local Network access.")
                }
                ForEach(discovery.ports, id: \.self) { candidate in
                    Button(String(candidate)) {
                        port = String(candidate)
                        showDiscovery = false
                    }
                }
            }
            .navigationTitle("Remote Pairing")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { showDiscovery = false }
                }
            }
        }
        .onAppear { discovery.start() }
        .onDisappear { discovery.stop() }
    }

    private var accountSheet: some View {
        NavigationStack {
            Form {
                TextField("Apple Account", text: $appleID)
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password", text: $password).textContentType(.password)
                Text("This build requires the account that installed the signer over USB.")
                    .font(.footnote)
            }
            .navigationTitle("Apple Sign-In")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showAccount = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Continue") {
                        let account = appleID.trimmingCharacters(in: .whitespacesAndNewlines)
                        let secret = password
                        appleID = ""
                        password = ""
                        showAccount = false
                        Task { await proof.signIn(appleID: account, password: secret) }
                    }
                    .disabled(appleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                }
            }
        }
    }

    private func verificationSection(_ request: TwoFactorRequest) -> some View {
        Section("Apple verification") {
            if case .selectDeliveryMethod(_, let phones) = request {
                Button("Send to Trusted Device") { proof.answerVerification(.requestTrustedDevice) }
                ForEach(phones) { phone in
                    Button("Text \(phone.number)") { proof.answerVerification(.requestSMS(phoneID: phone.id)) }
                }
            } else {
                if request.error != nil { Text("Apple rejected that verification code.") }
                TextField("Verification code", text: $code)
                    .textContentType(.oneTimeCode)
                    .keyboardType(.numberPad)
                Button("Verify") {
                    let value = code
                    code = ""
                    proof.answerVerification(.verificationCode(value))
                }
                .disabled(code.count != 6 || !code.allSatisfy { "0123456789".contains($0) })
            }
            Button("Cancel Sign-In", role: .cancel) {
                code = ""
                proof.answerVerification(.cancel)
            }
        }
    }
}

@MainActor
private final class PairingDiscovery: NSObject, ObservableObject, NetServiceBrowserDelegate, NetServiceDelegate {
    @Published private(set) var ports: [Int] = []
    private var browser: NetServiceBrowser?
    private var resolving: [NetService] = []

    func start() {
        stop()
        ports = []
        let finder = NetServiceBrowser()
        finder.delegate = self
        browser = finder
        finder.searchForServices(ofType: "_remotepairing._tcp.", inDomain: "local.")
    }

    func stop() {
        browser?.stop()
        browser?.delegate = nil
        browser = nil
        for service in resolving {
            service.delegate = nil
            service.stop()
        }
        resolving.removeAll()
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        guard self.browser === browser else { return }
        resolving.append(service)
        service.delegate = self
        service.resolve(withTimeout: 4)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard browser != nil, (1...65_535).contains(sender.port), !ports.contains(sender.port) else { return }
        ports = (ports + [sender.port]).sorted()
    }
}
