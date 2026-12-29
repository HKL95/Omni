import CoreGraphics
import Foundation
let wide = CGRect(x: 59, y: 0, width: 734, height: 372), tall = CGRect(x: 0, y: 59, width: 393, height: 759)
for room in [wide, tall] {
    for size in [CGSize(width: 852, height: 393), CGSize(width: 393, height: 852), CGSize(width: 300, height: 240)] {
        for point in [CGPoint(x: -50, y: -50), CGPoint(x: 900, y: 10), CGPoint(x: 10, y: 2000), CGPoint(x: 2000, y: 2000)] {
            let place = StrataPlaces.corner(size, near: point, in: room)
            precondition(room.contains(place), "\(place)")
            precondition(abs(place.width / place.height - size.width / size.height) < 0.001)
            precondition((place.midX < room.midX) == (point.x < room.midX) && (place.midY < room.midY) == (point.y < room.midY))
        }
    }
    // The guide opens beside or under the game, and always stays whole.
    let first = StrataPlaces.panel(nil, in: room)
    precondition(room.contains(first) && first.width * first.height < room.width * room.height * 0.55)
    for saved in [[2.0, 2, 1, 1], [-3, -3, 0.01, 0.01], [0, 0, 9, 9], [.nan, 0, 1, 1], [1, 2]] { precondition(room.contains(StrataPlaces.panel(saved, in: room)), "\(saved)") }
    let again = StrataPlaces.panel(StrataPlaces.part(first, of: room), in: room)
    precondition(abs(again.minX - first.minX) < 0.01 && abs(again.height - first.height) < 0.01)
}
// The handle returns to where it was let go, and is always on screen.
let size = CGSize(width: 852, height: 393), insets = StrataPlaces.Insets(top: 0, left: 59, bottom: 21, right: 59)
for (point, edge) in [(CGPoint(x: 400, y: 20), "top"), (CGPoint(x: 15, y: 200), "left"), (CGPoint(x: 840, y: 200), "right"), (CGPoint(x: 400, y: 385), "bottom")] {
    let saved = StrataPlaces.snap(point, size: size), spot = StrataPlaces.handle(saved, size: size, insets: insets)
    precondition(spot.edge.rawValue == edge && CGRect(origin: .zero, size: size).contains(spot.center))
}
for text in ["", "nowhere:9", "top:nan", "left", "top:-4", ":::"] { precondition(CGRect(origin: .zero, size: size).contains(StrataPlaces.handle(text, size: size, insets: insets).center), text) }
// With the on-screen controller on it steps aside, along its own edge if there is room.
let middle = CGRect(x: 402, y: 6, width: 48, height: 28)
func area(_ spot: (edge: StrataPlaces.Edge, center: CGPoint)) -> CGRect {
    let upright = spot.edge == .left || spot.edge == .right, wide = upright ? StrataPlaces.reach.height : StrataPlaces.reach.width, high = upright ? StrataPlaces.reach.width : StrataPlaces.reach.height
    return CGRect(x: spot.center.x - wide / 2, y: spot.center.y - high / 2, width: wide, height: high)
}
let aside = StrataPlaces.handle("top:0.5", size: size, insets: insets, blocked: [middle])
precondition(aside.edge == .top && !area(aside).intersects(middle) && abs(aside.center.x - 426) < 100)
let bar = CGRect(x: 0, y: 0, width: 852, height: 60), other = StrataPlaces.handle("top:0.5", size: size, insets: insets, blocked: [bar])
precondition(other.edge != .top && !area(other).intersects(bar) && CGRect(origin: .zero, size: size).contains(other.center))
let nowhere = StrataPlaces.handle("top:0.5", size: size, insets: insets, blocked: [CGRect(origin: .zero, size: size)])
precondition(nowhere.edge == .top && nowhere.center == StrataPlaces.handle("top:0.5", size: size, insets: insets).center)
// A window let go at an edge.
precondition(StrataPlaces.zone(CGPoint(x: 60, y: 200), in: wide) == 0 && StrataPlaces.zone(CGPoint(x: 790, y: 200), in: wide) == 1 && StrataPlaces.zone(CGPoint(x: 400, y: 2), in: wide) == 2 && StrataPlaces.zone(CGPoint(x: 400, y: 200), in: wide) == -1)
precondition(StrataPlaces.zone(CGPoint(x: 3, y: 400), in: tall) == -1 && StrataPlaces.zone(CGPoint(x: 200, y: 815), in: tall) == 1 && StrataPlaces.zone(CGPoint(x: 200, y: 60), in: tall) == 2)
// Addresses and searches.
precondition(StrataPlaces.address("  ") == nil)
precondition(StrataPlaces.address("ign.com/wikis")?.absoluteString == "https://ign.com/wikis")
precondition(StrataPlaces.address("https://a.b/c?d=1")?.absoluteString == "https://a.b/c?d=1")
for words in ["zelda boss", "v1.2", "zelda", "3.5", "what is this."] { precondition(StrataPlaces.address(words)?.host == "duckduckgo.com", words) }
precondition(StrataPlaces.search("tom & jerry = 1")?.absoluteString == "https://duckduckgo.com/?q=tom%20%26%20jerry%20%3D%201")
precondition(StrataPlaces.search("x", videos: true)?.host == "m.youtube.com")
print("The handle, guide and corner stay on screen.")

// A window snaps only when the finger went toward the edge.
precondition(StrataPlaces.zone(CGPoint(x: 400, y: 2), in: wide, from: CGPoint(x: 400, y: 100)) == 2)
precondition(StrataPlaces.zone(CGPoint(x: 600, y: 2), in: wide, from: CGPoint(x: 300, y: 12)) == -1)
precondition(StrataPlaces.zone(CGPoint(x: 60, y: 200), in: wide, from: CGPoint(x: 200, y: 200)) == 0)
precondition(StrataPlaces.zone(CGPoint(x: 790, y: 200), in: wide, from: CGPoint(x: 785, y: 60)) == -1)
precondition(StrataPlaces.zone(CGPoint(x: 200, y: 815), in: tall, from: CGPoint(x: 200, y: 600)) == 1)
print("PASS: snapping is meant.")

// A window stays on the same spot of the glass, at the same size, when the iPhone turns.
let glass = CGSize(width: 390, height: 844), held = CGRect(x: 20, y: 100, width: 300, height: 460)
for side in [3, 4] {
    let turned = StrataPlaces.turn(held, from: 1, to: side, screen: glass)
    precondition(turned.width == held.height && turned.height == held.width, "\(turned)")
    precondition(turned.minX >= 0 && turned.minY >= 0 && turned.maxX <= 844 && turned.maxY <= 390 + 100)
    precondition(StrataPlaces.turn(turned, from: side, to: 1, screen: glass) == held)
}
// The home bar on the right: what was at the top of the glass is now on the right... and back again from either side.
precondition(StrataPlaces.turn(CGRect(x: 0, y: 0, width: 10, height: 20), from: 1, to: 3, screen: glass) == CGRect(x: 0, y: 380, width: 20, height: 10))
precondition(StrataPlaces.turn(CGRect(x: 0, y: 0, width: 10, height: 20), from: 1, to: 4, screen: glass) == CGRect(x: 824, y: 0, width: 20, height: 10))
precondition(StrataPlaces.turn(StrataPlaces.turn(held, from: 1, to: 3, screen: glass), from: 3, to: 4, screen: glass) == StrataPlaces.turn(held, from: 1, to: 4, screen: glass))
print("PASS: windows stay put when the iPhone turns.")
