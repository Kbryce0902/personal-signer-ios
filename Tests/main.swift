import Foundation

var checks = 0
func check(_ condition: Bool, _ message: String) {
    precondition(condition, message)
    checks += 1
}

let black = RGB(r: 0.07, g: 0.07, b: 0.09)
let white = RGB(r: 0.97, g: 0.97, b: 0.97)
let sand = RGB(r: 0.80, g: 0.73, b: 0.57)
let navy = RGB(r: 0.09, g: 0.18, b: 0.31)
let red = RGB(r: 0.93, g: 0.08, b: 0.12)
let green = RGB(r: 0.07, g: 0.84, b: 0.08)
let blue = RGB(r: 0.10, g: 0.16, b: 0.94)
let mutedBlue = RGB(r: 0.47, g: 0.57, b: 0.76)
func piece(_ kind: Kind, _ primary: RGB, _ pattern: Pattern = .solid, _ accent: RGB? = nil) -> Garment {
    var item = Garment(kind: kind, primary: primary)
    item.pattern = pattern
    item.secondary = accent
    return item
}

let tee = piece(.tee, white), bright = piece(.tee, red), striped = piece(.tee, white, .stripes, red)
let floral = piece(.tee, navy, .floral, red), abstract = piece(.tee, green, .abstract, blue)
let shirt = piece(.shirt, white), sweater = piece(.sweater, sand), hoodie = piece(.hoodie, black)
let dark = piece(.jeans, navy), light = piece(.jeans, sand), vivid = piece(.jeans, green)
let checkered = piece(.jeans, navy, .checks, green), trousers = piece(.trousers, black)
let joggers = piece(.joggers, navy), shorts = piece(.shorts, black), dress = piece(.dress, mutedBlue)
let shoe = piece(.sneakers, white), blackShoe = piece(.sneakers, black), formalShoe = piece(.dressShoes, black)
let brightShoe = piece(.sneakers, blue), echoShoe = piece(.sneakers, red)
let blazer = piece(.blazer, navy), coat = piece(.coat, sand), scarf = piece(.scarf, navy), boots = piece(.boots, black)
let closet = [tee, bright, striped, floral, abstract, shirt, sweater, hoodie, dark, light, vivid, checkered,
              trousers, joggers, shorts, dress, shoe, blackShoe, formalShoe, brightShoe, echoShoe, blazer, coat, scarf, boots]
