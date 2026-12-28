import CoreGraphics
import Foundation
typealias Layout = StrataNameLayout
precondition(Layout.splits("  ").isEmpty)
precondition(Layout.splits("Omni") == [["Omni"]])
precondition(Layout.splits("My Game Room") == [["My Game Room"], ["My Game", "Room"], ["My", "Game", "Room"]])
precondition(Layout.splits("a b c d").map(\.count) == [1, 2, 3])
for text in ["one two three four five six", "a bb"] { for lines in Layout.splits(text) { precondition(lines.joined(separator: " ") == text) } }
let width: (String) -> Double = { Double($0.count) * 0.6 }
func blocks(_ text: String) -> [Layout.Block] { Layout.splits(text).compactMap { Layout.block($0, width: width) } }
// Every line is as wide as the others.
for block in blocks("The Quiet Hall") { for line in block.lines { precondition(abs(line.size * width(line.text) - 1) < 0.0001) } }
// "I" above a long word would be enormous.
precondition(Layout.block(["I", "Remember"], width: width) == nil)
precondition(Layout.block([""], width: width) == nil)

let wide = CGRect(x: 16, y: 12, width: 820, height: 369), tall = CGRect(x: 16, y: 70, width: 361, height: 700)
let rowBelow = CGRect(x: 0, y: 210, width: 852, height: 183), header = CGRect(x: 0, y: 0, width: 852, height: 50)
for area in [wide, tall] {
    for text in ["Omni", "My Game Room", "A rather long name for a launcher"] {
        guard let free = Layout.place(blocks(text), in: area, blocked: [], size: 1) else { preconditionFailure(text) }
        precondition(area.insetBy(dx: -0.01, dy: -0.01).contains(free.rect))
        if let place = Layout.place(blocks(text), in: area, blocked: [rowBelow, header], size: 1) {
            precondition(!place.rect.intersects(rowBelow) && !place.rect.intersects(header) && area.insetBy(dx: -0.01, dy: -0.01).contains(place.rect))
        } else { precondition(area == tall || text.count > 20, text) }
    }
}
precondition(Layout.place(blocks("Omni"), in: wide, blocked: [wide], size: 1) == nil)
precondition(Layout.place(blocks("Omni"), in: .zero, blocked: [], size: 1) == nil)
// Larger when asked for.
precondition(Layout.place(blocks("Omni Room"), in: tall, blocked: [], size: 1.1)!.rect.width > Layout.place(blocks("Omni Room"), in: tall, blocked: [], size: 0.5)!.rect.width)
// A figure on the right: the name is partly behind it, never lost.
let side = 24, whole = CGSize(width: 852, height: 393)
let figure = (0..<side * side).map { $0 % side >= 14 ? 1.0 : 0 }
let cover: (CGRect) -> Double = { Layout.covered(figure, side: side, size: whole, rect: $0) }
precondition(cover(CGRect(x: 0, y: 0, width: 200, height: 100)) == 0 && cover(CGRect(x: 700, y: 0, width: 100, height: 100)) == 1)
precondition(cover(Layout.place(blocks("My Game Room"), in: wide, blocked: [], size: 1, cover: cover)!.rect) < 0.27)
precondition(Layout.place(blocks("Omni"), in: wide, blocked: [], size: 1) { _ in 1 } == nil)
print("The name finds its place.")
