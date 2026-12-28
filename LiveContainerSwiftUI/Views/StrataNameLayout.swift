import CoreGraphics
import Foundation

/// Composes the home name like a title: every line as wide as the others, as large as the free part of the screen allows.
enum StrataNameLayout {
    /// One way to set the name. Sizes are for a block that is 1 point wide.
    struct Block: Equatable {
        struct Line: Equatable { let text: String; let size: Double; let height: Double }
        let lines: [Line]
        var height: Double { lines.reduce(0) { $0 + $1.height } }
    }
    struct Place: Equatable { let block: Int; let rect: CGRect }

    /// The words on one, two or three lines, each split as evenly as it goes.
    static func splits(_ text: String) -> [[String]] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        var found = [[words.joined(separator: " ")]]
        for count in 2...3 where words.count >= count {
            var best: (lines: [String], gap: Int)?
            func go(_ start: Int, _ lines: [String]) {
                if lines.count == count - 1 {
                    let all = lines + [words[start...].joined(separator: " ")], sizes = all.map(\.count)
                    let gap = (sizes.max() ?? 0) - (sizes.min() ?? 0)
                    if best.map({ gap < $0.gap }) ?? true { best = (all, gap) }
                    return
                }
                // Each line still to come needs a word.
                for end in (start + 1)..<(words.count - (count - lines.count - 2)) { go(end, lines + [words[start..<end].joined(separator: " ")]) }
            }
            go(0, [])
            if let best { found.append(best.lines) }
        }
        return found
    }
    /// `width` and `tall` are how much room a text takes at 1 point. nil when one line would shout over the others.
    static func block(_ lines: [String], tall: (String) -> Double = { _ in 1.02 }, width: (String) -> Double) -> Block? {
        let sizes = lines.map { line -> Double in let wide = width(line); return wide > 0 ? 1 / wide : 0 }
        guard let most = sizes.max(), let least = sizes.min(), least > 0, most / least <= 3 else { return nil }
        return Block(lines: zip(lines, sizes).map { Block.Line(text: $0, size: $1, height: $1 * tall($0)) })
    }

    /// The largest spot clear of `blocked`. `cover` says how much of a spot the figure in the picture hides, 0 to 1:
    /// a little gives depth, too much hides the name.
    static func place(_ blocks: [Block], in area: CGRect, blocked: [CGRect], size: Double, cover: ((CGRect) -> Double)? = nil) -> Place? {
        guard area.width > 60, area.height > 40 else { return nil }
        let widest = min(1, 0.86 * size), tallest = min(0.6, 0.34 * max(0.6, size))
        var best: (score: Double, place: Place)?
        for (index, block) in blocks.enumerated() where block.height > 0 {
            // Neither wider nor taller than it should be; long names on one line stay legible.
            let full = min(Double(area.width) * widest, Double(area.height) * tallest / block.height)
            for step in 0..<9 {
                let width = full * (1 - Double(step) * 0.085)
                let smallest = block.lines.map { $0.size * width }.min() ?? 0
                guard width >= 90, smallest >= 15 else { break }
                let box = CGSize(width: width, height: width * block.height)
                for column in 0..<7 {
                    for row in 0..<13 {
                        let x = Double(area.minX) + (Double(area.width) - width) * Double(column) / 6
                        let y = Double(area.minY) + (Double(area.height) - Double(box.height)) * Double(row) / 12
                        let rect = CGRect(origin: CGPoint(x: x, y: y), size: box)
                        guard !blocked.contains(where: { $0.intersects(rect.insetBy(dx: -8, dy: -6)) }) else { continue }
                        var score = Double(box.width * box.height).squareRoot()
                        // Centred, and rather high: that is where titles stand.
                        score *= 1 - 0.10 * abs(Double(column) - 3) / 3 - 0.10 * abs(Double(row) - 3) / 9
                        if let hidden = cover?(rect) {
                            guard hidden < 0.27 else { continue }
                            score *= hidden < 0.03 ? 0.85 : 1.12 - abs(hidden - 0.12) * 1.2
                        }
                        if score > best?.score ?? 0 { best = (score, Place(block: index, rect: rect)) }
                    }
                }
            }
        }
        return best?.place
    }

    /// How much of `rect` is covered, from a small map of `side` × `side` values over an area of `size`.
    static func covered(_ map: [Double], side: Int, size: CGSize, rect: CGRect) -> Double {
        guard side > 0, map.count >= side * side, size.width > 0, size.height > 0 else { return 0 }
        func cell(_ value: CGFloat, _ whole: CGFloat) -> Int { min(side - 1, max(0, Int(Double(value / whole) * Double(side)))) }
        let left = cell(rect.minX, size.width), right = cell(rect.maxX - 0.01, size.width), top = cell(rect.minY, size.height), bottom = cell(rect.maxY - 0.01, size.height)
        var sum = 0.0
        for y in top...max(top, bottom) { for x in left...max(left, right) { sum += map[y * side + x] } }
        return sum / Double((max(left, right) - left + 1) * (max(top, bottom) - top + 1))
    }
}
