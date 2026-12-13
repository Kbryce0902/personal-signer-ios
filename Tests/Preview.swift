import UIKit

// Only copied into a disposable simulator project by Build/smoke.sh.
@MainActor
func seedPreview(_ closet: Wardrobe, _ session: LookSession) {
    let args = ProcessInfo.processInfo.arguments
    guard args.contains("-fixture") else { return }
    let fixtures: [(Kind, RGB, String)] = [
        (.tee, RGB(r: 0.78, g: 0.15, b: 0.06), "tshirt.fill"),
        (.jeans, RGB(r: 0.15, g: 0.20, b: 0.32), "figure.walk"),
        (.sneakers, RGB(r: 0.95, g: 0.95, b: 0.95), "shoe.fill"),
        (.hat, RGB(r: 0.23, g: 0.23, b: 0.23), "hat.cap.fill"),
        (.tee, RGB(r: 0.12, g: 0.34, b: 0.35), "tshirt.fill")
    ]
    if closet.catalog.pieces.isEmpty {
        for (kind, color, symbol) in fixtures {
            let config = UIImage.SymbolConfiguration(pointSize: 144)
            let image = (UIImage(systemName: symbol, withConfiguration: config) ?? UIImage(systemName: "circle.fill")!) 
                .withTintColor(UIColor(color.color), renderingMode: .alwaysOriginal)
            let bytes = UIGraphicsImageRenderer(size: image.size).pngData { _ in image.draw(at: .zero) }
            try! closet.store(Garment(kind: kind, primary: color), png: bytes)
        }
    }
    if args.contains("-looks") { session.start() }
    if args.contains("-saved"), let look = Stylist.rank(closet.catalog.pieces).first {
        if !closet.isSaved(look) { closet.toggle(look) }
        session.tab = 2
    }
}

@MainActor
func samplePhoto(_ tint: UIColor = .systemRed) -> Data {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: CGSize(width: 800, height: 800), format: format).pngData { context in
        UIColor.white.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 800))
        let template = UIImage(systemName: "tshirt.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 400))!
        template.withTintColor(tint, renderingMode: .alwaysOriginal)
            .draw(in: CGRect(x: 90, y: 140, width: 620, height: 520))
    }
}
