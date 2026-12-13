import SwiftUI
import ImageIO

@main struct FashionEye: App {
    @State private var closet = Wardrobe()
    @State private var session = LookSession()

    var body: some Scene {
        WindowGroup {
            @Bindable var session = session
            Group {
                if let failure = closet.loadError {
                    ContentUnavailableView {
                        Label("Can’t open your closet", systemImage: "lock.trianglebadge.exclamationmark")
                    } description: {
                        Text(failure)
                    } actions: {
                        Button("Try again") { closet.load() }
                    }
                } else {
                    TabView(selection: $session.tab) {
                        Tab("Closet", systemImage: "hanger", value: 0) { ClosetView() }
                        Tab("Outfit Generator", systemImage: "sparkles", value: 1) { GeneratorView() }
                        Tab("Favorites", systemImage: "heart", value: 2) { FavoritesView() }
                    }
                }
            }
            .tint(Color.ink)
            .environment(closet).environment(session)
            .alert("FashionEye", isPresented: Binding(get: { closet.message != nil }, set: { if !$0 { closet.message = nil } })) {
                Button("OK") { closet.message = nil }
            } message: { Text(closet.message ?? "") }
        }
    }
}

extension Color {
    static let ink = Color(uiColor: .label)
    static let paper = Color(uiColor: .secondarySystemBackground)
}

struct GlassSymbol: View {
    let name: String
    var body: some View {
        Image(systemName: name)
            .font(.system(size: 52, weight: .light))
            .symbolRenderingMode(.hierarchical)
            .frame(width: 114, height: 114)
            .glassEffect(.regular, in: Circle())
    }
}

extension Slot {
    var symbol: String {
        switch self {
        case .top: return "tshirt"
        case .bottom: return "figure.walk"
        case .onePiece: return "hanger"
        case .layer: return "square.2.layers.3d"
        case .shoes: return "shoe"
        case .accessory: return "bag"
        }
    }
}

extension RGB {
    var color: Color { Color(red: r, green: g, blue: b) }
    init(_ color: Color) {
        var rr: CGFloat = 0, gg: CGFloat = 0, bb: CGFloat = 0
        UIColor(color).getRed(&rr, green: &gg, blue: &bb, alpha: nil)
        self.init(r: min(1,max(0,Double(rr))), g: min(1,max(0,Double(gg))), b: min(1,max(0,Double(bb))))
    }
}

struct Palette: View {
    var item: Garment
    var body: some View {
        HStack(spacing: -3) {
            ForEach([item.primary, item.secondary].compactMap { $0 }.indices, id: \.self) { i in
                Circle().fill((i == 0 ? item.primary : (item.secondary ?? item.primary)).color)
                    .overlay(Circle().stroke(.primary.opacity(0.18)))
                    .frame(width: 15, height: 15)
            }
        }.accessibilityLabel([item.primary.name, item.secondary?.name].compactMap { $0 }.joined(separator: ", "))
    }
}

private actor ImageShelf {
    static let shared = ImageShelf()
    private let cache = NSCache<NSURL, UIImage>()
    init() { cache.totalCostLimit = 48 * 1024 * 1024 }
    func get(_ url: URL) -> UIImage? {
        if let image = cache.object(forKey: url as NSURL) { return image }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 640]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cg)
        cache.setObject(image, forKey: url as NSURL, cost: cg.bytesPerRow * cg.height)
        return image
    }
}

struct PiecePhoto: View {
    @Environment(Wardrobe.self) private var closet
    var item: Garment
    @State private var image: UIImage?
    @State private var failed = false
    var body: some View {
        ZStack {
            Color.clear
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .shadow(color: .black.opacity(0.11), radius: 5, y: 5)
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
            } else { ProgressView() }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(item.title)
        .task(id: item.id) {
            failed = false
            image = nil
            let loaded = await ImageShelf.shared.get(closet.photo(item.id))
            guard !Task.isCancelled else { return }
            image = loaded
            failed = loaded == nil
        }
    }
}

