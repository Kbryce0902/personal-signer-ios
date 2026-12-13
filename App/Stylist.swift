import Foundation

protocol ClosetChoice: RawRepresentable, CaseIterable, Codable, Hashable, Identifiable, Sendable where RawValue == String {}
extension ClosetChoice { var id: String { rawValue } }

enum Slot: String, ClosetChoice {
    case top = "Tops", bottom = "Bottoms", onePiece = "One-pieces", layer = "Layers", shoes = "Shoes", accessory = "Accessories"
}
enum Pattern: String, ClosetChoice {
    case solid = "Solid", stripes = "Stripes", checks = "Checks", dots = "Dots", floral = "Floral"
    case graphic = "Graphic", abstract = "Abstract", other = "Other"
    var complexity: Int {
        switch self {
        case .solid: return 0
        case .dots, .stripes: return 1
        default: return 2
        }
    }
}
enum Style: String, ClosetChoice {
    case classic = "Classic", minimal = "Minimal", streetwear = "Streetwear", sporty = "Sporty"
    case bohemian = "Bohemian", tailored = "Tailored"
}
enum Formality: String, ClosetChoice {
    case athletic = "Athletic", casual = "Casual", smart = "Smart casual", business = "Business", formal = "Formal"
    var level: Int { Self.allCases.firstIndex(of: self) ?? 1 }
}
enum Fit: String, ClosetChoice {
    case slim = "Slim", regular = "Regular", relaxed = "Relaxed", oversized = "Oversized"
}
enum Season: String, ClosetChoice {
    case spring = "Spring", summer = "Summer", fall = "Fall", winter = "Winter"
}
enum Occasion: String, ClosetChoice {
    case casual = "Casual", businessCasual = "Business casual", formal = "Formal", athletic = "Athletic"
}
enum Kind: String, ClosetChoice {
    case tee = "T-shirt", shirt = "Button-down", polo = "Polo", tank = "Tank", sweater = "Sweater"
    case hoodie = "Hoodie", blouse = "Blouse", jeans = "Jeans", trousers = "Trousers", shorts = "Shorts"
    case skirt = "Skirt", joggers = "Joggers", leggings = "Leggings", dress = "Dress", jumpsuit = "Jumpsuit"
    case jacket = "Jacket", coat = "Coat", blazer = "Blazer", cardigan = "Cardigan", sneakers = "Sneakers"
    case dressShoes = "Dress shoes", boots = "Boots", sandals = "Sandals", hat = "Hat", bag = "Bag"
    case belt = "Belt", scarf = "Scarf", accessory = "Accessory", other = "Other top"

    var slot: Slot {
        switch self {
        case .jeans, .trousers, .shorts, .skirt, .joggers, .leggings: return .bottom
        case .dress, .jumpsuit: return .onePiece
        case .jacket, .coat, .blazer, .cardigan: return .layer
        case .sneakers, .dressShoes, .boots, .sandals: return .shoes
        case .hat, .bag, .belt, .scarf, .accessory: return .accessory
        default: return .top
        }
    }

    var formality: Formality {
        switch self {
        case .leggings, .joggers: return .athletic
        case .blazer, .dressShoes, .trousers, .shirt, .blouse: return .business
        case .polo, .sweater, .cardigan, .coat, .skirt, .dress, .jumpsuit, .boots, .bag, .belt, .scarf, .accessory: return .smart
        default: return .casual
        }
    }

    var style: Style {
        switch self {
        case .leggings, .joggers, .sneakers, .tank: return .sporty
        case .blazer, .dressShoes, .trousers: return .tailored
        case .hoodie, .hat: return .streetwear
        case .tee, .other, .coat, .bag, .belt: return .minimal
        default: return .classic
        }
    }
    var seasons: Set<Season> {
        switch self {
        case .shorts, .tank, .sandals: return [.spring, .summer]
        case .sweater, .hoodie, .jacket, .cardigan, .boots: return [.spring, .fall, .winter]
        case .scarf, .coat: return [.fall, .winter]
        default: return Set(Season.allCases)
        }
    }
    var fit: Fit {
        switch self {
        case .leggings: return .slim
        case .joggers, .hoodie: return .relaxed
        default: return .regular
        }
    }
}

