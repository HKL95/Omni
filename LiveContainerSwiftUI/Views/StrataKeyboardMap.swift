import Foundation

/// Keyboard and mouse as a controller: which key or mouse button is which button of the game's controller.
/// Pure (no app types), so Tests/keyboard-map-tests compiles it alone.
enum StrataKeyboardMap {
    /// The bits of a controller state (StrataSharedA ... StrataSharedRight), as the shared pad reads them.
    enum Bit: UInt32 {
        case a = 0, b = 1, x = 2, y = 3, l1 = 4, r1 = 5, l2 = 6, r2 = 7, l3 = 8, r3 = 9, menu = 10, options = 11, up = 12, down = 13, left = 14, right = 15
        var mask: UInt32 { 1 << rawValue }
    }

    /// Key names as the app reads them from the keyboard. Arrows and WASD steer; Z X C V and J K U I press the four buttons.
    static let keys: [String: Bit] = [
        "upArrow": .up, "downArrow": .down, "leftArrow": .left, "rightArrow": .right,
        "w": .up, "s": .down, "a": .left, "d": .right,
        "z": .a, "j": .a, "x": .b, "k": .b, "c": .x, "u": .x, "v": .y, "i": .y,
        "q": .l1, "e": .r1, "tab": .l2, "r": .r2,
        "returnOrEnter": .options, "escape": .menu, "spacebar": .a,
    ]
    /// The person's own keys, as saved (key name to bit), or the usual ones when nothing was changed.
    static func map(saved: [String: Int]) -> [String: Bit] {
        guard !saved.isEmpty else { return keys }
        return saved.compactMapValues { $0 >= 0 ? Bit(rawValue: UInt32($0)) : nil }
    }
    /// Makes `key` the only key for a button.
    static func bind(_ key: String, to bit: Bit, in map: [String: Bit]) -> [String: Bit] {
        var next = map.filter { $0.value != bit }
        next[key] = bit
        return next
    }

    /// Mouse buttons: left presses A, right presses B.
    static let mouse: [String: Bit] = ["left": .a, "right": .b]

    /// The controller bits for the keys and mouse buttons held now.
    static func buttons(keys held: Set<String>, mouse buttons: Set<String>, map: [String: Bit] = keys) -> UInt32 {
        var bits: UInt32 = 0
        for name in held { if let bit = map[name] { bits |= bit.mask } }
        for name in buttons { if let bit = mouse[name] { bits |= bit.mask } }
        return bits
    }
}

/// Where the keyboard's presses go: the keyboard, the controller, or whichever is there.
enum StrataInputChoice: String, CaseIterable {
    case automatic, keyboard, controller

    /// Whether the keyboard and mouse play now. Automatic: with no controller, always; with one, whichever was used last.
    func keyboardPlays(controllerConnected: Bool, keyboardUsedLast: Bool) -> Bool {
        switch self {
        case .automatic: return !controllerConnected || keyboardUsedLast
        case .keyboard: return true
        case .controller: return false
        }
    }
}
