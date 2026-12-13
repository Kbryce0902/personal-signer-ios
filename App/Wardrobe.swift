import Foundation
import Observation

struct Catalog: Codable, Equatable {
    var pieces: [Garment] = []
    var saved: [[UUID]] = []
    var feedback: [String: Int] = [:]
}

@MainActor @Observable
final class Wardrobe {
    private(set) var catalog = Catalog()
    private(set) var loadError: String?
    var message: String?
    let directory: URL
    private var index: URL { directory.appendingPathComponent("catalog.json") }

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Closet", isDirectory: true)) {
        self.directory = directory
        load()
    }

    func load() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: index.path) {
                catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: index))
            }
            loadError = nil
        } catch { loadError = error.localizedDescription }
    }

    func photo(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".png") }
    func resolve(_ ids: [UUID]) -> [Garment] {
        ids.compactMap { id in catalog.pieces.first { $0.id == id } }
    }

    private func commit(_ next: Catalog) throws {
        guard loadError == nil else { throw CocoaError(.fileReadCorruptFile) }
        try JSONEncoder().encode(next).write(to: index, options: .atomic)
        catalog = next
    }

    func store(_ piece: Garment, png: Data?) throws {
        var next = catalog
        if let i = next.pieces.firstIndex(where: { $0.id == piece.id }) {
            next.pieces[i] = piece
            next.saved.removeAll { ids in
                guard ids.contains(piece.id) else { return false }
                let roles = Set(next.pieces.filter { ids.contains($0.id) }.map(\.slot))
                return !Self.complete(roles) || roles.count != ids.count
            }
            try commit(next)
        } else {
            guard let png, !png.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            try png.write(to: photo(piece.id), options: .atomic)
            next.pieces.insert(piece, at: 0)
            do { try commit(next) } catch {
                try? FileManager.default.removeItem(at: photo(piece.id))
                throw error
            }
        }
    }

    static func complete(_ slots: Set<Slot>) -> Bool {
        let separates = slots.contains(.top) && slots.contains(.bottom)
        return slots.contains(.shoes) && (slots.contains(.onePiece)
            ? slots.isDisjoint(with: [.top, .bottom]) : separates)
    }

    func delete(_ piece: Garment) throws {
        var next = catalog
        next.pieces.removeAll { $0.id == piece.id }
        next.saved.removeAll { $0.contains(piece.id) }
        next.feedback = next.feedback.filter { !$0.key.contains(piece.id.uuidString) }
        try commit(next)
        let url = photo(piece.id)
        if FileManager.default.fileExists(atPath: url.path) {
            do { try FileManager.default.removeItem(at: url) }
            catch { message = "The item was removed, but its local image could not be erased. \(error.localizedDescription)" }
        }
    }

    func isSaved(_ look: Outfit) -> Bool { catalog.saved.contains { Set($0) == Set(look.ids) } }

    func toggle(_ look: Outfit) {
        var next = catalog
        if isSaved(look) { next.saved.removeAll { Set($0) == Set(look.ids) } }
        else { next.saved.insert(look.ids, at: 0) }
        do { try commit(next) } catch { message = error.localizedDescription }
    }

    func rate(_ look: Outfit, _ value: Int) {
        var next = catalog
        next.feedback[look.id] = next.feedback[look.id] == value ? nil : value
        do { try commit(next) } catch { message = error.localizedDescription }
    }
}