struct RGB: Hashable, Codable, Sendable {
    var r: Double
    var g: Double
    var b: Double
    var value: Double { max(r, g, b) }
    var chroma: Double { value - min(r, g, b) }
    var saturation: Double { value == 0 ? 0 : chroma / value }
    var hue: Double {
        let delta = chroma
        guard delta > 0 else { return 0 }
        let h: Double
        if r == value { h = (g - b) / delta }
        else if g == value { h = 2 + (b - r) / delta }
        else { h = 4 + (r - g) / delta }
        return h < 0 ? h * 60 + 360 : h * 60
    }
    var lightness: Double {
        // Perceived brightness gives yellow and blue different visual weights at equal HSV value.
        0.299 * r + 0.587 * g + 0.114 * b
    }
    func angle(to c: RGB) -> Double {
        let d = abs(hue - c.hue)
        return min(d, 360 - d)
    }
    var neutral: Bool {
        saturation < 0.15 || chroma < 0.09 || value < 0.21 ||
        ((18...52).contains(hue) && (value < 0.59 || saturation < 0.42)) ||
        ((205...248).contains(hue) && value < 0.46)
    }
    var vivid: Bool { !neutral && saturation > 0.58 && value > 0.58 }
    var name: String {
        if value < 0.16 { return "Black" }
        if chroma < 0.065 || saturation < 0.09 {
            if value > 0.9 { return "White" }
            return value < 0.36 ? "Charcoal" : "Gray"
        }
        switch hue {
        case 0..<17, 346...360: return value < 0.55 ? "Burgundy" : saturation < 0.49 ? "Pink" : "Red"
        case 17..<46: return value < 0.63 ? "Brown" : saturation < 0.42 ? "Beige" : "Orange"
        case 46..<69: return saturation < 0.27 ? "Cream" : value < 0.63 ? "Olive" : "Yellow"
        case 69..<164: return hue < 90 && value < 0.67 ? "Olive" : "Green"
        case 164..<198: return value < 0.63 ? "Teal" : "Turquoise"
        case 198..<254: return value < 0.46 ? "Navy" : "Blue"
        case 254..<311: return "Purple"
        default: return "Pink"
        }
    }
}

struct Garment: Hashable, Codable, Identifiable, Sendable {
    var id = UUID()
    var name = ""
    var kind: Kind
    var primary: RGB
    var secondary: RGB?
    var pattern: Pattern = .solid
    var style: Style
    var formality: Formality
    var fit: Fit
    var seasons: Set<Season>
    var slot: Slot { kind.slot }
    var title: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "\(primary.name) \(kind.rawValue.lowercased())" : trimmed
    }
    init(kind: Kind, primary: RGB) {
        self.kind = kind
        self.primary = primary
        self.style = kind.style
        self.formality = kind.formality
        self.fit = kind.fit
        self.seasons = kind.seasons
    }
}

struct Outfit: Hashable, Codable, Identifiable, Sendable {
    var items: [Garment]
    var score: Int
    var reasons: [String]
    var ids: [UUID] { items.map(\.id) }
    var id: String { ids.map(\.uuidString).sorted().joined(separator: "|") }
}

enum Stylist {
    private static let minimumScore = 65

    // Stored votes are attached to the exact look. Learn small, bounded preferences for
    // pairs too, so one dislike doesn't effectively ban an otherwise useful garment.
    private struct Votes {
        var exact = [String: Int]()
        var pairs = [UUID: [UUID: Int]]()
        init(_ feedback: [String: Int]) {
            for (key, vote) in feedback where vote != 0 {
                let ids = key.split(separator: "|").compactMap { UUID(uuidString: String($0)) }
                let weight = vote > 0 ? 1 : -1
                exact[key] = weight
                for a in ids {
                    for b in ids where a != b { pairs[a, default: [:]][b, default: 0] += weight }
                }
            }
        }
        func adjustment(_ items: [Garment]) -> Int {
            guard !exact.isEmpty else { return 0 }
            let key = items.map { $0.id.uuidString }.sorted().joined(separator: "|")
            if let vote = exact[key] { return vote > 0 ? 7 : -40 }
            var sum = 0
            for (i, item) in items.enumerated() {
                guard let weights = pairs[item.id] else { continue }
                for partner in items.dropFirst(i + 1) {
                    sum += weights[partner.id] ?? 0
                }
            }
            return min(5, max(-5, sum * 2))
        }
    }

