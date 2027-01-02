import Foundation

/// The order games are shown in, for every interface except iOS Home, which is arranged by hand.
enum StrataLauncherSort: String, CaseIterable {
    case custom, recent, name, favorites, played, rated, added, largest, smallest
    static let key = "StrataLauncherSort"
    var title: String {
        switch self {
        case .custom: return "My order"
        case .recent: return "Recently opened"
        case .name: return "A – Z"
        case .favorites: return "Favorites first"
        case .played: return "Most played"
        case .rated: return "Highest rated"
        case .added: return "Newest added"
        case .largest: return "Largest first"
        case .smallest: return "Smallest first"
        }
    }
    struct Facts {
        var name = ""
        var opened: Date? = nil
        var added: Date? = nil
        var size: Int64? = nil
        var played: Double? = nil
        var favorite = false
        var stars: Int? = nil
    }
    /// Anything unknown goes last; equal ones keep the order they came in.
    func sorted<Item>(_ items: [Item], facts: (Item) -> Facts) -> [Item] {
        guard self != .custom else { return items }
        let rows = items.enumerated().map { (offset: $0.offset, item: $0.element, facts: facts($0.element)) }
        return rows.sorted { a, b in
            switch self {
            case .custom: break
            case .name:
                let order = a.facts.name.localizedStandardCompare(b.facts.name)
                if order != .orderedSame { return order == .orderedAscending }
            case .favorites: if a.facts.favorite != b.facts.favorite { return a.facts.favorite }
            case .recent: if let first = Self.before(a.facts.opened, b.facts.opened, by: >) { return first }
            case .played: if let first = Self.before(a.facts.played, b.facts.played, by: >) { return first }
            case .rated: if let first = Self.before(a.facts.stars, b.facts.stars, by: >) { return first }
            case .added: if let first = Self.before(a.facts.added, b.facts.added, by: >) { return first }
            case .largest: if let first = Self.before(a.facts.size, b.facts.size, by: >) { return first }
            case .smallest: if let first = Self.before(a.facts.size, b.facts.size, by: <) { return first }
            }
            return a.offset < b.offset
        }.map { $0.item }
    }
    private static func before<Value: Equatable>(_ a: Value?, _ b: Value?, by ordered: (Value, Value) -> Bool) -> Bool? {
        if a == b { return nil }
        guard let a else { return false }
        guard let b else { return true }
        return ordered(a, b)
    }
}
