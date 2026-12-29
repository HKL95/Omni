import Foundation

/// One tile in Settings › Quick Settings.
struct StrataQuickTile: Codable, Identifiable, Equatable {
    enum Size: String, Codable, CaseIterable {
        case small, medium, square, wide, large
        var columns: Int { self == .small ? 1 : self == .medium || self == .square ? 2 : 4 }
        var rows: Int { self == .square || self == .large ? 2 : 1 }
        var title: String { "\(columns) × \(rows)" }
    }
    enum Style: String, Codable, CaseIterable {
        case card, tinted, gradient, solid
        var title: String { rawValue.capitalized }
    }
    var id = UUID().uuidString
    var item: String
    var size: Size = .medium
    var style: Style = .card
    var color: String? = nil
    var design: String? = nil
}

struct StrataQuickLayout: Codable, Equatable {
    static let columns = 4
    var tiles: [StrataQuickTile]
    static let standard = StrataQuickLayout(tiles: [
        .init(item: "customize"), .init(item: "do.refresh", size: .small), .init(item: "do.update", size: .small),
        .init(item: "gauge.memory", size: .square), .init(item: "gauge.refresh", size: .square),
        .init(item: "jit", size: .small), .init(item: "framegen", size: .small), .init(item: "storage", size: .small), .init(item: "toggle.overlay", size: .small),
        .init(item: "toggle.previews", size: .small), .init(item: "toggle.sounds", size: .small), .init(item: "toggle.autorefresh", size: .small), .init(item: "toggle.windows", size: .small),
        .init(item: "return"), .init(item: "iphone")])
    static func decode(_ text: String) -> StrataQuickLayout {
        (try? JSONDecoder().decode(Self.self, from: Data(text.utf8))) ?? standard
    }
    var encoded: String { (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
    /// Fills the grid in order; a small tile may slip into a gap left by a bigger one.
    static func places(_ sizes: [StrataQuickTile.Size]) -> (origins: [(column: Int, row: Int)], rows: Int) {
        var taken: Set<Int> = [], origins: [(column: Int, row: Int)] = [], height = 0
        for size in sizes {
            var slot = 0
            while true {
                let column = slot % columns, row = slot / columns
                if column + size.columns <= columns {
                    let cells = (0..<size.rows).flatMap { y in (0..<size.columns).map { x in (row + y) * columns + column + x } }
                    if taken.isDisjoint(with: cells) {
                        taken.formUnion(cells); origins.append((column, row)); height = max(height, row + size.rows)
                        break
                    }
                }
                slot += 1
            }
        }
        return (origins, height)
    }
    mutating func move(_ id: String, to target: String) {
        guard id != target, let from = tiles.firstIndex(where: { $0.id == id }), let to = tiles.firstIndex(where: { $0.id == target }) else { return }
        tiles.insert(tiles.remove(at: from), at: to)
    }
    mutating func shift(_ id: String, by offset: Int) {
        guard let from = tiles.firstIndex(where: { $0.id == id }), tiles.indices.contains(from + offset) else { return }
        tiles.swapAt(from, from + offset)
    }
}
