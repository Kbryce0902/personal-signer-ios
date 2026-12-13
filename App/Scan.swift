import Foundation

#if !SAMPLE_TESTS
import Vision
import ImageIO
import CoreImage
import CoreGraphics
import CoreVideo
import UniformTypeIdentifiers

struct ScanResult: Sendable {
    let png: Data
    let garment: Garment
    let warnings: [String]
    let isolated: Bool
}

enum ScannerEngine {
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private enum PhotoError: LocalizedError {
        case decode, render
        var errorDescription: String? {
            switch self {
            case .decode: return "The image couldn’t be opened. Try a different photo."
            case .render: return "The photo couldn’t be processed. Try a smaller image."
            }
        }
    }

    // Nonisolated async work leaves the UI actor. ImageIO normalizes EXIF orientation
    // before Vision sees the pixels. Only the resized result is exported, without EXIF.
    static func scan(_ data: Data, cutout: Bool = true) async throws -> ScanResult {
        try Task.checkCancellation()
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1280,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let original = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw PhotoError.decode }
        var image = original
        var warnings = [String]()
        var isolated = false
        if cutout {
            if let object = try? foreground(original) {
                image = object.image
                isolated = true
                if object.multiple {
                    warnings.append("Several objects detected. Check that the cutout shows the right piece.")
                }
            } else if let simple = flatLay(original) {
                image = simple
                isolated = true
                warnings.append("Check the edges. FashionEye used the plain background to find this piece.")
            } else {
                warnings.append("No clear cutout. Retake against a plain, contrasting background for better results.")
            }
        } else {
            warnings.append("Using the full photo. The background may affect the colors.")
        }
        try Task.checkCancellation()
        let labels = (try? classify(image)) ?? []
        let person = labels.contains { ["human", "person", "portrait", "selfie", "face"].contains($0.0) && $0.1 > 0.3 }
        if person {
            warnings.append("A person may be in frame. Laying the garment flat works best.")
        }
        let n = FabricSample.size
        var dataRGBA = [UInt8](repeating: 0, count: n * n * 4)
        let drawn = dataRGBA.withUnsafeMutableBytes { bytes -> Bool in
            guard let bitmap = CGContext(data: bytes.baseAddress, width: n, height: n,
                                         bitsPerComponent: 8, bytesPerRow: n * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            bitmap.interpolationQuality = .high
            bitmap.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { throw PhotoError.render }
        let aspect = Double(image.width) / Double(image.height)
        let sample = FabricSample.read(dataRGBA, person: person, isolated: isolated, aspect: aspect)
        let guess = GarmentGuess.match(labels)
        let kind = guess?.kind ?? sample.shape
        var item = Garment(kind: kind, primary: sample.primary)
        item.secondary = sample.secondary
        item.pattern = sample.pattern
        if let printLabel = labels.first(where: { $0.1 > 0.45 && ["plaid","tartan","polka dot","floral","striped","stripes"].contains($0.0) }) {
            switch printLabel.0 {
            case "plaid", "tartan": item.pattern = .checks
            case "polka dot": item.pattern = .dots
            case "floral": item.pattern = .floral
            default: item.pattern = .stripes
            }
        }
        if item.pattern == .floral { item.style = .bohemian }
        if item.pattern == .graphic && kind == .tee { item.style = .streetwear }
        if item.pattern == .solid && sample.secondary == nil && kind == .tee { item.style = .minimal }
        if (guess?.confidence ?? 0) < 0.55 || !isolated {
            warnings.append("Check the garment type. The photo didn’t give a confident match.")
        }
        if sample.uncertain { warnings.append("Check both colors and the pattern under neutral light.") }
        try Task.checkCancellation()
        let png = NSMutableData()
        guard let sink = CGImageDestinationCreateWithData(png as CFMutableData, UTType.png.identifier as CFString, 1, nil)
        else { throw PhotoError.render }
        CGImageDestinationAddImage(sink, image, nil)
        guard CGImageDestinationFinalize(sink) else { throw PhotoError.render }
        return ScanResult(png: png as Data, garment: item, warnings: warnings, isolated: isolated)
    }

    private static func flatLay(_ original: CGImage) -> CGImage? {
        let w = original.width, h = original.height
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        var rgba = [UInt8](repeating: 0, count: 4*w*h)
        let drawn = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: 4*w, space: space, bitmapInfo: info) else { return false }
            ctx.draw(original, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn, let box = FlatLay.removeBackground(&rgba, width: w, height: h),
              let provider = CGDataProvider(data: Data(rgba) as CFData),
              let output = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                   bytesPerRow: w*4, space: space, bitmapInfo: CGBitmapInfo(rawValue: info),
                   provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return output.cropping(to: CGRect(x: box.x, y: box.y, width: box.width, height: box.height))
    }

    private static func foreground(_ image: CGImage) throws -> (image: CGImage, multiple: Bool) {
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])
        guard let result = request.results?.first, !result.allInstances.isEmpty else { throw PhotoError.render }
        var keep = result.allInstances
        let multiple = keep.count > 1
        if multiple, let id = mainSubject(result.instanceMask, candidates: keep) {
            keep = IndexSet(integer: id)
        }
        let buffer = try result.generateMaskedImage(ofInstances: keep, from: handler, croppedToInstancesExtent: true)
        let ci = CIImage(cvPixelBuffer: buffer)
        guard ci.extent.width > 24, ci.extent.height > 24,
              let cg = context.createCGImage(ci, from: ci.extent, format: .RGBA8, colorSpace: space)
        else { throw PhotoError.render }
        return (cg, multiple)
    }

    // Choose the largest centrally weighted connected subject. Selecting every instance
    // also picks up clothes beside it, props, or a separately segmented hanger.
    private static func mainSubject(_ mask: CVPixelBuffer, candidates: IndexSet) -> Int? {
        guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent8,
              CVPixelBufferLockBaseAddress(mask, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let p = CVPixelBufferGetBaseAddress(mask)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let w = CVPixelBufferGetWidth(mask), h = CVPixelBufferGetHeight(mask), stride = CVPixelBufferGetBytesPerRow(mask)
        var weights = [Int](repeating: 0, count: 256)
        for y in 0..<h {
            for x in 0..<w {
                let id = Int(p[y * stride + x])
                weights[id] += (abs(2 * x - w) < w / 2 && abs(2 * y - h) < h / 2) ? 3 : 1
            }
        }
        return candidates.filter { $0 > 0 && $0 < 256 && weights[$0] > 0 }.max { weights[$0] < weights[$1] }
    }

    private static func classify(_ image: CGImage) throws -> [(String, Float)] {
        // A neutral matte avoids turning transparent regions into black features.
        guard let bitmap = CGContext(data: nil, width: 512, height: 512, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw PhotoError.render }
        bitmap.setFillColor(red: 0.84, green: 0.84, blue: 0.84, alpha: 1)
        bitmap.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
        let factor = 480 / CGFloat(max(image.width, image.height))
        let w = factor * CGFloat(image.width), h = factor * CGFloat(image.height)
        bitmap.draw(image, in: CGRect(x: (512 - w) / 2, y: (512 - h) / 2, width: w, height: h))
        guard let cg = bitmap.makeImage() else { throw PhotoError.render }
        let request = VNClassifyImageRequest()
        try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        return (request.results ?? []).filter { $0.confidence > 0.075 }.map {
            ($0.identifier.lowercased().replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " "), $0.confidence)
        }.sorted { $0.1 > $1.1 }
    }
}
#endif

