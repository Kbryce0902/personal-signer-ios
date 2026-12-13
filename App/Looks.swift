import SwiftUI

@MainActor @Observable
final class LookSession {
    var tab = 0
    var locked = Set<UUID>()
    var occasion: Occasion?
    var season: Season?
    var looks: [Outfit] = []
    var index = 0
    var busy = false
    var revision = 0
    private var generatedRevision = -1
    private var advanceFrom: String?
    var current: Outfit? { looks.indices.contains(index) ? looks[index] : nil }
    var showingSaved = false
    private var work: Task<[Outfit], Never>?

    func start(_ item: Garment? = nil) {
        locked = item.map { [$0.id] } ?? []
        occasion = nil
        season = nil
        tab = 1
        refresh()
    }
    func refresh(advance: Bool = false) {
        advanceFrom = advance ? current?.id : nil
        showingSaved = false
        revision += 1
    }
    func open(_ look: Outfit) {
        work?.cancel()
        busy = false
        locked = []
        season = nil
        occasion = nil
        showingSaved = true
        looks = [look]
        index = 0
        tab = 1
    }
    func generate(_ catalog: Catalog) async {
        guard !showingSaved, revision != generatedRevision else { return }
        work?.cancel()
        locked.formIntersection(Set(catalog.pieces.map(\.id)))
        let fixed = locked, event = occasion, time = season
        let task = Task.detached(priority: .userInitiated) {
            Stylist.rank(catalog.pieces, locked: fixed, occasion: event, season: time, feedback: catalog.feedback)
        }
        busy = true
        work = task
        let ranked = await task.value
        guard !task.isCancelled, !Task.isCancelled, !showingSaved else { return }
        generatedRevision = revision
        looks = ranked
        if let advanceFrom, let previous = ranked.firstIndex(where: { $0.id == advanceFrom }) {
            index = (previous + 1) % ranked.count
        } else { index = 0 }
        advanceFrom = nil
        busy = false
    }
    func toggleLock(_ item: Garment) {
        if locked.contains(item.id) { locked.remove(item.id) } else { locked.insert(item.id) }
        if let selected = current {
            looks = [selected] + looks.filter { $0.id != selected.id && locked.isSubset(of: Set($0.ids)) }
            index = 0
        }
    }
    func replace(with outfit: Outfit) {
        looks = [outfit] + looks.filter { $0.id != outfit.id }
        index = 0
    }
}

