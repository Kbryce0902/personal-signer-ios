import SwiftUI
import PhotosUI
import AVFoundation

private enum PhotoSource {
    case library(PhotosPickerItem)
    case capture(Data)

    func load() async throws -> Data {
        switch self {
        case .library(let selection):
            guard let data = try await selection.loadTransferable(type: Data.self) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return data
        case .capture(let bytes): return bytes
        }
    }
}

struct ImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Wardrobe.self) private var closet
    @State private var picker: [PhotosPickerItem] = []
    @State private var queue = ReviewQueue<PhotoSource>()
    @State private var camera = false
    @State private var result: ScanResult?
    @State private var data: Data?
    @State private var failure: String?
    @State private var scanError: String?
    @State private var confirmStop = false
    @State private var previous: (Garment, Garment)?

    var body: some View {
        let ticket = queue.ticket
        NavigationStack {
            if queue.current == nil {
                if queue.count > 0 {
                    Color.clear
                } else {
                    sourcePicker
                }
            } else if let result {
                PieceEditor(original: result.garment, scan: result,
                    progress: queue.isBatch ? queue.progress : nil, last: queue.isLast,
                    rescan: { cutout, edited in
                        guard queue.accepts(ticket) else { return }
                        previous = (result.garment, edited)
                        self.result = nil
                        queue.retry(cutout: cutout)
                    },
                    retake: { reset() },
                    stop: { stop() },
                    skip: { skip(ticket) },
                    accept: { garment in
                        try accept(garment, png: result.png, ticket: ticket)
                    }
                ).id(ticket)
            } else {
                waiting(ticket)
            }
        }
        .interactiveDismissDisabled(queue.isBatch && queue.current != nil)
        .fullScreenCover(isPresented: $camera) {
            Camera { bytes in
                camera = false
                if let bytes { queue.begin([.capture(bytes)]) }
            }.ignoresSafeArea()
        }
        .onChange(of: picker) { _, choices in
            guard !choices.isEmpty else { return }
            queue.begin(choices.map(PhotoSource.library))
            picker = []
        }
        .task(id: ticket) { await analyze(ticket) }
        .alert("Couldn’t add photo", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
        .confirmationDialog("End this import?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("End import", role: .destructive) { reset(); dismiss() }
            Button("Keep reviewing", role: .cancel) {}
        } message: {
            Text("\(queue.added) added to your closet. The current photo and remaining selections won’t be saved.")
        }
    }

    private var sourcePicker: some View {
        ScrollView {
            VStack(spacing: 18) {
                GlassSymbol(name: "photo.on.rectangle.angled")
                    .padding(.top, 42)
                Text("Add to your closet").font(.title.bold())
                Text("Choose several photos at once. You’ll review each piece before it’s saved.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                VStack(spacing: 14) {
                    PhotosPicker(selection: $picker, maxSelectionCount: nil, selectionBehavior: .ordered, matching: .images) {
                        Label("Choose Photos", systemImage: "photo.stack").frame(maxWidth: .infinity)
                    }.buttonStyle(ActionGlass())
                    Button { openCamera() } label: {
                        Label("Take Photo", systemImage: "camera").frame(maxWidth: .infinity)
                    }.buttonStyle(.glass)
                }.controlSize(.large).padding(.vertical, 8)
                Text("Use one piece per photo. A plain background and soft light help FashionEye find the edges.")
                    .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary)
                Label("Processed on this iPhone", systemImage: "lock.fill")
                    .font(.footnote.weight(.medium)).foregroundStyle(.secondary).padding(.top, 8)
            }.padding(30)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
            }
        }
    }

    private func waiting(_ ticket: UUID) -> some View {
        VStack(spacing: 22) {
            if let scanError {
                Image(systemName: "photo.badge.exclamationmark").font(.largeTitle)
                Text("Couldn’t open this photo").font(.headline)
                Text(scanError).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Try Again", systemImage: "arrow.clockwise") {
                    self.scanError = nil
                    data = nil
                    let cutout = queue.cutout
                    queue.retry(cutout: cutout)
                }.buttonStyle(ActionGlass())
            } else {
                ProgressView().controlSize(.large)
                Text("Analyzing photo…").font(.headline)
            }
            if queue.isBatch {
                Button("Skip Photo", systemImage: "forward.end") { skip(ticket) }.buttonStyle(.glass)
            } else {
                Button("Choose Another Photo") { reset() }
            }
        }.padding()
        .navigationTitle(queue.isBatch ? queue.progress : "Add clothing")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark") { stop() }.labelStyle(.iconOnly)
            }
        }
    }

    private func stop() {
        if queue.isBatch { confirmStop = true }
        else { reset(); dismiss() }
    }
    private func reset() {
        queue.begin([])
        clearDraft()
    }
    private func clearDraft() {
        data = nil
        result = nil
        previous = nil
        scanError = nil
    }
    private func next() {
        clearDraft()
        if queue.current == nil { dismiss() }
    }
    private func accept(_ item: Garment, png: Data, ticket: UUID) throws {
        guard queue.accepts(ticket) else { return }
        let store = closet
        try queue.advance(ticket) { try store.store(item, png: png) }
        next()
    }
    private func skip(_ ticket: UUID) {
        guard queue.accepts(ticket) else { return }
        do { try queue.advance(ticket); next() }
        catch { failure = error.localizedDescription }
    }

    private func analyze(_ ticket: UUID) async {
        guard queue.accepts(ticket), let source = queue.current, result == nil else { return }
        do {
            let bytes: Data
            if let data { bytes = data } else { bytes = try await source.load() }
            guard queue.accepts(ticket), !Task.isCancelled else { return }
            data = bytes
            let scan = try await ScannerEngine.scan(bytes, cutout: queue.cutout)
            guard queue.accepts(ticket), !Task.isCancelled else { return }
            if let (first, edited) = previous {
                // Keep manual corrections if the reviewer switches the rendering.
                var g = scan.garment
                if edited.kind != first.kind {
                    g.kind = edited.kind
                    g.style = edited.style
                    g.formality = edited.formality
                    g.fit = edited.fit
                    g.seasons = edited.seasons
                }
                if edited.primary != first.primary { g.primary = edited.primary }
                if edited.secondary != first.secondary { g.secondary = edited.secondary }
                if edited.style != first.style { g.style = edited.style }
                if edited.formality != first.formality { g.formality = edited.formality }
                if edited.pattern != first.pattern { g.pattern = edited.pattern }
                if edited.fit != first.fit { g.fit = edited.fit }
                if edited.seasons != first.seasons { g.seasons = edited.seasons }
                g.name = edited.name
                result = ScanResult(png: scan.png, garment: g, warnings: scan.warnings, isolated: scan.isolated)
            } else { result = scan }
        } catch {
            if queue.accepts(ticket), !Task.isCancelled { scanError = error.localizedDescription }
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
    @Environment(\.colorScheme) private var scheme
    @Environment(Wardrobe.self) private var closet
    @Environment(LookSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var item: Garment
    @State private var deleting = false
    @State private var error: String?
    let scan: ScanResult?
    let progress: String?
    let last: Bool
    let rescan: ((Bool, Garment) -> Void)?
    let retake: (() -> Void)?
    let stop: (() -> Void)?
    let skip: (() -> Void)?
    let accept: ((Garment) throws -> Void)?

    init(original: Garment, scan: ScanResult? = nil, progress: String? = nil, last: Bool = true,
         rescan: ((Bool, Garment) -> Void)? = nil, retake: (() -> Void)? = nil,
         stop: (() -> Void)? = nil, skip: (() -> Void)? = nil,
         accept: ((Garment) throws -> Void)? = nil) {
        self._item = State(initialValue: original)
        self.scan = scan
        self.progress = progress
        self.last = last
        self.rescan = rescan
        self.retake = retake
        self.stop = stop
        self.skip = skip
        self.accept = accept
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
                        Button(scan.isolated ? "Use full photo" : "Retry cutout", systemImage: scan.isolated ? "photo" : "viewfinder") { rescan?(!scan.isolated, item) }
                        Spacer()
                        if progress == nil { Button("Different photo") { retake?() } }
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
        .navigationTitle(progress ?? (scan == nil ? "Edit piece" : "Review piece")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark") {
                    if let stop { stop() } else { dismiss() }
                }.labelStyle(.iconOnly)
            }
            if progress == nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button { _ = save() } label: {
                        Label(scan == nil ? "Save" : "Add", systemImage: "checkmark")
                            .labelStyle(.iconOnly).foregroundStyle(scheme.actionLabel)
                    }
                    .buttonStyle(.glassProminent).tint(scheme.actionFill)
                    .disabled(item.seasons.isEmpty)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if progress != nil {
                HStack(spacing: 14) {
                    Button("Skip", systemImage: "forward.end") { skip?() }
                        .buttonStyle(.glass)
                    Button { _ = save() } label: {
                        Label(last ? "Add & Finish" : "Add & Next", systemImage: "checkmark")
                            .lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)
                    }.buttonStyle(ActionGlass()).disabled(item.seasons.isEmpty)
                }.controlSize(.large).padding(.horizontal, 20).padding(.vertical, 10)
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
        do {
            if let accept { try accept(item) }
            else { try closet.store(item, png: nil); dismiss() }
            return true
        }
        catch { self.error = error.localizedDescription; return false }
    }
}