enum GarmentGuess {
    private static let labels: [(Kind, String)] = [
        (.tee,"t shirt|tee|tshirt|jersey"), (.tank,"tank top|tanktop|singlet"), (.polo,"polo shirt|polo"),
        (.shirt,"shirt|dress shirt|button down shirt"), (.blouse,"blouse|tunic"),
        (.hoodie,"hoodie|hooded sweatshirt|sweatshirt"), (.cardigan,"cardigan"), (.sweater,"sweater|jumper|pullover|turtleneck"),
        (.jeans,"jeans|blue jeans|jean|denim"), (.trousers,"pants|trousers|slacks|chinos"),
        (.joggers,"joggers|sweatpants|track pants"), (.leggings,"tights|leggings|yoga pants"),
        (.shorts,"shorts|short pants|swim trunks"), (.skirt,"skirt|miniskirt"), (.dress,"dress|gown|sundress"),
        (.jumpsuit,"jumpsuit|overalls|romper"), (.coat,"coat|overcoat|trench coat|parka"),
        (.jacket,"jacket|windbreaker|vest"), (.blazer,"blazer|suit|suit jacket|tuxedo"),
        (.boots,"boot|boots|cowboy boot"), (.dressShoes,"heel|high heels|loafer|loafers|dress shoe|pump|oxford shoe"),
        (.sneakers,"sneaker|sneakers|running shoe|athletic shoe|trainer|shoe|shoes|footwear"),
        (.sandals,"sandal|sandals|flip flop|flip flops|slippers"), (.hat,"cap|hat|beanie|baseball cap|cowboy hat|fedora"),
        (.belt,"belt"), (.bag,"bag|backpack|handbag|purse|tote bag|wallet"), (.scarf,"scarf|shawl"),
        (.accessory,"necklace|watch|wristwatch|bracelet|ring|sunglasses|eyeglasses|glasses|tie|necktie|bow tie|earring|earrings|gloves|socks|jewelry")
    ]
    static func match(_ scores: [(String, Float)]) -> (kind: Kind, confidence: Float)? {
        var matches = [Kind: Float]()
        for (label, score) in scores {
            if let pair = labels.first(where: { $0.1.split(separator: "|").contains(Substring(label)) }) {
                let generic = ["footwear","shoes","shoe","denim","shirt","pants"].contains(label)
                matches[pair.0] = max(matches[pair.0] ?? 0, score * (generic ? 0.48 : 1))
            }
        }
        let ranked = matches.sorted { $0.value > $1.value }
        guard let best = ranked.first else { return nil }
        let second = ranked.dropFirst().first?.value ?? 0
        return (best.key, best.value - 0.6 * second)
    }
}