    private static func eligible(_ piece: Garment, _ occasion: Occasion?, _ season: Season?) -> Bool {
        if let season, !piece.seasons.contains(season) { return false }
        guard let occasion else { return true }
        let level = piece.formality.level
        switch occasion {
        case .casual:
            return level <= 2 || (level == 3 && [.shirt, .blouse, .trousers, .blazer].contains(piece.kind))
        case .athletic:
            if piece.formality == .athletic { return true }
            guard level <= 1 else { return false }
            return [.tee, .tank, .shorts, .joggers, .leggings, .hoodie, .sneakers, .hat].contains(piece.kind)
                || piece.style == .sporty
        case .businessCasual:
            return level == 2 || level == 3
        case .formal:
            return level >= 3 || (level == 2 && [.coat, .bag, .belt, .scarf, .accessory].contains(piece.kind))
        }
    }

    private static func palette(_ a: RGB, _ b: RGB) -> Int {
        if a.neutral || b.neutral { return 0 }
        let angle = a.angle(to: b)
        if angle < 15 {
            return abs(a.value - b.value) < 0.09 && abs(a.saturation - b.saturation) > 0.36 ? -3 : 2
        }
        if angle < 52 { return a.vivid && b.vivid ? -3 : 2 }
        if angle > 151 { return a.vivid && b.vivid ? -9 : 3 }
        if a.vivid && b.vivid { return -19 }
        if a.vivid || b.vivid { return -6 }
        return -2
    }

    private struct Match {
        var points = 82
        var reasons = [String]()
        var admissible = true
    }

    // All pairs, including nonadjacent accessories, contribute to a single score.
    // The maximum clash and counts are tracked separately so a neutral extra piece
    // cannot dilute a pattern conflict or rescue two incompatible foundations.
    private static func assess(_ items: [Garment], _ votes: Votes, explain: Bool) -> Match {
        var result = Match()
        guard let first = items.first else { return Match(points: 0, admissible: false) }
        var seasons = first.seasons
        var neutralCount = 0, boldCount = 0, prints = 0, detail = 0
        var low = 4, high = 0, styleClash = 0, harmony = 0, clashes = 0
        var top: Garment?, bottom: Garment?, layer: Garment?
        var dark = 1.0, light = 0.0, echo = false, matchedStyle = false
        for (i, a) in items.enumerated() {
            seasons.formIntersection(a.seasons)
            if a.slot == .top || a.slot == .onePiece { top = a }
            if a.slot == .bottom { bottom = a }
            if a.slot == .layer { layer = a }
            if a.primary.neutral { neutralCount += 1 }
            if a.primary.vivid || a.secondary?.vivid == true { boldCount += 1 }
            if a.pattern != .solid { prints += 1 }
            detail += a.pattern.complexity
            if a.slot != .accessory {
                low = min(low, a.formality.level)
                high = max(high, a.formality.level)
                dark = min(dark, a.primary.lightness)
                light = max(light, a.primary.lightness)
            }
            for b in items.dropFirst(i + 1) {
                let primaryMatch = palette(a.primary, b.primary)
                if primaryMatch <= -19 { result.admissible = false }
                harmony = max(harmony, primaryMatch)
                clashes += min(primaryMatch, 0)
                for (accent, other) in [(a.secondary, b.primary), (b.secondary, a.primary)] {
                    guard let accent else { continue }
                    let accentMatch = palette(accent, other)
                    if accentMatch > 0 && accent.angle(to: other) < 15 { echo = true }
                    clashes += min(0, accentMatch / 2)
                }
                if let p = a.secondary, let q = b.secondary { clashes += min(0, palette(p, q) / 3) }
                if a.style == b.style { matchedStyle = true }
                let styles: Set<Style> = [a.style, b.style]
                if styles.contains(.tailored) && (styles.contains(.sporty) || styles.contains(.streetwear)) {
                    styleClash = max(styleClash, 13)
                }
                if styles.contains(.bohemian) && styles.contains(.sporty) { styleClash = max(styleClash, 6) }
            }
        }
        if seasons.isEmpty { result.admissible = false; result.points -= 24 }
        if high - low >= 3 || (high - low == 2 && high == 4) {
            result.admissible = false
            result.points -= 32
        } else if high - low == 2 {
            result.points -= 11
        } else if high == low || layer?.kind == .coat {
            result.points += 3
        }
        result.points += (matchedStyle ? 2 : 0) - styleClash
        if prints > 1 {
            result.points -= (prints - 1) * 10 + (detail - 2) * 7
            if detail >= 4 { result.admissible = false }
        }
        if prints == 1 && neutralCount >= items.count - 1 {
            result.points += 3
            if explain { result.reasons.append("Solid pieces let the print stand out.") }
        }
        if boldCount >= 2 {
            result.points -= (boldCount - 1) * 6
            if neutralCount == 0 { result.points -= 4 }
        }
        if boldCount == 1 && neutralCount >= items.count - 1 {
            result.points += 5
            if explain { result.reasons.append("Neutrals keep the bold color in focus.") }
        }
        result.points += harmony + clashes
        if echo {
            result.points += 4
            if explain { result.reasons.append("An accent color repeats in another piece.") }
        }
        if light - dark > 0.36 {
            result.points += 3
            if explain { result.reasons.append("Light and dark tones create contrast.") }
        } else if neutralCount == items.count {
            result.points += 2
            if explain { result.reasons.append("Similar neutral tones keep the palette quiet.") }
        } else if explain && harmony > 0 && clashes == 0 {
            result.reasons.append(harmony == 3 ? "Opposite hues add contrast without competing."
                                  : "Related hues tie the colors together.")
        }
        if let top, let bottom {
            let largeTop = top.fit == .oversized || top.fit == .relaxed
            let largeBottom = bottom.fit == .oversized || bottom.fit == .relaxed
            if largeTop && largeBottom {
                result.points -= (top.fit == .oversized && bottom.fit == .oversized) ? 10 : 4
            } else if largeTop != largeBottom {
                result.points += 3
                if explain { result.reasons.append("A closer fit balances the roomier piece.") }
            }
        }
        if let layer, let top {
            if layer.fit == .slim && [.oversized, .relaxed].contains(top.fit) { result.points -= 16 }
            if layer.kind == .blazer && [.hoodie, .tank].contains(top.kind) { result.points -= 12 }
        }
        if items.contains(where: { $0.slot == .shoes && $0.kind == .dressShoes }),
           let bottom, [.shorts, .leggings, .joggers].contains(bottom.kind) {
            result.admissible = false
            result.points -= 30
        }
        let preference = votes.adjustment(items)
        result.points = min(100, result.points) + preference
        if explain && preference > 0 { result.reasons.append("Includes a pairing you liked.") }
        if explain && result.reasons.isEmpty {
            result.reasons.append(high - low <= 1 ? "The pieces share a similar dress code." : "The pieces share a season.")
        }
        result.points = min(100, max(0, result.points))
        return result
    }