struct GeneratorView: View {
    @Environment(Wardrobe.self) private var closet
    @Environment(LookSession.self) private var session
    @State private var anchorSheet = false
    @State private var swapping: Garment?
    @State private var lastPieces: [Garment]?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    controls
                    if session.busy {
                        ProgressView("Coordinating your closet…").frame(maxWidth: .infinity, minHeight: 320)
                    } else if let look = session.current {
                        header(look)
                        Board(look: look, swap: { swapping = $0 })
                        HStack(spacing: 16) {
                            Button { session.refresh(advance: true) } label: {
                                Label(session.locked.isEmpty ? "Generate another" : "Style locked", systemImage: "sparkles")
                                    .lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)
                            }.buttonStyle(ActionGlass())
                            vote(look, 1, "hand.thumbsup")
                            vote(look, -1, "hand.thumbsdown")
                        }.controlSize(.large)
                        VStack(alignment: .leading, spacing: 7) {
                            Text("Why it works").font(.headline)
                            Text(look.reasons.joined(separator: " ")).foregroundStyle(.secondary)
                        }.font(.subheadline)
                        Text("Tap a piece to replace it. Locks stay in place when you generate again. Ratings shape future looks.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else { empty }
                }.padding(.horizontal, 18).padding(.vertical, 12)
            }
            .navigationTitle("Outfit Generator").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Choose starting piece", systemImage: "hanger") { anchorSheet = true }
                        .disabled(closet.catalog.pieces.isEmpty)
                }
            }
            .sheet(isPresented: $anchorSheet) {
                NavigationStack {
                    List(closet.catalog.pieces) { piece in
                        Button { session.start(piece); anchorSheet = false } label: { PieceLine(item: piece) }
                            .buttonStyle(.plain)
                    }.navigationTitle("Start with a piece")
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { anchorSheet = false } } }
                }
            }
            .sheet(item: $swapping) { item in
                if let look = session.current { SwapView(target: item, look: look) }
            }
            .task(id: session.revision) {
                if let lastPieces, lastPieces != closet.catalog.pieces { session.showingSaved = false }
                lastPieces = closet.catalog.pieces
                await session.generate(closet.catalog)
            }
            .onChange(of: closet.catalog.pieces) {
                lastPieces = closet.catalog.pieces
                session.refresh()
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                filter("Occasion", "calendar", Binding(get: { session.occasion }, set: { session.occasion = $0; session.refresh() }))
                filter("Season", "leaf", Binding(get: { session.season }, set: { session.season = $0; session.refresh() }))
                Spacer()
                if !session.locked.isEmpty || session.season != nil || session.occasion != nil {
                    Button("Reset", systemImage: "arrow.counterclockwise") { session.start() }
                        .labelStyle(.iconOnly).buttonStyle(.glass)
                }
            }
            if !session.locked.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(closet.catalog.pieces.filter { session.locked.contains($0.id) }) { item in
                            Button {
                                session.locked.remove(item.id)
                                session.refresh()
                            } label: {
                                Label(item.title, systemImage: "lock.open").font(.caption.bold())
                            }.buttonStyle(.glass).accessibilityLabel("Unlock " + item.title)
                        }
                    }
                }.scrollIndicators(.hidden)
            }
        }
    }
    private func filter<T: ClosetChoice>(_ name: String, _ symbol: String, _ value: Binding<T?>) -> some View {
        Menu {
            Picker(name, selection: value) {
                Text("Any " + name.lowercased()).tag(nil as T?)
                ForEach(Array(T.allCases), id: \.self) { item in
                    Text(item.rawValue).tag(Optional(item))
                }
            }
        } label: {
            Label(value.wrappedValue?.rawValue ?? name, systemImage: symbol)
                .font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.72)
        }.buttonStyle(.glass)
    }
    private var empty: some View {
        let slots = Set(closet.catalog.pieces.map(\.slot))
        let ready = slots.contains(.shoes) && (slots.contains(.onePiece) || (slots.contains(.top) && slots.contains(.bottom)))
        return ContentUnavailableView {
            Label(ready ? "No close matches" : "A few pieces to go", systemImage: "hanger")
        } description: {
            Text(ready ? "Try a different occasion, unlock a piece or add more options that work together." :
                    "A look needs shoes and either a top and bottoms or a one-piece.")
        } actions: {
            if ready { Button("Clear filters and locks") { session.start() } }
            Button("Open closet") { session.tab = 0 }
        }
    }
    private func header(_ look: Outfit) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 1) {
                Button("Previous", systemImage: "chevron.left") { session.index -= 1 }
                .disabled(session.index == 0).labelStyle(.iconOnly).frame(width: 40, height: 44)
            Text("\(session.index + 1) of \(session.looks.count)").font(.subheadline.bold()).monospacedDigit()
            Button("Next", systemImage: "chevron.right") { session.index += 1 }
                .disabled(session.index + 1 >= session.looks.count).labelStyle(.iconOnly).frame(width: 40, height: 44)
            }.glassEffect(.regular, in: Capsule())
            Spacer()
            Text("\(look.score)/100").font(.headline.monospacedDigit()).foregroundStyle(Color.ink)
                .accessibilityLabel("Style score \(look.score) out of 100")
            Button("Favorite", systemImage: closet.isSaved(look) ? "heart.fill" : "heart") { closet.toggle(look) }
                .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle)
                .contentTransition(.symbolEffect(.replace)).accessibilityLabel(closet.isSaved(look) ? "Remove favorite" : "Save favorite")
        }
    }
    private func vote(_ look: Outfit, _ value: Int, _ symbol: String) -> some View {
        let selected = closet.catalog.feedback[look.id] == value
        return Button { closet.rate(look, value) } label: {
            Image(systemName: symbol + (selected ? ".fill" : ""))
                .contentTransition(.symbolEffect(.replace))
        }.buttonStyle(.glass).accessibilityLabel(value == 1 ? "More like this" : "Less like this")
            .accessibilityValue(selected ? "Selected" : "Unselected")
    }
}