let one = Stylist.evaluate([bright, dark, shoe])
check(one.score > Stylist.evaluate([bright, vivid, shoe]).score, "Neutral foundation should beat competing saturated accents")
check(one.score > Stylist.evaluate([bright, vivid, brightShoe]).score, "Third clash should not help")
check(Stylist.evaluate([floral, dark, shoe]).score > Stylist.evaluate([floral, checkered, shoe]).score, "No dueling prints")
check(Stylist.rank([floral, checkered, shoe]).isEmpty, "Do not recommend two complex patterns")
check(Stylist.evaluate([striped, dark, echoShoe]).score > Stylist.evaluate([striped, dark, brightShoe]).score, "Match secondary print color")
check(Stylist.evaluate([tee, dark, shoe]).score > Stylist.evaluate([tee, light, shoe]).score, "Contrast")
check(Stylist.evaluate([shirt, trousers, formalShoe]).score > Stylist.evaluate([shirt, joggers, formalShoe]).score, "Dress code")
var largeTop = tee, looseJeans = dark, slimJeans = dark
largeTop.fit = .oversized
looseJeans.fit = .oversized
slimJeans.fit = .slim
check(Stylist.evaluate([largeTop, slimJeans, shoe]).score > Stylist.evaluate([largeTop, looseJeans, shoe]).score, "Balance proportions")
check(Stylist.rank([tee, dark]).isEmpty, "Missing shoes")
check(Stylist.rank([tee, shoe]).isEmpty, "Missing bottom")
check(!Stylist.rank([dress, boots]).isEmpty, "Dress route")
check(Stylist.rank([dress, boots, tee], locked: [tee.id, dress.id]).isEmpty, "Dress conflicts with separates")
check(Stylist.rank(closet, locked: [tee.id, bright.id]).isEmpty, "Two tops locked")
check(Stylist.rank(closet, locked: [UUID()]).isEmpty, "Missing lock")
check(Stylist.rank(closet, locked: [coat.id], season: .summer).isEmpty, "No winter coat in summer")
check(Stylist.rank(closet, locked: [shorts.id], occasion: .formal).isEmpty, "No shorts for formal")
check(Stylist.rank([hoodie, dark, shoe, coat, scarf], locked: [coat.id, scarf.id], season: .winter).first?.items.count == 5, "Layer and accessory locks")
check(Stylist.rank([tee, dark, shoe, coat], locked: [tee.id, dark.id, shoe.id]).first?.ids.contains(tee.id) == true, "All basics locked")
check(Stylist.rank([tee, shorts, boots], season: .winter).isEmpty, "Summer shorts")
check(Stylist.rank([tee, dark, shoe, blackShoe], limit: 1).count == 1, "Respect cap")
check(Stylist.rank(closet, limit: 0).isEmpty, "Zero limit")
let swaps = Stylist.replacements(dark, in: one, wardrobe: [dark, light, vivid, checkered, shoe, tee])
check(swaps.first?.items[1] == light, "Best swap")
check(swaps.allSatisfy { $0.items[0] == bright && $0.items[2] == shoe && $0.items[1] != dark && $0.items[1].slot == .bottom }, "Keep untouched pieces")
check(Stylist.evaluate([dark, shoe, bright]).id == one.id, "Stable vote identity")
check(Stylist.rank([bright, dark, shoe], feedback: [one.id: -1]).isEmpty, "Dismissed exact combination")
check(Stylist.evaluate([bright, dark, blackShoe], feedback: [one.id: 1]).score > Stylist.evaluate([bright, dark, blackShoe]).score, "Pair preference transfer")
check(Stylist.rank([bright, vivid, shoe]).isEmpty, "Do not force a clash when the wardrobe lacks alternatives")
let winter = Stylist.rank([shirt, trousers, formalShoe, coat], season: .winter)
check(winter.first?.ids.contains(coat.id) == true, "Prefer warmth on otherwise comparable winter looks")
let evening = Stylist.rank([shirt, trousers, formalShoe, blazer], occasion: .formal)
check(evening.first?.ids.contains(blazer.id) == true, "Prefer a structured layer for a formal look")
let complete = Stylist.rank(closet, locked: [tee.id, dark.id, shoe.id, coat.id, scarf.id])
check(complete.count == 1 && complete.first?.items.count == 5, "Complete set of locks")
let encoded = try JSONEncoder().encode(closet)
let decoded = try JSONDecoder().decode([Garment].self, from: encoded)
check(closet == decoded, "Persistence round trip")
check(Stylist.rank(closet) == Stylist.rank(decoded), "Deterministic ordering")
for occasion in Occasion.allCases {
    for season in Season.allCases {
        let looks = Stylist.rank(closet, occasion: occasion, season: season)
        check(!looks.isEmpty, "No result for \(occasion), \(season)")
        check(Set(looks.map(\.id)).count == looks.count, "Duplicate look")
        check(looks.map(\.score) == looks.map(\.score).sorted(by: >), "Descending compatibility")
        for look in looks {
            let slots = Set(look.items.map(\.slot))
            check(slots.contains(.shoes) && slots.count == look.items.count, "Shoes and unique roles")
            check(slots.contains(.onePiece) != (slots.contains(.top) && slots.contains(.bottom)), "Exactly one base route")
            check(look.items.allSatisfy { $0.seasons.contains(season) && closet.contains($0) }, "Owned pieces for the season")
            check((65...100).contains(look.score) && !look.reasons.isEmpty, "Quality threshold and explanations")
            check(look.score == Stylist.evaluate(look.items).score, "Reproduction after save")
        }
        let best = looks[0]
        print("\(occasion.rawValue), \(season.rawValue) • \(best.score) • \(best.items.map(\.title).joined(separator: ", "))")
    }
}
print("Stylist passed \(checks) checks on \(closet.count) garments.")