struct PieceLine: View {
    let item: Garment
    var body: some View {
        HStack(spacing: 14) {
            PiecePhoto(item: item).padding(5).frame(width: 60, height: 62)
                .background(Color.paper, in: .rect(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 5) {
                Text(item.title).font(.headline).lineLimit(2)
                Text(item.pattern.rawValue + " · " + item.formality.rawValue)
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Palette(item: item)
        }.contentShape(Rectangle())
    }
}

struct ClosetView: View {
    @Environment(Wardrobe.self) private var closet
    @Environment(LookSession.self) private var session
    @State private var filter: Slot?
    @State private var query = ""
    @State private var editor: Garment?
    @State private var adding = false
    private var filtered: [Garment] {
        closet.catalog.pieces.filter { item in
            let keywords = [item.title, item.kind.rawValue, item.primary.name, item.secondary?.name ?? "",
                            item.pattern.rawValue, item.style.rawValue, item.formality.rawValue].joined(separator: " ")
            return (filter == nil || filter == item.slot) && (query.isEmpty || keywords.localizedCaseInsensitiveContains(query))
        }
    }
    var body: some View {
        NavigationStack {
            Group {
                if closet.catalog.pieces.isEmpty {
                    VStack(spacing: 18) {
                        GlassSymbol(name: "hanger")
                        Text("Start with a favorite").font(.title.bold())
                        Text("Add a top, bottoms and shoes, or a one-piece and shoes, for your first look.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("Add clothing", systemImage: "plus") { adding = true }
                            .buttonStyle(.glassProminent).controlSize(.large).padding(.top, 6)
                    }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(uiColor: .systemGroupedBackground))
                } else {
                    collection
                }
            }
            .navigationTitle("Closet")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add clothing", systemImage: "plus") { adding = true }
                }
            }
            .sheet(isPresented: $adding) { ImportView() }
            .sheet(item: $editor) { item in
                NavigationStack { PieceEditor(original: item) }
            }
            .onChange(of: closet.catalog.pieces.count) {
                if adding { filter = nil; query = "" }
            }
        }
    }
    private var collection: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScrollView(.horizontal) {
                    HStack {
                        chip("All · \(closet.catalog.pieces.count)", nil)
                        ForEach(Slot.allCases) { slot in chip(slot.rawValue, slot) }
                    }.padding(.horizontal, 18)
                }.scrollIndicators(.hidden).scrollClipDisabled()
                if filtered.isEmpty {
                    ContentUnavailableView("No matching clothes", systemImage: "magnifyingglass",
                        description: Text("Try another category or search term."))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 153), spacing: 14)], spacing: 22) {
                    ForEach(filtered) { item in
                        Button { editor = item } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                PiecePhoto(item: item).padding(13).aspectRatio(0.88, contentMode: .fit)
                                    .background(Color.paper, in: .rect(cornerRadius: 22))
                                HStack {
                                    Text(item.title).font(.subheadline.bold()).lineLimit(1)
                                    Spacer(minLength: 2)
                                    Palette(item: item)
                                }
                                Text(item.style.rawValue + " · " + item.pattern.rawValue)
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .contextMenu {
                            Button("Style this piece", systemImage: "sparkles") { session.start(item) }
                            Button("Edit details", systemImage: "pencil") { editor = item }
                        }
                    }
                }.padding(.horizontal, 18)
            }.padding(.vertical)
        }
        .searchable(text: $query, prompt: "Find a color, piece or style")
    }
    private func chip(_ label: String, _ slot: Slot?) -> some View {
        let active = filter == slot
        return Button {
            withAnimation(.snappy) { filter = slot }
        } label: {
            Label(label, systemImage: slot?.symbol ?? "square.grid.2x2")
                .font(.subheadline.weight(active ? .semibold : .medium))
                .padding(.horizontal, 15).frame(minHeight: 42)
                .foregroundStyle(active ? Color(uiColor: .systemBackground) : .ink)
                .contentShape(Capsule())
        }.buttonStyle(.plain)
            .glassEffect(.regular.tint(active ? Color.ink : nil).interactive(), in: Capsule())
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}
