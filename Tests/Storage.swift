import Foundation

@main struct StorageChecks {
    @MainActor static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let w = Wardrobe(directory: dir)
        let pieces = [Kind.tee, .jeans, .sneakers].map { Garment(kind: $0, primary: RGB(r: 0.1, g: 0.1, b: 0.1)) }
        for piece in pieces { try w.store(piece, png: Data([1,2,3])) }
        let look = Outfit(items: pieces, score: 80, reasons: [])
        w.toggle(look)
        w.rate(look, 1)
        let reloaded = Wardrobe(directory: dir)
        precondition(reloaded.catalog == w.catalog && reloaded.isSaved(look))
        var top = pieces[0]
        top.name = "Favorite tee"
        try reloaded.store(top, png: nil)
        precondition(reloaded.resolve(look.ids).first?.title == top.name)
        try reloaded.delete(top)
        let after = Wardrobe(directory: dir)
        precondition(after.catalog.saved.isEmpty && after.catalog.feedback.isEmpty && after.catalog.pieces.count == 2)
        precondition(!FileManager.default.fileExists(atPath: after.photo(top.id).path))
        try Data([0]).write(to: dir.appendingPathComponent("catalog.json"))
        let corrupt = Wardrobe(directory: dir)
        precondition(corrupt.loadError != nil)
        do { try corrupt.store(top, png: Data([1])); fatalError("Overwrote corrupt index") } catch {}
        print("Storage checks passed (reload, favorite, feedback, edit, delete, corruption protection)")
    }
}