    static func evaluate(_ items: [Garment], feedback: [String: Int] = [:]) -> Outfit {
        makeOutfit(items, Votes(feedback))
    }

    private static func makeOutfit(_ items: [Garment], _ votes: Votes) -> Outfit {
        let match = assess(items, votes, explain: true)
        return Outfit(items: items, score: match.points, reasons: match.reasons)
    }

    static func replacements(_ target: Garment, in outfit: Outfit, wardrobe: [Garment],
                             occasion: Occasion? = nil, season: Season? = nil,
                             feedback: [String: Int] = [:]) -> [Outfit] {
        guard let index = outfit.ids.firstIndex(of: target.id) else { return [] }
        let votes = Votes(feedback)
        var results = [Outfit]()
        for candidate in wardrobe where candidate.slot == target.slot && candidate.id != target.id {
            var items = outfit.items
            items[index] = candidate
            guard items.allSatisfy({ eligible($0, occasion, season) }) else { continue }
            let match = assess(items, votes, explain: true)
            guard match.admissible && match.points >= minimumScore else { continue }
            results.append(Outfit(items: items, score: match.points, reasons: match.reasons))
        }
        return results.sorted { $0.score > $1.score }
    }

    private struct Candidate {
        var pieces: [Garment]
        var score: Int
        var preference = 0
    }

    // Tie-break only. A saved outfit always keeps the same compatibility score
    // when opened outside the original season or dress-code filter.
    private static func context(_ items: [Garment], occasion: Occasion?, season: Season?) -> Int {
        var value = 0
        for item in items {
            if let season, item.seasons.contains(season) {
                value += 4 - item.seasons.count
                if season == .winter && item.slot == .layer { value += 3 }
                if season == .summer && item.slot == .layer { value -= 2 }
            }
            switch occasion {
            case .formal:
                if item.kind == .blazer { value += 4 }
                if item.formality == .formal { value += 2 }
            case .athletic:
                if item.formality == .athletic { value += 2 }
            case .businessCasual:
                if item.formality == .smart { value += 1 }
            case .casual:
                if item.formality == .casual { value += 1 }
            case nil: break
            }
        }
        return value
    }

