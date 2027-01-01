import Foundation

/// An interface the user puts together from parts, with a layout for each way of holding the phone.
struct StrataOwnDesign: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case row, grid, picture, title, facts, play, categories, buttons, status, clock, text, panel
        case favorites, recent, week, date, battery, storage, shape, sticker
        var id: String { rawValue }
        var title: String {
            switch self {
            case .row: return "Game row"
            case .grid: return "Game grid"
            case .picture: return "Game icon"
            case .title: return "Game name"
            case .facts: return "Game details"
            case .play: return "Play button"
            case .categories: return "Categories"
            case .buttons: return "Buttons"
            case .status: return "Status"
            case .clock: return "Clock"
            case .text: return "Text"
            case .panel: return "Panel"
            case .favorites: return "Favorites"
            case .recent: return "Recently played"
            case .week: return "Playtime chart"
            case .date: return "Date"
            case .battery: return "Battery"
            case .storage: return "Storage"
            case .shape: return "Shape"
            case .sticker: return "Sticker"
            }
        }
        var symbol: String {
            switch self {
            case .row: return "rectangle.split.3x1.fill"
            case .grid: return "square.grid.3x3.fill"
            case .picture: return "app.fill"
            case .title: return "textformat"
            case .facts: return "info.circle.fill"
            case .play: return "play.fill"
            case .categories: return "tag.fill"
            case .buttons: return "circle.grid.2x1.fill"
            case .status: return "battery.100"
            case .clock: return "clock.fill"
            case .text: return "text.quote"
            case .panel: return "rectangle.fill"
            case .favorites: return "star.fill"
            case .recent: return "clock.arrow.circlepath"
            case .week: return "chart.bar.fill"
            case .date: return "calendar"
            case .battery: return "battery.75"
            case .storage: return "internaldrive.fill"
            case .shape: return "circle.square.fill"
            case .sticker: return "face.smiling.fill"
            }
        }
        var games: Bool { self == .row || self == .grid }
        /// Text and small parts can sit left, in the middle or right.
        var aligns: Bool { ![.row, .grid, .panel, .categories, .favorites, .recent, .week, .shape].contains(self) }
        /// Parts whose colour can be chosen.
        var tints: Bool { [.title, .facts, .status, .clock, .text, .week, .date, .battery, .storage, .shape, .buttons].contains(self) }
        /// Parts whose lettering can be chosen.
        var lettered: Bool { [.title, .clock, .text, .date].contains(self) }
        /// The size of a new part, in portrait and landscape.
        func size(_ wide: Bool) -> (Double, Double) {
            switch self {
            case .row: return wide ? (1, 0.36) : (1, 0.24)
            case .grid: return wide ? (0.6, 0.7) : (0.92, 0.5)
            case .picture: return wide ? (0.22, 0.46) : (0.5, 0.25)
            case .title: return wide ? (0.5, 0.14) : (0.88, 0.07)
            case .facts: return wide ? (0.6, 0.08) : (0.92, 0.04)
            case .play: return wide ? (0.24, 0.14) : (0.5, 0.07)
            case .categories: return wide ? (0.5, 0.1) : (0.92, 0.05)
            case .buttons: return wide ? (0.36, 0.13) : (0.44, 0.06)
            case .status: return wide ? (0.3, 0.08) : (0.5, 0.04)
            case .clock: return wide ? (0.3, 0.2) : (0.7, 0.1)
            case .text: return wide ? (0.4, 0.1) : (0.7, 0.05)
            case .panel: return wide ? (0.36, 0.9) : (0.92, 0.3)
            case .favorites, .recent: return wide ? (0.5, 0.2) : (0.92, 0.1)
            case .week: return wide ? (0.3, 0.26) : (0.6, 0.12)
            case .date: return wide ? (0.18, 0.24) : (0.3, 0.11)
            case .battery, .storage: return wide ? (0.16, 0.24) : (0.3, 0.11)
            case .shape: return wide ? (0.2, 0.3) : (0.4, 0.16)
            case .sticker: return wide ? (0.14, 0.24) : (0.24, 0.1)
            }
        }
    }
    enum Align: String, Codable, CaseIterable { case left, center, right
        var title: String { self == .center ? "Middle" : rawValue.capitalized }
    }
    enum Hue: String, Codable, CaseIterable { case usual, white, black, red, orange, yellow, green, blue, purple, pink }
    enum Face: String, Codable, CaseIterable { case standard, rounded, serif, mono
        var title: String { rawValue.capitalized }
    }
    enum Form: String, Codable, CaseIterable { case box, circle, pill, line
        var title: String { rawValue.capitalized }
    }
    enum Tone: String, Codable, CaseIterable { case glass, dark, light, game
        var title: String { self == .game ? "Game’s colours" : rawValue.capitalized }
    }
    /// Places and sizes are shares of the screen inside the safe area.
    struct Block: Codable, Equatable, Identifiable {
        var id = UUID().uuidString
        var kind: Kind
        var x: Double, y: Double, width: Double, height: Double
        var align = Align.left
        var tone = Tone.glass
        var columns = 4
        var text = ""
        var strength = 1.0
        var color = Hue.usual
        var face = Face.standard
        var form = Form.box
        /// Corners of a panel or box, 0 square to 1 fully round.
        var round = 0.5
        init(_ kind: Kind, _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ align: Align = .left, columns: Int = 4, tone: Tone = .glass) {
            self.kind = kind; self.x = x; self.y = y; self.width = width; self.height = height
            self.align = align; self.columns = columns; self.tone = tone
            clamp()
        }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            func read<Value: Decodable>(_ key: CodingKeys, _ usual: Value) -> Value { (try? values.decode(Value.self, forKey: key)) ?? usual }
            kind = try values.decode(Kind.self, forKey: .kind)
            id = read(.id, UUID().uuidString)
            x = read(.x, 0); y = read(.y, 0); width = read(.width, 0.4); height = read(.height, 0.1)
            align = read(.align, .left); tone = read(.tone, .glass)
            columns = read(.columns, 4); text = read(.text, ""); strength = read(.strength, 1)
            color = read(.color, .usual); face = read(.face, .standard); form = read(.form, .box); round = read(.round, 0.5)
            clamp()
        }
        mutating func clamp() {
            func limit(_ value: Double, _ low: Double, _ high: Double) -> Double { value.isFinite ? min(high, max(low, value)) : low }
            width = limit(width, 0.08, 1); height = limit(height, 0.03, 1)
            x = limit(x, 0, 1 - width); y = limit(y, 0, 1 - height)
            columns = min(10, max(1, columns)); strength = limit(strength, 0.2, 1)
            text = String(text.prefix(60))
            round = limit(round, 0, 1)
        }
        func covers(_ other: Block) -> Bool { x < other.x + other.width && other.x < x + width && y < other.y + other.height && other.y < y + height }
    }
    /// A part this version doesn't know is left out instead of losing the whole design.
    private struct Known: Decodable { let block: Block?; init(from decoder: Decoder) throws { block = try? Block(from: decoder) } }

    var id = UUID().uuidString
    var name: String
    var portrait: [Block]
    var landscape: [Block]
    init(name: String, portrait: [Block], landscape: [Block]) { self.name = name; self.portrait = portrait; self.landscape = landscape }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = (try? values.decode(String.self, forKey: .name)) ?? "My Interface"
        portrait = ((try? values.decode([Known].self, forKey: .portrait)) ?? []).compactMap(\.block)
        landscape = ((try? values.decode([Known].self, forKey: .landscape)) ?? []).compactMap(\.block)
        for wide in [true, false] { repair(wide) }
    }
    func blocks(_ wide: Bool) -> [Block] { wide ? landscape : portrait }
    mutating func set(_ blocks: [Block], _ wide: Bool) { if wide { landscape = blocks } else { portrait = blocks } }
    /// Games to pick and the buttons, which hold the Layout menu, always stay: without them there is no way on.
    mutating func repair(_ wide: Bool) {
        var list = blocks(wide)
        if !list.contains(where: { $0.kind.games }) { list.append(wide ? Block(.row, 0, 0.6, 1, 0.36) : Block(.row, 0, 0.7, 1, 0.24)) }
        if !list.contains(where: { $0.kind == .buttons }) { list.append(wide ? Block(.buttons, 0.62, 0.02, 0.36, 0.13, .right) : Block(.buttons, 0.54, 0, 0.44, 0.06, .right)) }
        set(list, wide)
    }
    func canRemove(_ id: String, _ wide: Bool) -> Bool {
        let list = blocks(wide)
        guard let block = list.first(where: { $0.id == id }) else { return false }
        if block.kind == .buttons { return list.filter { $0.kind == .buttons }.count > 1 }
        return !block.kind.games || list.filter { $0.kind.games }.count > 1
    }
    mutating func remove(_ id: String, _ wide: Bool) { if canRemove(id, wide) { set(blocks(wide).filter { $0.id != id }, wide) } }
    mutating func replace(_ block: Block, _ wide: Bool) {
        var next = block; next.clamp()
        set(blocks(wide).map { $0.id == next.id ? next : $0 }, wide)
    }
    /// A new part goes where it covers the least; a panel goes behind everything.
    mutating func add(_ kind: Kind, _ wide: Bool) -> String {
        let (width, height) = kind.size(wide), list = blocks(wide)
        var best = Block(kind, (1 - width) / 2, (1 - height) / 2, width, height, .center), least = Int.max
        for step in 0...20 {
            let next = Block(kind, (1 - width) / 2, (1 - height) * Double(step) / 20, width, height, .center)
            let count = list.filter { $0.kind != .panel && $0.covers(next) }.count
            if count < least { best = next; least = count }
        }
        if kind == .text { best.text = "Hello" }
        if kind == .sticker { best.text = "🎮" }
        if kind == .grid { best.columns = wide ? 5 : 4 }
        set(kind == .panel ? [best] + list : list + [best], wide)
        return best.id
    }
    /// Later parts are drawn over earlier ones.
    mutating func reorder(_ id: String, front: Bool, _ wide: Bool) {
        var list = blocks(wide)
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        let block = list.remove(at: index)
        list.insert(block, at: front ? list.count : 0); set(list, wide)
    }
    /// Pulls a moved or resized part to the edges and middles of the screen and of the other parts.
    static func snap(_ block: Block, to others: [Block], resizing: Bool, reach: (x: Double, y: Double)) -> (block: Block, x: Double?, y: Double?) {
        func pull(_ edges: [Double], _ lines: [Double], _ reach: Double) -> (shift: Double, line: Double)? {
            var best: (shift: Double, line: Double)?
            for line in lines { for edge in edges where abs(line - edge) < min(reach, best.map { abs($0.shift) } ?? .infinity) { best = (line - edge, line) } }
            return best
        }
        var next = block
        let across: [Double] = [0, 0.5, 1] + others.flatMap { (one: Block) -> [Double] in [one.x, one.x + one.width / 2, one.x + one.width] }
        let down: [Double] = [0, 0.5, 1] + others.flatMap { (one: Block) -> [Double] in [one.y, one.y + one.height / 2, one.y + one.height] }
        let right = block.x + block.width, bottom = block.y + block.height
        let x = pull(resizing ? [right] : [block.x, block.x + block.width / 2, right], across, reach.x)
        let y = pull(resizing ? [bottom] : [block.y, block.y + block.height / 2, bottom], down, reach.y)
        if let x { if resizing { next.width += x.shift } else { next.x += x.shift } }
        if let y { if resizing { next.height += y.shift } else { next.y += y.shift } }
        next.clamp()
        return (next, x?.line, y?.line)
    }

    // MARK: Ready-made
    static var templates: [StrataOwnDesign] { [showcase, handheld, library, calm, dashboard, magazine] }
    private static var dashboard: StrataOwnDesign {
        StrataOwnDesign(name: "Dashboard", portrait: [
            Block(.date, 0.04, 0.01, 0.28, 0.11, .center), Block(.battery, 0.36, 0.01, 0.28, 0.11, .center), Block(.storage, 0.68, 0.01, 0.28, 0.11, .center),
            Block(.week, 0.04, 0.14, 0.92, 0.13), Block(.title, 0.04, 0.29, 0.6, 0.06), Block(.play, 0.66, 0.29, 0.3, 0.06, .right),
            Block(.recent, 0.02, 0.37, 0.96, 0.11), Block(.grid, 0.02, 0.5, 0.96, 0.4, columns: 4), Block(.buttons, 0.25, 0.92, 0.5, 0.07, .center)
        ], landscape: [
            Block(.date, 0.02, 0.03, 0.12, 0.26, .center), Block(.battery, 0.15, 0.03, 0.12, 0.26, .center), Block(.storage, 0.02, 0.31, 0.12, 0.26, .center),
            Block(.week, 0.02, 0.6, 0.26, 0.24), Block(.buttons, 0.02, 0.86, 0.26, 0.12),
            Block(.title, 0.31, 0.03, 0.45, 0.13), Block(.play, 0.78, 0.03, 0.2, 0.13, .right), Block(.recent, 0.31, 0.18, 0.67, 0.2), Block(.row, 0.3, 0.42, 0.7, 0.56)
        ])
    }
    private static var magazine: StrataOwnDesign {
        StrataOwnDesign(name: "Magazine", portrait: [
            Block(.status, 0.04, 0.012, 0.5, 0.035), Block(.buttons, 0.54, 0, 0.42, 0.06, .right),
            Block(.title, 0.05, 0.08, 0.9, 0.11), Block(.facts, 0.05, 0.2, 0.9, 0.035), Block(.picture, 0.45, 0.25, 0.5, 0.25, .right),
            Block(.favorites, 0.02, 0.56, 0.96, 0.11), Block(.play, 0.05, 0.4, 0.36, 0.07), Block(.row, 0, 0.72, 1, 0.24)
        ], landscape: [
            Block(.title, 0.04, 0.06, 0.52, 0.24), Block(.facts, 0.04, 0.32, 0.52, 0.07), Block(.play, 0.04, 0.42, 0.24, 0.14),
            Block(.buttons, 0.62, 0.02, 0.36, 0.13, .right), Block(.picture, 0.64, 0.18, 0.32, 0.46, .right), Block(.row, 0, 0.68, 1, 0.31)
        ])
    }
    private static var showcase: StrataOwnDesign {
        StrataOwnDesign(name: "Showcase", portrait: [
            Block(.status, 0.04, 0.012, 0.5, 0.035), Block(.buttons, 0.54, 0, 0.42, 0.06, .right),
            Block(.picture, 0.2, 0.09, 0.6, 0.31, .center), Block(.title, 0.06, 0.42, 0.88, 0.07, .center), Block(.facts, 0.04, 0.495, 0.92, 0.035, .center),
            Block(.play, 0.25, 0.55, 0.5, 0.07, .center), Block(.categories, 0.04, 0.65, 0.92, 0.05), Block(.row, 0, 0.72, 1, 0.24)
        ], landscape: [
            Block(.status, 0.03, 0.02, 0.34, 0.07), Block(.buttons, 0.6, 0.01, 0.38, 0.13, .right),
            Block(.picture, 0.03, 0.15, 0.24, 0.45, .left), Block(.title, 0.3, 0.17, 0.66, 0.16), Block(.facts, 0.3, 0.34, 0.68, 0.07),
            Block(.play, 0.3, 0.45, 0.26, 0.14), Block(.categories, 0.03, 0.62, 0.7, 0.09), Block(.row, 0, 0.72, 1, 0.27)
        ])
    }
    private static var handheld: StrataOwnDesign {
        StrataOwnDesign(name: "Handheld", portrait: [
            Block(.status, 0.04, 0.012, 0.5, 0.035), Block(.buttons, 0.25, 0.9, 0.5, 0.07, .center),
            Block(.title, 0.05, 0.14, 0.9, 0.08), Block(.facts, 0.05, 0.225, 0.92, 0.035), Block(.row, 0, 0.29, 1, 0.36),
            Block(.categories, 0.05, 0.68, 0.92, 0.05), Block(.play, 0.25, 0.77, 0.5, 0.07, .center)
        ], landscape: [
            Block(.title, 0.03, 0.02, 0.6, 0.14), Block(.status, 0.66, 0.04, 0.31, 0.07, .right), Block(.facts, 0.03, 0.17, 0.9, 0.07),
            Block(.row, 0, 0.26, 1, 0.52), Block(.categories, 0.03, 0.85, 0.32, 0.1), Block(.buttons, 0.35, 0.83, 0.34, 0.14, .center), Block(.play, 0.72, 0.83, 0.25, 0.14, .right)
        ])
    }
    private static var library: StrataOwnDesign {
        StrataOwnDesign(name: "Library", portrait: [
            Block(.status, 0.04, 0.012, 0.5, 0.035), Block(.buttons, 0.54, 0, 0.42, 0.06, .right),
            Block(.title, 0.04, 0.07, 0.56, 0.06), Block(.play, 0.62, 0.07, 0.34, 0.06, .right), Block(.facts, 0.04, 0.135, 0.92, 0.035),
            Block(.categories, 0.04, 0.18, 0.92, 0.05), Block(.grid, 0.02, 0.24, 0.96, 0.76, columns: 3)
        ], landscape: [
            Block(.panel, 0, 0, 0.33, 1), Block(.status, 0.02, 0.03, 0.3, 0.07), Block(.picture, 0.02, 0.13, 0.29, 0.32), Block(.title, 0.02, 0.47, 0.29, 0.12),
            Block(.facts, 0.02, 0.6, 0.3, 0.07), Block(.play, 0.02, 0.69, 0.22, 0.13), Block(.buttons, 0.02, 0.85, 0.3, 0.12),
            Block(.categories, 0.36, 0.02, 0.62, 0.1), Block(.grid, 0.35, 0.13, 0.65, 0.87, columns: 5)
        ])
    }
    private static var calm: StrataOwnDesign {
        StrataOwnDesign(name: "Calm", portrait: [
            Block(.clock, 0.15, 0.05, 0.7, 0.12, .center), Block(.title, 0.06, 0.18, 0.88, 0.05, .center), Block(.grid, 0.04, 0.25, 0.92, 0.64, columns: 4), Block(.buttons, 0.2, 0.91, 0.6, 0.07, .center)
        ], landscape: [
            Block(.clock, 0.03, 0.05, 0.3, 0.24), Block(.title, 0.03, 0.42, 0.3, 0.13), Block(.facts, 0.03, 0.56, 0.3, 0.07), Block(.buttons, 0.03, 0.82, 0.32, 0.14), Block(.grid, 0.37, 0.02, 0.63, 0.98, columns: 5)
        ])
    }
}