// This layer has no dependency on camera, Vision or SwiftUI. Its input is a tightly
// packed, top-down 128² RGBA thumbnail with premultiplied sRGB color.
struct FabricSample {
    static let size = 128
    let primary: RGB
    let secondary: RGB?
    let pattern: Pattern
    let shape: Kind
    let uncertain: Bool

    private struct Swatch {
        var mass = 0.0
        var r = 0.0, g = 0.0, b = 0.0
        var color: RGB { RGB(r: r / mass, g: g / mass, b: b / mass) }
        mutating func include(_ c: RGB, _ weight: Double) {
            mass += weight
            r += c.r * weight
            g += c.g * weight
            b += c.b * weight
        }
    }

    private static func distance(_ a: RGB, _ b: RGB) -> Double {
        let x = a.r - b.r, y = a.g - b.g, z = a.b - b.b
        return (x * x + y * y + z * z) / 3
    }

    // Merge nearby bins, including lighter and darker samples of the same dye.
    // Very different values remain distinct so e.g. black/white prints survive.
    private static func related(_ a: RGB, _ b: RGB) -> Bool {
        if distance(a, b) < 0.013 { return true }
        let gap = abs(a.value - b.value)
        if a.chroma < 0.105 && b.chroma < 0.105 { return gap < 0.235 }
        return a.chroma > 0.07 && b.chroma > 0.07 && a.angle(to: b) < 16 &&
            abs(a.saturation - b.saturation) < 0.25 && gap < 0.33
    }