    // Extend the best partial looks at each slot, keeping search bounded even when
    // the full Cartesian product of a large closet is millions of combinations.
    private static func extend(_ base: [Candidate], with choices: [Garment], optional: Bool,
                               width: Int, votes: Votes) -> [Candidate] {
        var next = optional ? base : []
        for previous in base {
            if Task.isCancelled { return [] }
            for piece in choices {
                let pieces = previous.pieces + [piece]
                let rating = assess(pieces, votes, explain: false)
                if rating.admissible {
                    next.append(Candidate(pieces: pieces, score: rating.points))
                }
            }
            if next.count > width * 8 {
                next.sort { $0.score > $1.score }
                next.removeLast(next.count - width)
            }
        }
        return Array(next.sorted { $0.score > $1.score }.prefix(width))
    }

    static func rank(_ wardrobe: [Garment], locked: Set<UUID> = [],
                     occasion: Occasion? = nil, season: Season? = nil,
                     feedback: [String: Int] = [:], limit: Int = 12) -> [Outfit] {
        guard limit > 0 else { return [] }
        let available = wardrobe.filter { eligible($0, occasion, season) }
        let fixed = available.filter { locked.contains($0.id) }
        let reserved = Set(fixed.map(\.slot))
        guard fixed.count == locked.count, reserved.count == fixed.count else { return [] }
        let choices = Dictionary(grouping: available, by: \.slot)
        let votes = Votes(feedback)
        let width = min(384, max(96, min(limit, 64) * 6))
        var finalists = [Candidate]()
        let routes: [[Slot]] = [[.top, .bottom, .shoes], [.onePiece, .shoes]]
        for route in routes {
            let allowed = Set(route + [.layer, .accessory])
            guard reserved.isSubset(of: allowed), route.allSatisfy({ choices[$0] != nil }) else { continue }
            var beam = [Candidate(pieces: fixed, score: assess(fixed, votes, explain: false).points)]
            if !fixed.isEmpty && !assess(fixed, votes, explain: false).admissible { continue }
            let missing = route.filter { !reserved.contains($0) }
            // The widest role comes last so every garment can compete for a place.
            let ordered = missing.sorted { (choices[$0]?.count ?? 0) < (choices[$1]?.count ?? 0) }
            for slot in ordered {
                beam = extend(beam, with: choices[slot] ?? [], optional: false, width: width, votes: votes)
            }
            // Preserve strong simple looks even when many accessories have the same score.
            finalists += beam
            for slot in [Slot.layer, .accessory] where !reserved.contains(slot) {
                guard let options = choices[slot] else { continue }
                beam = extend(beam, with: options, optional: true, width: width, votes: votes)
                finalists += beam.filter { candidate in candidate.pieces.contains { $0.slot == slot } }
            }
        }
        let order: [Slot] = [.top, .onePiece, .bottom, .layer, .shoes, .accessory]
        var seen = Set<Set<UUID>>()
        var results = [Outfit]()
        // Keep a single best styling per base outfit before considering variants.
        var variants = [Outfit]()
        for index in finalists.indices {
            finalists[index].preference = context(finalists[index].pieces, occasion: occasion, season: season)
        }
        finalists.sort { ($0.score, $0.preference) > ($1.score, $1.preference) }
        for candidate in finalists where candidate.score >= minimumScore {
            let pieces = candidate.pieces.sorted {
                (order.firstIndex(of: $0.slot) ?? 0) < (order.firstIndex(of: $1.slot) ?? 0)
            }
            let core = Set(pieces.filter { $0.slot != .accessory && $0.slot != .layer }.map(\.id))
            if seen.insert(core).inserted {
                results.append(makeOutfit(pieces, votes))
            } else if variants.count < limit {
                variants.append(makeOutfit(pieces, votes))
            }
            if results.count == limit { break }
        }
        if results.count < limit {
            results += variants.prefix(limit - results.count)
        }
        return results.sorted { $0.score > $1.score }
    }
}