/// Everything saved: the designs, and which one shows in portrait and in landscape.
struct StrataOwnInterfaces: Codable, Equatable {
    static let key = "StrataOwnInterfaces"
    static let most = 12
    var active = ""
    /// nil while landscape follows portrait.
    var activeWide: String?
    var designs: [StrataOwnDesign] = []
    static func decode(_ text: String) -> StrataOwnInterfaces { (try? JSONDecoder().decode(Self.self, from: Data(text.utf8))) ?? .init() }
    var encoded: String { (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
    var full: Bool { designs.count >= Self.most }
    func id(_ wide: Bool) -> String { wide ? activeWide ?? active : active }
    /// What My Interface shows. Without any design it is always the same one, so nothing flickers between two reads.
    func current(_ wide: Bool) -> StrataOwnDesign { designs.first { $0.id == id(wide) } ?? designs.first ?? .first }
    /// Only for one way of holding the phone; the other keeps what it had.
    mutating func use(_ id: String, _ wide: Bool) {
        guard designs.contains(where: { $0.id == id }) else { return }
        if wide { activeWide = id } else { activeWide = self.id(true); active = id }
    }
    /// Keeps a changed design, or adds a new one. Which one shows stays as it is.
    @discardableResult mutating func save(_ design: StrataOwnDesign) -> Bool {
        if let index = designs.firstIndex(where: { $0.id == design.id }) { designs[index] = design; return true }
        guard !full else { return false }
        designs.append(design); return true
    }
    /// A copy with a name and ids of its own, not saved yet.
    func fresh(_ design: StrataOwnDesign) -> StrataOwnDesign {
        var next = design, number = 2
        next.id = UUID().uuidString
        while designs.contains(where: { $0.name == next.name }) { next.name = design.name + " \(number)"; number += 1 }
        return next
    }
    mutating func remove(_ id: String) {
        designs.removeAll { $0.id == id }
        if active == id { active = "" }
        if activeWide == id { activeWide = nil }
    }
}

extension StrataOwnDesign {
    static var first: StrataOwnDesign {
        var first = templates[0]
        first.id = "first"
        for index in first.portrait.indices { first.portrait[index].id = "p\(index)" }
        for index in first.landscape.indices { first.landscape[index].id = "l\(index)" }
        return first
    }
    // MARK: Sharing
    static let ending = "omnilayout"
    private struct Shared: Codable { var format = "omni-interface"; var version = 1; var design: StrataOwnDesign }
    /// Only the layout and its texts: no games, pictures or settings.
    var file: Data? {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(Shared(design: self))
    }
    var fileName: String {
        let kept = String(name.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || " -_".unicodeScalars.contains($0) ? Character($0) : "-" })
        let clean = kept.trimmingCharacters(in: .whitespaces)
        return (clean.isEmpty ? "My Interface" : clean) + "." + Self.ending
    }
    /// A file from someone else: checked, shortened and given ids of its own.
    static func read(_ data: Data) -> StrataOwnDesign? {
        guard data.count < 1_000_000, let shared = try? JSONDecoder().decode(Shared.self, from: data), shared.format == "omni-interface" else { return nil }
        var next = shared.design
        let name = next.name.trimmingCharacters(in: .whitespacesAndNewlines)
        next.id = UUID().uuidString; next.name = name.isEmpty ? "My Interface" : String(name.prefix(30))
        for wide in [true, false] {
            next.set(next.blocks(wide).prefix(40).map { var block = $0; block.id = UUID().uuidString; return block }, wide)
            next.repair(wide)
        }
        return next
    }
}
