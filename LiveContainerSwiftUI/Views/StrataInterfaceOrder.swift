import Foundation

/// The order the user gave the interfaces, their own included ("own:" and its id).
enum StrataInterfaceOrder {
    static let key = "StrataInterfaceOrder"
    static func own(_ id: String) -> String { "own:" + id }
    /// Ids that were never sorted come last, in their usual order.
    static func sorted(_ ids: [String], saved: String) -> [String] {
        let order = saved.split(separator: ",").map(String.init), known = Set(ids)
        var seen = Set<String>()
        return (order.filter { known.contains($0) } + ids).filter { seen.insert($0).inserted }
    }
    /// One place earlier or later among those `shown`; the others keep their places. nil at either end.
    static func moved(_ id: String, by step: Int, shown: [String], all: [String], saved: String) -> String? {
        guard let place = shown.firstIndex(of: id), shown.indices.contains(place + step) else { return nil }
        var order = sorted(all, saved: saved)
        guard let from = order.firstIndex(of: id) else { return nil }
        order.remove(at: from)
        guard let target = order.firstIndex(of: shown[place + step]) else { return nil }
        order.insert(id, at: step < 0 ? target : target + 1)
        return order.joined(separator: ",")
    }
}
