import SwiftUI
import PhotosUI
import AVFoundation

struct ImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var picker: PhotosPickerItem?
    @State private var camera = false
    @State private var result: ScanResult?
    @State private var data: Data?
    @State private var busy = false
    @State private var failure: String?
    @State private var job: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            if busy {
                VStack(spacing: 24) {
                    ProgressView().controlSize(.large)
                    Text("Studying the fabric…").font(.headline)
                    Button("Cancel") { job?.cancel(); busy = false }
                }
            } else if let result {
                PieceEditor(original: result.garment, scan: result) { cutout in
                    if let data { analyze(data, cutout: cutout) }
                } retake: {
                    self.result = nil
                    data = nil
                }.id(result.garment.id)
            } else {
                VStack(spacing: 20) {
                    Image(systemName: "viewfinder").font(.system(size: 94, weight: .thin))
                        .foregroundStyle(Color.plum)
                        .overlay { Image(systemName: "tshirt").font(.largeTitle) }
                    Text("One piece at a time").font(.system(.title2, design: .serif, weight: .medium))
                    Text("Lay it flat on a contrasting surface. Keep hands and hangers out of frame and use soft daylight.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    VStack(spacing: 12) {
                        Button { openCamera() } label: {
                            Label("Take photo", systemImage: "camera").frame(maxWidth: .infinity)
                        }.buttonStyle(.glassProminent)
                        PhotosPicker(selection: $picker, matching: .images) {
                            Label("Choose from Photos", systemImage: "photo").frame(maxWidth: .infinity)
                        }.buttonStyle(.glass)
                    }.controlSize(.large).padding(.top)
                    Text("Analyzed on this iPhone").font(.caption).foregroundStyle(.secondary)
                }.padding(32)
                .navigationTitle("Add clothing").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            }
        }
        .fullScreenCover(isPresented: $camera) {
            Camera { data in
                camera = false
                if let data { analyze(data) }
            }.ignoresSafeArea()
        }
        .onChange(of: picker) { _, choice in
            guard let choice else { return }
            picker = nil
            busy = true
            job = Task {
                do {
                    guard let bytes = try await choice.loadTransferable(type: Data.self) else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    guard !Task.isCancelled else { return }
                    analyze(bytes)
                } catch {
                    if !Task.isCancelled { failure = error.localizedDescription; busy = false }
                }
            }
        }
        .onDisappear { if !camera { job?.cancel() } }
        .alert("Couldn’t add photo", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
    }

    private func analyze(_ input: Data, cutout: Bool = true) {
        busy = true
        data = input
        job = Task {
            do {
                let output = try await ScannerEngine.scan(input, cutout: cutout)
                guard !Task.isCancelled else { return }
                result = output
            } catch {
                guard !Task.isCancelled else { return }
                failure = error.localizedDescription
            }
            busy = false
        }
    }

    private func openCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            failure = "Camera unavailable. Choose a photo instead."
            return
        }
        Task {
            if await AVCaptureDevice.requestAccess(for: .video) { camera = true }
            else { failure = "Allow camera access in Settings or choose an existing photo." }
        }
    }
}

