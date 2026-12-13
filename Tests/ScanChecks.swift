import Foundation

@main struct ScanChecks {
    typealias Pixel = (UInt8, UInt8, UInt8, UInt8)

    static func sample(aspect: Double = 1, isolated: Bool = true, person: Bool = false,
                       paint: (Int, Int) -> Pixel) -> FabricSample {
        var bytes = [UInt8]()
        for y in 0..<128 {
            for x in 0..<128 {
                let (r,g,b,a) = paint(x, y)
                bytes.append(contentsOf: [r, g, b, a])
            }
        }
        return FabricSample.read(bytes, person: person, isolated: isolated, aspect: aspect)
    }

    static func main() {
        let red: Pixel = (220, 12, 16, 255), blue: Pixel = (22, 26, 227, 255)
        let white: Pixel = (245, 245, 245, 255), black: Pixel = (14, 14, 14, 255)
        let clear: Pixel = (0, 0, 0, 0), tan: Pixel = (210, 142, 99, 255)
        let solid = sample { x, y in
            if y < 16 && abs(x - 64) < 2 { return black } // thin hanger
            return abs(x - 64) < 26 && y >= 16 ? red : clear
        }
        precondition(solid.pattern == .solid && solid.primary.name == "Red" && solid.secondary == nil)
        let stripes = sample { x, _ in x % 12 < 8 ? blue : white }
        precondition(stripes.pattern == .stripes && stripes.primary.b > 0.8 && stripes.secondary?.name == "White")
        let check = sample { x, y in (x / 8 + y / 8) % 2 == 0 ? black : white }
        precondition(check.pattern == .checks && check.secondary != nil && check.uncertain)
        let dots = sample { x, y in
            let dx = x % 14 - 7, dy = y % 14 - 7
            return dx * dx + dy * dy < 13 ? black : white
        }
        precondition(dots.pattern == .dots && dots.secondary?.name == "Black")
        let mixed = sample { x, y in [white, red, blue, black][(x / 9 + y / 7 + y / 14) % 4] }
        precondition(mixed.pattern == .abstract && mixed.uncertain)
        let pants = sample(aspect: 0.56) { x, y in
            if y > 58 && abs(x - 64) < 9 { return clear }
            return (UInt8(14 + x / 20), 28, UInt8(160 + x / 2), 255)
        }
        precondition(pants.shape == .trousers && pants.secondary == nil && pants.pattern == .solid)
        let original = sample(isolated: false) { x, y in abs(x - 64) < 41 && abs(y - 64) < 42 ? blue : red }
        precondition(original.primary.b > 0.8 && original.secondary == nil && original.uncertain)
        let worn = sample(person: true) { x, _ in abs(x - 64) > 27 ? tan : blue }
        precondition(worn.primary.b > 0.8 && worn.uncertain)
        let bag = sample { _, _ in tan }
        precondition(bag.primary.r > 0.8 && bag.secondary == nil)
        let empty = sample { _, _ in clear }
        precondition(empty.uncertain && empty.pattern == .other)
        precondition(GarmentGuess.match([("shoe", 0.97), ("boot", 0.65)])?.kind == .boots)
        precondition(GarmentGuess.match([("t shirt", 0.89), ("shirt", 0.92)])?.kind == .tee)
        precondition(GarmentGuess.match([("sky", 1)]) == nil)
        print("Scan checks passed (10 synthetic pixel fixtures and 3 label cases)")
    }
}