struct Board: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(LookSession.self) private var session
    let look: Outfit
    let swap: (Garment) -> Void
    var body: some View {
        let pieces = look.items
        let height: CGFloat = pieces.count > 4 ? 122 : 172
        return VStack(spacing: 8) {
            ForEach(Array(stride(from: 0, to: pieces.count, by: 2)), id: \.self) { start in
                HStack(spacing: 8) {
                    ForEach(Array(pieces[start..<min(start+2, pieces.count)])) { piece in
                        cell(piece, height: height)
                    }
                }
            }
        }
    }
    private func cell(_ item: Garment, height: CGFloat) -> some View {
        let fixed = session.locked.contains(item.id)
        return ZStack(alignment: .topTrailing) {
            Button { swap(item) } label: {
                VStack(spacing: 2) {
                    PiecePhoto(item: item).padding(.horizontal, 14)
                    HStack {
                        Palette(item: item)
                        Text(item.title).font(.caption.weight(.medium)).lineLimit(1)
                    }.padding(.horizontal, 7)
                }.padding(.vertical, 10)
                    .frame(maxWidth: .infinity).frame(height: height).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(fixed)
            Button { session.toggleLock(item) } label: {
                Image(systemName: fixed ? "lock.fill" : "lock.open").font(.footnote.weight(.semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(fixed ? scheme.actionLabel : Color.ink)
                    .frame(width: 36, height: 36)
                    .glassEffect(.regular.tint(fixed ? scheme.actionFill : nil).interactive(), in: Circle())
                    .padding(6).contentShape(Rectangle())
            }.accessibilityLabel((fixed ? "Unlock " : "Lock ") + item.title)
        }.background(Color.paper, in: .rect(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.ink.opacity(fixed ? 0.7 : 0), lineWidth: 1.5).allowsHitTesting(false))
    }
}

struct SwapView: View {
    @Environment(Wardrobe.self) private var closet
    @Environment(LookSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    var target: Garment
    var look: Outfit
    var body: some View {
        let alternatives = Stylist.replacements(target, in: look, wardrobe: closet.catalog.pieces,
                    occasion: session.occasion, season: session.season, feedback: closet.catalog.feedback)
        NavigationStack {
            List(alternatives) { alternative in
                if let newItem = alternative.items.first(where: { $0.slot == target.slot }) {
                    Button { session.replace(with: alternative); dismiss() } label: {
                        HStack {
                            PieceLine(item: newItem)
                            Text("\(alternative.score)").monospacedDigit().foregroundStyle(Color.ink)
                        }
                    }.buttonStyle(.plain)
                }
            }
            .overlay {
                if alternatives.isEmpty {
                    ContentUnavailableView("No suitable swaps", systemImage: "arrow.triangle.2.circlepath",
                        description: Text("Add another option in \(target.slot.rawValue.lowercased()) or loosen your filters."))
                }
            }
            .navigationTitle("Replace " + target.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }.presentationDetents([.medium, .large])
    }
}

struct FavoritesView: View {
    @Environment(Wardrobe.self) private var closet
    @Environment(LookSession.self) private var session
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 24) {
                    ForEach(closet.catalog.saved, id: \.self) { ids in
                        let look = Stylist.evaluate(closet.resolve(ids), feedback: closet.catalog.feedback)
                        VStack(alignment: .leading, spacing: 10) {
                            Button { session.open(look) } label: {
                                HStack(spacing: 5) {
                                    ForEach(look.items) { item in PiecePhoto(item: item) }
                                }.frame(height: 146).padding(14)
                                    .background(Color.paper, in: .rect(cornerRadius: 24))
                            }.buttonStyle(.plain)
                            HStack {
                                Button { session.open(look) } label: {
                                    Text(look.items.map(\.title).joined(separator: " · "))
                                        .font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                                }.buttonStyle(.plain)
                                Spacer()
                                Button("Remove favorite", systemImage: "heart.fill") { closet.toggle(look) }
                                    .buttonStyle(.glass).labelStyle(.iconOnly)
                            }
                        }
                    }
                }.padding(18)
            }
            .overlay {
                if closet.catalog.saved.isEmpty {
                    ContentUnavailableView {
                        Label("Keep a look", systemImage: "heart")
                    } description: {
                        Text("Tap the heart on an outfit to save the combination here.")
                    } actions: { Button("Explore outfits") { session.tab = 1 }.buttonStyle(ActionGlass()) }
                }
            }.navigationTitle("Favorites")
        }
    }
}
