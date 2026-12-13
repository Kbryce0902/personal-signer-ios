import Foundation

/// Only a picker reference is held for each pending selection. The scanner owns
/// one full-size source at a time. Tokens invalidate late completions after skip.
struct ReviewQueue<Source> {
    private var sources: [Source] = []
    private(set) var position = 0
    private(set) var added = 0
    private(set) var ticket = UUID()
    private(set) var cutout = true

    var count: Int { sources.count }
    var isBatch: Bool { count > 1 }
    var isLast: Bool { position + 1 == count }
    var current: Source? { sources.indices.contains(position) ? sources[position] : nil }
    var progress: String { "Photo \(position + 1) of \(count)" }

    mutating func begin(_ selection: [Source]) {
        self = Self()
        sources = selection
    }

    mutating func retry(cutout: Bool) {
        self.cutout = cutout
        ticket = UUID()
    }

    func accepts(_ token: UUID) -> Bool {
        token == ticket && sources.indices.contains(position)
    }

    /// A failed save keeps the current ticket and draft in place.
    mutating func advance(_ token: UUID, saving persist: (() throws -> Void)? = nil) throws {
        guard accepts(token) else { return }
        if let persist { try persist(); added += 1 }
        position += 1
        retry(cutout: true)
    }
}
