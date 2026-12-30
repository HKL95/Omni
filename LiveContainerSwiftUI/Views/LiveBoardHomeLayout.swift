import Foundation

/// Presentation preferences only. No executable paths or guest runtime state are changed.
struct LiveBoardHomeLayout: Codable, Equatable {
    struct Folder: Codable, Identifiable, Equatable {
        var id: String
        var name: String
        var apps: [String]
    }
    struct Widget: Codable, Identifiable, Equatable {
        enum Kind: String, Codable, CaseIterable {
            case photo, motion, clock, calendar, battery
            case interface, game, recent, favorites, tool, search
            case name, note, refresh, storage, memory
            case status, today, hub, playtime
            case surprise, saves
            case toggle, controls, vpn, renew, music
            case countdown, world, streak, pad
            case fresh, forgotten, shelf
            /// Layouts to choose from, the first being the usual one.
            var designs: [String] {
                switch self {
                case .photo, .motion: return ["Full", "Framed", "Caption"]
                case .clock: return ["Analog", "Digital", "Big"]
                case .calendar: return ["Day", "Month"]
                case .battery, .storage, .memory, .refresh: return ["Bar", "Ring", "Number"]
                case .interface: return ["Buttons", "Current"]
                case .game: return ["Poster", "Icon"]
                case .recent, .favorites: return ["Icons", "List"]
                case .name: return ["Centred", "Corner"]
                case .note: return ["Text", "Quote"]
                case .tool: return ["Card", "Icon"]
                case .search: return ["Bar"]
                case .status: return ["Rings", "Bars", "Numbers"]
                case .today: return ["Clock", "Calendar"]
                case .hub: return ["Poster", "Icons"]
                case .playtime: return ["Games", "Week"]
                case .controls: return ["Names", "Icons"]
                case .fresh, .forgotten, .shelf: return ["Icons", "List"]
                case .surprise, .saves, .toggle, .vpn, .renew, .music, .countdown, .world, .streak, .pad: return ["Card"]
                }
            }
            /// Everything that says something useful in one cell comes in the little sizes too.
            var sizes: [Size] {
                switch self {
                case .search: return [.mini, .wide, .small, .medium]
                case .surprise, .saves, .toggle, .vpn, .renew, .music, .countdown, .world, .streak, .pad: return [.mini, .wide, .upright, .small]
                case .clock, .calendar, .battery, .refresh, .storage, .memory, .game, .tool, .playtime, .photo, .motion: return Size.allCases
                default: return Size.allCases.filter { !$0.little }
                }
            }
        }
        enum Size: String, Codable, CaseIterable {
            /// The first three are as high as an icon, or two of them.
            case mini, wide, upright, small, medium, large, extraLarge
            var little: Bool { self == .mini || self == .wide || self == .upright }
            var columns: Int {
                switch self { case .mini, .upright: return 1; case .wide, .small: return 2; default: return 4 }
            }
            var rows: Int {
                switch self { case .mini, .wide: return 1; case .large: return 4; case .extraLarge: return 6; default: return 2 }
            }
            var title: String {
                switch self { case .mini: return "1 × 1"; case .wide: return "2 × 1"; case .upright: return "1 × 2"; case .small: return "2 × 2"; case .medium: return "4 × 2"; case .large: return "4 × 4"; case .extraLarge: return "4 × 6" }
            }
        }
        var id = "widget:" + UUID().uuidString
        var kind: Kind
        var size: Size = .small
        var photo: String? = nil
        enum Appearance: String, Codable, CaseIterable { case gradient, glass, clear, color, live
            var title: String {
                switch self { case .gradient: return "Dark"; case .glass: return "Glass"; case .clear: return "Clear"; case .color: return "Colour"; case .live: return "Live effect" }
            }
        }
        var appearance: Appearance = .gradient
        var design: String? = nil
        /// What it is about: a game, a tool or the user's own text.
        var option: String? = nil
        var tint: String? = nil
        var shownDesign: String { design.flatMap { kind.designs.contains($0) ? $0 : nil } ?? kind.designs[0] }
        init(kind: Kind, size: Size = .small, photo: String? = nil, appearance: Appearance = .gradient, design: String? = nil, option: String? = nil, tint: String? = nil) {
            self.kind = kind; self.size = size; self.photo = photo; self.appearance = appearance
            self.design = design; self.option = option; self.tint = tint
        }
        enum CodingKeys: String, CodingKey { case id, kind, size, photo, appearance, design, option, tint }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            kind = try c.decode(Kind.self, forKey: .kind)
            size = (try? c.decode(Size.self, forKey: .size)) ?? .small
            photo = try? c.decode(String.self, forKey: .photo)
            appearance = (try? c.decode(Appearance.self, forKey: .appearance)) ?? .gradient
            design = try? c.decode(String.self, forKey: .design)
            option = try? c.decode(String.self, forKey: .option)
            tint = try? c.decode(String.self, forKey: .tint)
        }
    }
    /// What a countdown counts to: "2027-01-01|New Year".
    struct Countdown: Equatable {
        var date: Date
        var name: String
        init(date: Date, name: String) { self.date = date; self.name = name }
        init?(_ text: String?, calendar: Calendar = .current) {
            guard let text, let cut = text.firstIndex(of: "|") else { return nil }
            let parts = text[..<cut].split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
            self.date = date; name = String(text[text.index(after: cut)...])
        }
        func text(_ calendar: Calendar = .current) -> String {
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d|", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0) + name.prefix(30)
        }
        /// Whole days from today; below zero once it has passed.
        func days(_ now: Date, _ calendar: Calendar = .current) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        }
    }
    /// One widget this version doesn't know must not take the others with it.
    private struct Lenient: Decodable {
        let widget: Widget?
        init(from decoder: Decoder) throws { widget = try? Widget(from: decoder) }
    }
    static let capacity = 24
    /// Copies of Omni share their settings but not their apps, so each one keeps its own arrangement. The first keeps the original name.
    static func storageKey(scheme: String?) -> String {
        guard let scheme = scheme?.lowercased(), !scheme.isEmpty, scheme != "livecontainer" else { return "LiveBoardHomeLayout" }
        return "LiveBoardHomeLayout." + scheme
    }
    var initialized = false
    var pages: [[String?]] = [Array(repeating: nil, count: capacity)]
    var dock: [String] = []
    var folders: [Folder] = []
    var hidden: [String] = []
    var aliases: [String: String] = [:]
    var widgets: [Widget] = []
    /// Widgets on the page left of the first one, in order. They are ordinary widgets, kept in `widgets` with the rest.
    var side: [String] = []
    /// False until that page was filled from what an earlier version showed there.
    var sideReady = false

    init() { }
    enum CodingKeys: String, CodingKey { case initialized, pages, dock, folders, hidden, aliases, widgets, side, sideReady }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        initialized = try c.decodeIfPresent(Bool.self, forKey: .initialized) ?? false
        pages = try c.decodeIfPresent([[String?]].self, forKey: .pages) ?? [Array(repeating: nil, count: Self.capacity)]
        dock = try c.decodeIfPresent([String].self, forKey: .dock) ?? []
        folders = try c.decodeIfPresent([Folder].self, forKey: .folders) ?? []
        hidden = try c.decodeIfPresent([String].self, forKey: .hidden) ?? []
        aliases = try c.decodeIfPresent([String: String].self, forKey: .aliases) ?? [:]
        widgets = ((try? c.decode([Lenient].self, forKey: .widgets)) ?? []).compactMap(\.widget)
        side = (try? c.decode([String].self, forKey: .side)) ?? []
        sideReady = (try? c.decode(Bool.self, forKey: .sideReady)) ?? false
    }
    static func decode(_ value: String) -> Self {
        (try? JSONDecoder().decode(Self.self, from: Data(value.utf8))) ?? Self()
    }
    var encoded: String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    func cells(for key: String, at slot: Int) -> Set<Int> {
        guard (0..<Self.capacity).contains(slot) else { return [] }
        guard let widget = widgets.first(where: { $0.id == key }) else { return [slot] }
        let column = slot % 4, row = slot / 4
        guard column + widget.size.columns <= 4, row + widget.size.rows <= 6 else { return [] }
        return Set((0..<widget.size.rows).flatMap { y in (0..<widget.size.columns).map { slot + y * 4 + $0 } })
    }
    func occupyingKey(page: Int, slot: Int) -> String? {
        guard pages.indices.contains(page) else { return nil }
        for (anchor, key) in pages[page].enumerated() {
            if let key, cells(for: key, at: anchor).contains(slot) { return key }
        }
        return nil
    }
    private func available(_ key: String, page: Int, slot: Int) -> Bool {
        let needed = cells(for: key, at: slot)
        return !needed.isEmpty && needed.allSatisfy { occupyingKey(page: page, slot: $0) == nil }
    }
    mutating func reconcile(_ keys: [String], favorites: [String]) {
        let known = Set(keys)
        var seen = Set<String>()
        hidden = hidden.filter { known.contains($0) && seen.insert($0).inserted }
        dock = Array(dock.filter { (known.contains($0) || $0.hasPrefix("folder:")) && seen.insert($0).inserted }.prefix(4))
        for index in folders.indices { folders[index].apps = folders[index].apps.filter { known.contains($0) && seen.insert($0).inserted } }
        folders.removeAll { $0.apps.isEmpty }
        var unique = Set<String>()
        widgets = widgets.filter { $0.id.hasPrefix("widget:") && unique.insert($0.id).inserted }
        let folderIDs = Set(folders.map { $0.id })
        dock.removeAll { $0.hasPrefix("folder:") && !folderIDs.contains($0) }
        let widgetIDs = Set(widgets.map { $0.id })
        side = side.filter { widgetIDs.contains($0) && seen.insert($0).inserted }
        let oldPages = pages.isEmpty ? [Array<String?>(repeating: nil, count: Self.capacity)] : pages
        pages = oldPages.map { _ in Array(repeating: nil, count: Self.capacity) }
        if !initialized && !keys.isEmpty {
            var selected = Set<String>()
            dock = Array(favorites.filter { known.contains($0) && selected.insert($0).inserted }.prefix(4))
            if dock.isEmpty { dock = Array(keys.prefix(4)) }
            seen.formUnion(dock)
            initialized = true
        }
        var pending: [(String, Int)] = []
        for (p, slots) in oldPages.enumerated() {
            for (slot, key) in slots.prefix(Self.capacity).enumerated() {
                guard let key, known.contains(key) || folderIDs.contains(key) || widgetIDs.contains(key), seen.insert(key).inserted else { continue }
                if available(key, page: p, slot: slot) { pages[p][slot] = key }
                else { pending.append((key, p)) }
            }
        }
        for (key, p) in pending { place(key, on: p) }
        for key in keys where !seen.contains(key) { place(key, on: max(0, pages.count - 1)) }
        for id in folders.map(\.id) + widgets.map(\.id) where !seen.contains(id) { place(id, on: 0) }
    }
    mutating func removePlacement(_ key: String) {
        for p in pages.indices { for s in pages[p].indices where pages[p][s] == key { pages[p][s] = nil } }
        dock.removeAll { $0 == key }
        side.removeAll { $0 == key }
        hidden.removeAll { $0 == key }
        for i in folders.indices { folders[i].apps.removeAll { $0 == key } }
    }
    mutating func place(_ key: String, on page: Int, slot: Int? = nil) {
        removePlacement(key)
        var p = max(0, page)
        while pages.count <= p { pages.append(Array(repeating: nil, count: Self.capacity)) }
        if let slot, (0..<Self.capacity).contains(slot) {
            let widget = widgets.first { $0.id == key }
            let column = min(slot % 4, 4 - (widget?.size.columns ?? 1))
            let row = min(slot / 4, 6 - (widget?.size.rows ?? 1))
            let anchor = row * 4 + column
            let covered = cells(for: key, at: anchor)
            var displaced: [String] = []
            for (s, other) in pages[p].enumerated() {
                if let other, !cells(for: other, at: s).isDisjoint(with: covered) { displaced.append(other) }
            }
            for other in displaced { removePlacement(other) }
            pages[p][anchor] = key
            for other in displaced { place(other, on: p) }
            return
        }
        while true {
            while pages.count <= p { pages.append(Array(repeating: nil, count: Self.capacity)) }
            if let free = (0..<Self.capacity).first(where: { available(key, page: p, slot: $0) }) {
                pages[p][free] = key; return
            }
            p += 1
        }
    }
    mutating func addWidget(_ widget: Widget, on page: Int) { widgets.append(widget); place(widget.id, on: page) }
    mutating func resizeWidget(_ id: String, to size: Widget.Size) {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return }
        widgets[index].size = size
        guard !side.contains(id) else { return }
        let page = pages.firstIndex { $0.contains(id) } ?? 0
        let slot = pages[page].firstIndex(of: id)
        place(id, on: page, slot: slot)
    }
    /// Puts a widget on the left page: before another one, or last.
    mutating func placeSide(_ id: String, before target: String? = nil) {
        guard id != target, widgets.contains(where: { $0.id == id }) else { return }
        let to = target.flatMap { side.firstIndex(of: $0) }
        removePlacement(id)
        guard let to else { side.append(id); return }
        // Dragged forwards it takes the other's place, so it can also reach the end.
        side.insert(id, at: min(to, side.count))
    }
    mutating func addSide(_ widget: Widget) { widgets.append(widget); side.append(widget.id) }
    /// Fills rows of four cells in order; a smaller widget may slip into a gap a bigger one left.
    static func flow(_ sizes: [Widget.Size]) -> (origins: [(column: Int, row: Int)], rows: Int) {
        var taken = Set<Int>(), origins: [(column: Int, row: Int)] = [], height = 0
        for size in sizes {
            var slot = 0
            while true {
                let column = slot % 4, row = slot / 4
                if column + size.columns <= 4 {
                    let cells = (0..<size.rows).flatMap { y in (0..<size.columns).map { x in (row + y) * 4 + column + x } }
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
    mutating func removeWidget(_ id: String) { removePlacement(id); widgets.removeAll { $0.id == id } }
    /// Match Home Screen removal: apps return to the library, rather than being uninstalled.
    @discardableResult mutating func removePage(at page: Int) -> [Widget] {
        guard pages.count > 1, pages.indices.contains(page) else { return [] }
        let contents = pages.remove(at: page).compactMap { $0 }
        var removed: [Widget] = []
        for key in contents {
            if let widget = widgets.first(where: { $0.id == key }) { removed.append(widget); removeWidget(key) }
            else if let folder = folders.first(where: { $0.id == key }) {
                folders.removeAll { $0.id == key }
                for app in folder.apps { hide(app) }
            } else { hide(key) }
        }
        return removed
    }
    mutating func hide(_ key: String) { removePlacement(key); hidden.append(key) }
    func shows(_ key: String) -> Bool { !hidden.contains(key) }
    /// Adds an app or folder to the dock at a position. A full dock gives its last one back to the page.
    mutating func putInDock(_ key: String, at index: Int? = nil, overflow page: Int = 0) {
        guard !key.hasPrefix("widget:") else { return }
        removePlacement(key)
        if dock.count >= 4 { place(dock[dock.count - 1], on: page) }
        dock.insert(key, at: min(max(0, index ?? dock.count), dock.count))
    }
    /// Drops an app beside another, as on the iPhone: the ones in between move along and nothing jumps elsewhere.
    mutating func insert(_ key: String, on page: Int, beside slot: Int, after: Bool) {
        guard pages.indices.contains(page), (0..<Self.capacity).contains(slot) else { place(key, on: page); return }
        guard !key.hasPrefix("widget:") else { place(key, on: page, slot: slot); return }
        let origin = pages[page].firstIndex(of: key)
        let earlier = origin.map { $0 < slot } ?? false
        var target = after ? (earlier ? slot : slot + 1) : (earlier ? slot - 1 : slot)
        removePlacement(key)
        func single(_ s: Int) -> Bool { pages[page][s].map { cells(for: $0, at: s).count == 1 } ?? false }
        if !(0..<Self.capacity).contains(target) || (occupyingKey(page: page, slot: target) != nil && !single(target)) { target = slot }
        guard occupyingKey(page: page, slot: target) != nil else { pages[page][target] = key; return }
        guard single(target) else { place(key, on: page); return }
        let free = (0..<Self.capacity).filter { occupyingKey(page: page, slot: $0) == nil }
        var gap = origin ?? free.first { $0 > target } ?? free.last
        if gap == nil, let last = (0..<Self.capacity).last(where: single), let pushed = pages[page][last] {
            pages[page][last] = nil
            if last == target { pages[page][target] = key; place(pushed, on: page + 1); return }
            place(pushed, on: page + 1); gap = last
        }
        guard let gap else { place(key, on: page); return }
        if gap > target {
            let path = (target...gap).filter { $0 == gap || single($0) }
            for index in stride(from: path.count - 1, to: 0, by: -1) { pages[page][path[index]] = pages[page][path[index - 1]] }
        } else if gap < target {
            let path = (gap...target).filter { $0 == gap || single($0) }
            for index in 0..<(path.count - 1) { pages[page][path[index]] = pages[page][path[index + 1]] }
        }
        pages[page][target] = key
    }
    /// Moves an app within its folder, before the one it was dropped on.
    mutating func reorder(_ key: String, before target: String, in folderID: String) {
        guard key != target, !key.hasPrefix("folder:"), !key.hasPrefix("widget:"), let index = folders.firstIndex(where: { $0.id == folderID }), folders[index].apps.contains(target) else { return }
        removePlacement(key)
        folders[index].apps.insert(key, at: folders[index].apps.firstIndex(of: target) ?? folders[index].apps.count)
    }
    mutating func put(_ key: String, in folderID: String) {
        guard !key.hasPrefix("folder:"), !key.hasPrefix("widget:"), folders.contains(where: { $0.id == folderID }) else { return }
        removePlacement(key)
        if let index = folders.firstIndex(where: { $0.id == folderID }) { folders[index].apps.append(key) }
    }
    /// Preserve the destination's exact page/slot when an app is dropped on another.
    @discardableResult mutating func merge(_ source: String, onto target: String) -> String? {
        guard source != target, !source.hasPrefix("folder:"), !source.hasPrefix("widget:"),
              !target.hasPrefix("folder:"), !target.hasPrefix("widget:") else { return nil }
        guard let p = pages.firstIndex(where: { $0.contains(target) }), let slot = pages[p].firstIndex(of: target) else { return nil }
        removePlacement(source); removePlacement(target)
        let id = "folder:" + UUID().uuidString
        folders.append(Folder(id: id, name: "Apps", apps: [target, source])); pages[p][slot] = id
        return id
    }
    // MARK: Several at once
    /// The chosen apps in the order they appear: page by page, then folders, then the dock.
    func ordered(_ keys: Set<String>) -> [String] {
        var all: [String] = []
        for key in pages.joined() {
            guard let key else { continue }
            if let folder = folders.first(where: { $0.id == key }) { all += folder.apps } else { all.append(key) }
        }
        for key in dock { if let folder = folders.first(where: { $0.id == key }) { all += folder.apps } else { all.append(key) } }
        return all.filter { keys.contains($0) }
    }
    /// Moves apps together to a page: into the free places from `slot` on, then before it, then on the next pages.
    mutating func gather(_ keys: [String], on page: Int, from slot: Int = 0) {
        let keys = keys.filter { !$0.hasPrefix("folder:") && !$0.hasPrefix("widget:") }
        while pages.count <= max(0, page) { pages.append(Array(repeating: nil, count: Self.capacity)) }
        for key in keys { removePlacement(key) }
        var next = slot
        for key in keys {
            if let free = (0..<Self.capacity).first(where: { $0 >= next && occupyingKey(page: page, slot: $0) == nil }) { pages[page][free] = key; next = free + 1 }
            else { place(key, on: page) }
        }
    }
    /// Adds up to four apps to the dock together; the ones they push out go back to the page.
    mutating func putInDock(_ keys: [String], at index: Int, overflow page: Int) {
        let keys = Array(keys.filter { !$0.hasPrefix("widget:") }.prefix(4))
        for key in keys { removePlacement(key) }
        while dock.count + keys.count > 4 { place(dock[dock.count - 1], on: page) }
        dock.insert(contentsOf: keys, at: min(max(0, index), dock.count))
    }
    /// Puts apps in a new folder on a page and returns it.
    @discardableResult mutating func createFolder(of keys: [String], on page: Int) -> String? {
        let keys = keys.filter { !$0.hasPrefix("folder:") && !$0.hasPrefix("widget:") }
        guard !keys.isEmpty else { return nil }
        for key in keys { removePlacement(key) }
        let id = "folder:" + UUID().uuidString
        folders.append(Folder(id: id, name: "Apps", apps: keys))
        place(id, on: page)
        return id
    }
    mutating func createFolder(name: String, app: String) {
        removePlacement(app)
        let id = "folder:" + UUID().uuidString
        folders.append(Folder(id: id, name: name, apps: [app]))
        place(id, on: 0)
    }
    mutating func dissolveFolder(_ id: String) {
        let contents = folders.first(where: { $0.id == id })?.apps ?? []
        removePlacement(id); folders.removeAll { $0.id == id }
        for key in contents { place(key, on: 0) }
    }
}
