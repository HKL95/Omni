import Foundation

/// Keyboard and mouse as a controller: which key or mouse button is which button of the game's controller.
/// Pure (no app types), so Tests/keyboard-map-tests compiles it alone.
enum StrataKeyboardMap {
    /// The bits of a controller state (StrataSharedA ... StrataSharedRight), as the shared pad reads them.
    enum Bit: UInt32 {
        case a = 0, b = 1, x = 2, y = 3, l1 = 4, r1 = 5, l2 = 6, r2 = 7, l3 = 8, r3 = 9, menu = 10, options = 11, up = 12, down = 13, left = 14, right = 15
        // The two sticks' ways. They aren't buttons of the state: `sticks` turns them into stick positions.
        // Omni's six macro buttons.
        case macro1 = 24, macro2 = 25, macro3 = 26, macro4 = 27, macro5 = 28, macro6 = 29
        case moveUp = 16, moveDown = 17, moveLeft = 18, moveRight = 19, lookUp = 20, lookDown = 21, lookLeft = 22, lookRight = 23
        var mask: UInt32 { 1 << rawValue }
    }

    /// Every key Omni reads, by name, with its USB number (the number iOS gives it). StrataTouchPad.m has the same table.
    static let codes: [String: Int] = {
        var codes: [String: Int] = [:]
        for (offset, letter) in "abcdefghijklmnopqrstuvwxyz".enumerated() { codes[String(letter)] = 4 + offset }
        for (offset, digit) in "1234567890".enumerated() { codes[String(digit)] = 30 + offset; codes["keypad" + String(digit)] = 89 + offset }
        let others: [(String, Int)] = [("returnOrEnter", 40), ("escape", 41), ("delete", 42), ("tab", 43), ("spacebar", 44), ("minus", 45), ("equals", 46),
            ("openBracket", 47), ("closeBracket", 48), ("backslash", 49), ("semicolon", 51), ("quote", 52), ("grave", 53), ("comma", 54), ("period", 55),
            ("slash", 56), ("capsLock", 57), ("rightArrow", 79), ("leftArrow", 80), ("downArrow", 81), ("upArrow", 82), ("keypadEnter", 88),
            ("leftControl", 224), ("leftShift", 225), ("leftOption", 226), ("leftCommand", 227), ("rightControl", 228), ("rightShift", 229),
            ("rightOption", 230), ("rightCommand", 231)]
        for (name, code) in others { codes[name] = code }
        return codes
    }()

    /// The usual keys. Arrows and WASD steer; Z X C V and J K U I press the four buttons; Return and Escape press Start (+).
    static let keys: [String: Bit] = [
        "upArrow": .up, "downArrow": .down, "leftArrow": .left, "rightArrow": .right,
        "w": .moveUp, "s": .moveDown, "a": .moveLeft, "d": .moveRight,
        "z": .a, "j": .a, "x": .b, "k": .b, "c": .x, "u": .x, "v": .y, "i": .y,
        "q": .l1, "e": .r1, "tab": .l2, "r": .r2,
        "returnOrEnter": .menu, "keypadEnter": .menu, "escape": .menu, "delete": .options, "spacebar": .a,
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

    /// One more key for a button, beside those it has.
    static func add(_ key: String, to bit: Bit, in map: [String: Bit]) -> [String: Bit] {
        var next = map
        next[key] = bit
        return next
    }
    /// A button without any key.
    static func clear(_ bit: Bit, in map: [String: Bit]) -> [String: Bit] { map.filter { $0.value != bit } }

    /// Mouse buttons: left presses A, right presses B.
    static let mouse: [String: Bit] = ["left": .a, "right": .b]

    /// The controller bits for the keys and mouse buttons held now.
    static func buttons(keys held: Set<String>, mouse buttons: Set<String>, map: [String: Bit] = keys, clicks: [String: Bit] = mouse) -> UInt32 {
        var bits: UInt32 = 0
        for name in held { if let bit = map[name] { bits |= bit.mask } }
        for name in buttons { if let bit = clicks[name] { bits |= bit.mask } }
        return bits
    }
    /// Where the held stick keys push: -1 to 1, up is negative. Two ways at once stay within the circle.
    static func sticks(_ bits: UInt32) -> (left: (x: Double, y: Double), right: (x: Double, y: Double)) {
        func way(_ first: Bit) -> (x: Double, y: Double) {
            func on(_ offset: UInt32) -> Double { bits & (1 << (first.rawValue + offset)) != 0 ? 1 : 0 }
            let x = on(3) - on(2), y = on(1) - on(0), length = max(1, (x * x + y * y).squareRoot())
            return (x / length, y / length)
        }
        return (way(.moveUp), way(.lookUp))
    }
    /// How far the stick goes for this much mouse movement in one sixtieth of a second. Games ignore the middle of a
    /// stick, so the slightest movement already starts beyond it.
    static func aim(dx: Double, dy: Double, speed: Double) -> (x: Double, y: Double) {
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 0.01 else { return (0, 0) }
        let push = min(1, 0.18 + length * speed / 22)
        // The mouse moved away from the person counts up, which on a stick is negative.
        return (dx / length * push, -dy / length * push)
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