    static func read(_ bytes: [UInt8], person: Bool, isolated: Bool, aspect: Double) -> FabricSample {
        let n = size
        precondition(bytes.count == n * n * 4)
        var histogram = [Swatch](repeating: Swatch(), count: 512)
        var pixels = [RGB?](repeating: nil, count: n * n)
        var occupied = [Int](repeating: 0, count: n)
        var total = 0.0
        var split = 0
        func opaque(_ i: Int) -> Bool { bytes[i * 4 + 3] > 225 }
        for y in 3..<(n - 3) {
            var left = false, right = false, center = false
            for x in 3..<(n - 3) {
                let i = y * n + x
                guard opaque(i) else { continue }
                occupied[y] += 1
                if x < 56 { left = true }
                if x > 72 { right = true }
                if abs(x - 64) <= 2 { center = true }
                // Erode the foreground before sampling. Faint shadows, thin straps,
                // hangers, and pixels feathered with wall color should carry less weight.
                guard opaque(i - 2), opaque(i + 2), opaque(i - n * 2), opaque(i + n * 2) else { continue }
                if !isolated && (abs(x - 64) > 36 || abs(y - 64) > 40) { continue }
                let alpha = Double(bytes[i * 4 + 3])
                let c = RGB(r: min(1, Double(bytes[i * 4]) / alpha),
                            g: min(1, Double(bytes[i * 4 + 1]) / alpha),
                            b: min(1, Double(bytes[i * 4 + 2]) / alpha))
                let outside = abs(x - 64) > 36 || abs(y - 64) > 46
                var weight = outside ? 0.65 : 1.0
                if y < 12 || occupied[y] < 3 { weight *= 0.35 }
                // Suppress warm skin-like regions only with independent person
                // evidence. A tan leather bag should still register as tan.
                if person && c.hue < 43 && c.r > c.g && c.g > c.b &&
                    (0.13...0.77).contains(c.saturation) {
                    weight *= outside ? 0.07 : 0.45
                }
                let key = Int(c.r * 7.999) * 64 + Int(c.g * 7.999) * 8 + Int(c.b * 7.999)
                histogram[key].include(c, weight)
                total += weight
                pixels[i] = c
            }
            if y > 73 && left && right && !center { split += 1 }
        }

        var swatches = [Swatch]()
        for bin in histogram.filter({ $0.mass > 0 }).sorted(by: { $0.mass > $1.mass }) {
            let c = bin.color
            if let index = swatches.firstIndex(where: { related(c, $0.color) }) {
                swatches[index].include(c, bin.mass)
            } else { swatches.append(bin) }
        }
        swatches.sort { $0.mass > $1.mass }
        let silhouette = shapeGuess(occupied, aspect: aspect, split: split, isolated: isolated && !person)
        guard let main = swatches.first else {
            return FabricSample(primary: RGB(r: 0.5, g: 0.5, b: 0.5), secondary: nil, pattern: .other, shape: silhouette, uncertain: true)
        }
        let primary = main.color
        let significant = swatches.dropFirst().filter {
            $0.mass > total * 0.065 && !related(primary, $0.color) && distance(primary, $0.color) > 0.027
        }
        let secondary = significant.first?.color
        let pattern = motif(pixels, accents: significant.count)
        let uncertain = main.mass < total * 0.48 || total < 1200 || person || !isolated ||
            pattern != .solid || secondary != nil || primary.value < 0.05
        return FabricSample(primary: primary, secondary: secondary, pattern: pattern, shape: silhouette, uncertain: uncertain)
    }

    private static func shapeGuess(_ rows: [Int], aspect: Double, split: Int, isolated: Bool) -> Kind {
        guard isolated else { return .other }
        if split > 15 { return aspect < 0.74 ? .trousers : .shorts }
        let shoulders = Double(rows[20..<44].reduce(0, +))
        let hem = Double(rows[92..<116].reduce(0, +))
        if aspect > 1.65 { return .sneakers }
        if hem > shoulders * 1.35 { return aspect < 0.75 ? .dress : .skirt }
        if aspect < 0.54 { return .trousers }
        if shoulders > hem * 1.18 { return .tee }
        return .other
    }

