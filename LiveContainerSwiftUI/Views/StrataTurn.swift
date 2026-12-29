import Foundation

/// How the screen should stand when a game leaves and Omni is back.
///
/// A game that only runs in landscape turns the screen. iOS turns it back by itself only when the iPhone is next moved,
/// so Omni has to ask. Asking also works against the orientation lock, which an app can't see, so a lock is guessed
/// from how Omni stood before the game opened.
enum StrataTurn {
    enum Side: String { case portrait, left, right }
    struct Stand: Equatable {
        /// How the screen stands.
        var screen: Side
        /// How the iPhone is held. nil when it lies flat or iOS doesn't know.
        var held: Side?
    }
    /// The side to ask for, or nil when nothing has to turn.
    static func target(now: Stand, before: Stand?, allowed: Set<Side>) -> Side? {
        // Upright although the iPhone was held sideways and Omni might turn: it is locked.
        let locked = before.map { $0.screen == .portrait && $0.held != nil && $0.held != .portrait } ?? false
        let wish = locked && allowed.contains(.portrait) ? .portrait : now.held ?? before?.screen
        if let wish, allowed.contains(wish) { return wish == now.screen ? nil : wish }
        if allowed.contains(now.screen) { return nil }
        if let before, allowed.contains(before.screen) { return before.screen }
        return [Side.portrait, .right, .left].first(where: allowed.contains)
    }
}