private struct Camera: UIViewControllerRepresentable {
    let complete: (Data?) -> Void
    func makeCoordinator() -> Delegate { Delegate(complete) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Delegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let complete: (Data?) -> Void
        init(_ complete: @escaping (Data?) -> Void) { self.complete = complete }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { complete(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            complete((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.94))
        }
    }
}

struct PieceEditor: View {
    @Environment(Wardrobe.self) private var closet
    @Environment(LookSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var item: Garment
    @State private var deleting = false
    @State private var error: String?
    let scan: ScanResult?
    var rescan: ((Bool) -> Void)?
    var retake: (() -> Void)?

    init(original: Garment, scan: ScanResult? = nil, rescan: ((Bool) -> Void)? = nil, retake: (() -> Void)? = nil) {
        self._item = State(initialValue: original)
        self.scan = scan
        self.rescan = rescan
        self.retake = retake
    }

    var body: some View {
        Form {
            Section {
                if let scan {
                    if let image = UIImage(data: scan.png) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity)
                            .frame(height: 200).padding(8)
                    }
                    HStack {
                        Button(scan.isolated ? "Use full photo" : "Retry cutout") { rescan?(!scan.isolated) }
                        Spacer()
                        Button("Different photo") { retake?() }
                    }.font(.subheadline).buttonStyle(.borderless)
                    if !scan.warnings.isEmpty {
                        Label(scan.warnings.joined(separator: " "), systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.primary).symbolRenderingMode(.multicolor)
                    }
                } else {
                    PiecePhoto(item: item).frame(height: 210).padding(8)
                    Button("Style this piece", systemImage: "sparkles") {
                        if save() { session.start(item) }
                    }.disabled(item.seasons.isEmpty)
                }
            }
            Section("Details") {
                TextField(item.title, text: $item.name)
                Picker("Garment", selection: $item.kind) {
                    ForEach(Slot.allCases) { slot in
                        Section(slot.rawValue) {
                            ForEach(Kind.allCases.filter { $0.slot == slot }) { kind in Text(kind.rawValue).tag(kind) }
                        }
                    }
                }.pickerStyle(.navigationLink)
                .onChange(of: item.kind) { _, kind in
                    item.style = kind.style
                    item.formality = kind.formality
                    item.fit = kind.fit
                    item.seasons = kind.seasons
                }
                choice("Pattern", $item.pattern)
                ColorPicker("Main · " + item.primary.name, selection: color($item.primary), supportsOpacity: false)
                if let secondary = item.secondary {
                    ColorPicker("Accent · " + secondary.name, selection: Binding(
                        get: { secondary.color }, set: { item.secondary = RGB($0) }), supportsOpacity: false)
                    Button("Remove accent") { item.secondary = nil }
                } else {
                    Button("Add accent color", systemImage: "plus.circle") { item.secondary = RGB(r: 1, g: 1, b: 1) }
                }
            }
            Section {
                choice("Style", $item.style)
                choice("Formality", $item.formality)
                choice("Fit", $item.fit)
                Menu {
                    ForEach(Season.allCases) { season in
                        Toggle(season.rawValue, isOn: Binding(get: { item.seasons.contains(season) }, set: {
                            if $0 { item.seasons.insert(season) } else { item.seasons.remove(season) }
                        }))
                    }
                } label: {
                    LabeledContent("Seasons", value: seasonsText)
                }.menuActionDismissBehavior(.disabled)
            } header: { Text("Styling") } footer: {
                Text("Changing the garment type resets these suggestions. Confirm the fit and select at least one season.")
            }
            if scan == nil {
                Button("Delete item", role: .destructive) { deleting = true }
            }
        }
        .navigationTitle(scan == nil ? "Edit piece" : "Review piece").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(scan == nil ? "Save" : "Add") { _ = save() }.disabled(item.seasons.isEmpty)
            }
        }
        .alert("Couldn’t save changes", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
        .confirmationDialog("Remove this piece and all favorites that include it?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete item", role: .destructive) {
                do { try closet.delete(item); dismiss() } catch { self.error = error.localizedDescription }
            }
        }
    }

    private var seasonsText: String {
        if item.seasons.isEmpty { return "Choose a season" }
        if item.seasons.count == Season.allCases.count { return "All" }
        return Season.allCases.filter { item.seasons.contains($0) }.map(\.rawValue).joined(separator: ", ")
    }

    private func choice<T: ClosetChoice>(_ title: String, _ selection: Binding<T>) -> some View {
        Picker(title, selection: selection) {
            ForEach(Array(T.allCases), id: \.self) { value in Text(value.rawValue).tag(value) }
        }
    }
    private func color(_ field: Binding<RGB>) -> Binding<Color> {
        Binding(get: { field.wrappedValue.color }, set: { field.wrappedValue = RGB($0) })
    }

    private func save() -> Bool {
        do { try closet.store(item, png: scan?.png); dismiss(); return true }
        catch { self.error = error.localizedDescription; return false }
    }
}