    private static func motif(_ pixels: [RGB?], accents: Int) -> Pattern {
        // Average repeat counts across rows and columns. A single logo or seam
        // has few crossings. Plaid repeats on both axes, stripes mainly on one.
        func crossings(_ vertical: Bool) -> Double {
            var repeats = 0.0, lines = 0
            for row in 8..<120 {
                var edges = 0, valid = 0, lastEdge = -5
                for pos in 8..<120 {
                    let i = vertical ? pos * size + row : row * size + pos
                    let step = vertical ? size : 1
                    guard let a = pixels[i], let b = pixels[i - 2 * step] else { continue }
                    valid += 1
                    if pos - lastEdge >= 3 && distance(a, b) > 0.038 {
                        lastEdge = pos
                        edges += 1
                    }
                }
                if valid >= 28 {
                    repeats += Double(edges) * 100 / Double(valid)
                    lines += 1
                }
            }
            return repeats / Double(max(1, lines))
        }
        let x = crossings(false), y = crossings(true)
        let high = max(x, y), low = min(x, y)
        if high > 4 && high > 2.7 * low { return .stripes }
        if low > 4 && accents < 3 {
            // Axis-aligned checks have transitions shared across many scanlines.
            var aligned = 0
            for x in 8..<120 {
                var changes = 0, count = 0
                for y in 8..<120 {
                    let i = y * size + x
                    guard let a = pixels[i], let b = pixels[i - 2] else { continue }
                    count += 1
                    if distance(a, b) > 0.038 { changes += 1 }
                }
                if count > 30 && changes * 2 > count { aligned += 1 }
            }
            if aligned >= 4 { return .checks }
            return accents == 1 && low < 10 ? .dots : .abstract
        }
        if high > 3 || accents > 1 { return .abstract }
        if high > 0.55 && accents >= 1 { return .graphic }
        return .solid
    }
}

// Conservative backup for flat lays. Only erase pixels connected to the border,
// so white details enclosed in a red shirt survive a white backdrop.
enum FlatLay {
    struct Bounds {
        let x: Int, y: Int, width: Int, height: Int
    }

    static func removeBackground(_ bytes: inout [UInt8], width w: Int, height h: Int) -> Bounds? {
        guard w >= 48, h >= 48, bytes.count == w*h*4 else { return nil }
        var rim = [Int]()
        for x in 0..<w { rim.append(x); rim.append((h-1)*w+x) }
        for y in 1..<(h-1) { rim.append(y*w); rim.append(y*w+w-1) }
        guard rim.allSatisfy({ bytes[$0*4+3] > 247 }) else { return nil }
        func median(_ channel: Int) -> Int {
            let values = rim.map { bytes[$0*4+channel] }.sorted()
            return Int(values[values.count/2])
        }
        let r = median(0), g = median(1), b = median(2)
        func distance(_ index: Int) -> Int {
            let i = 4*index
            return max(abs(Int(bytes[i])-r), abs(Int(bytes[i+1])-g), abs(Int(bytes[i+2])-b))
        }
        guard rim.filter({ distance($0) <= 25 }).count * 100 >= rim.count * 94 else { return nil }
        var queue = [Int32]()
        queue.reserveCapacity(w*h)
        var marks = [UInt8](repeating: 0, count: w*h)
        func visit(_ i: Int) {
            guard marks[i] == 0 else { return }
            if distance(i) <= 36 {
                marks[i] = 1
                queue.append(Int32(i))
            } else { marks[i] = 2 }
        }
        for i in rim { visit(i) }
        var head = 0
        while head < queue.count {
            let i = Int(queue[head])
            head += 1
            if i % w > 0 { visit(i-1) }
            if i % w < w-1 { visit(i+1) }
            if i >= w { visit(i-w) }
            if i < w*(h-1) { visit(i+w) }
        }
        let remaining = w*h - queue.count
        guard remaining > w*h/20, remaining < w*h*9/10 else { return nil }
        var left = w, top = h, right = 0, bottom = 0, distinct = 0
        for i in marks.indices where marks[i] != 1 {
            let x = i % w, y = i / w
            left = min(left, x); right = max(right, x)
            top = min(top, y); bottom = max(bottom, y)
            if distance(i) > 65 { distinct += 1 }
        }
        let width = right-left+1, height = bottom-top+1
        guard distinct > remaining/3, remaining*4 > width*height, width > 24, height > 24,
              left > 0, top > 0, right < w-1, bottom < h-1 else { return nil }
        for index in queue {
            let i = 4*Int(index)
            bytes[i] = 0; bytes[i+1] = 0; bytes[i+2] = 0; bytes[i+3] = 0
        }
        return Bounds(x: left, y: top, width: width, height: height)
    }
}
