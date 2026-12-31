import Foundation

/// Which controller is which player. Pure, so Tests/controller-order-tests compiles it alone; the game's guest code
/// (StrataTouchPad.m) reads the same saved list and arranges its controllers the same way.
enum StrataControllerOrder {
    static let key = "StrataPlayerOrder"

    /// "DualSense#1", "DualSense#2": two of the same kind are told apart by the order they connected in.
    static func ids(_ names: [String]) -> [String] {
        var seen: [String: Int] = [:]
        return names.map { name in
            seen[name, default: 0] += 1
            return "\(name)#\(seen[name] ?? 1)"
        }
    }

    /// Gives `id` a player number. Whoever had it takes the old number of `id`, as when swapping on a Switch.
    /// nil takes the number away.
    static func assign(_ player: Int?, to id: String, in order: [String: Int]) -> [String: Int] {
        var next = order
        let old = next[id]
        if let player {
            for (other, number) in order where number == player && other != id { next[other] = old }
        }
        next[id] = player
        return next
    }
}
