import Foundation

/// The on-screen controller of one game: what is on it and where. LiveContainer/StrataTouchPad.m reads and writes the same file.
struct StrataPadLayout: Equatable {
    enum Part: String, CaseIterable {
        case leftStick, rightStick, dpad, a, b, x, y, l1, r1, l2, r2, l3, r3, menu, options
        var title: String {
            switch self {
            case .leftStick: return "Left stick"
            case .rightStick: return "Right stick"
            case .dpad: return "D-pad"
            case .l3: return "L3"
            case .r3: return "R3"
            case .menu: return "Menu"
            case .options: return "Options"
            default: return rawValue.uppercased()
            }
        }
        /// In points, before scaling. The same numbers are in StrataTouchPad.m.
        var size: (width: Double, height: Double) {
            switch self {
            case .leftStick, .rightStick, .dpad: return (124, 124)
            case .a, .b, .x, .y: return (54, 54)
            case .l1, .r1, .l2, .r2: return (68, 40)
            case .l3, .r3: return (40, 40)
            case .menu, .options: return (36, 36)
            }
        }
        /// The names a game's code uses when it reads this part.
        fileprivate var names: [String] {
            switch self {
            case .leftStick: return ["leftThumbstick"]
            case .rightStick: return ["rightThumbstick"]
            case .dpad: return ["dpad"]
            case .a: return ["buttonA"]
            case .b: return ["buttonB"]
            case .x: return ["buttonX"]
            case .y: return ["buttonY"]
            case .l1: return ["leftShoulder"]
            case .r1: return ["rightShoulder"]
            case .l2: return ["leftTrigger"]
            case .r2: return ["rightTrigger"]
            case .l3: return ["leftThumbstickButton"]
            case .r3: return ["rightThumbstickButton"]
            case .menu: return ["buttonMenu", "controllerPausedHandler", "setControllerPausedHandler:"]
            case .options: return ["buttonOptions"]
            }
        }
    }
    /// The middle of the part, as a share of the screen.
    struct Place: Equatable { var x: Double; var y: Double; var scale = 1.0; var hidden = false }
    var on = false
    /// The person moved or hid something, so detection leaves it alone from now on.
    var custom = false
    var opacity = 0.55
    var haptics = true
    var landscape: [Part: Place] = [:]
    var portrait: [Part: Place] = [:]

    // MARK: Automatic
    static func automatic(_ parts: Set<Part>) -> StrataPadLayout {
        var layout = StrataPadLayout()
        layout.arrange(parts)
        return layout
    }
    /// Puts everything back in its place, with only `parts` showing.
    mutating func arrange(_ parts: Set<Part>) {
        let wide: [Part: (Double, Double)] = [.l2: (0.10, 0.12), .l1: (0.10, 0.28), .r2: (0.90, 0.12), .r1: (0.90, 0.28), .leftStick: (0.15, 0.58), .dpad: (0.31, 0.80), .rightStick: (0.69, 0.80), .a: (0.86, 0.71), .b: (0.922, 0.57), .x: (0.798, 0.57), .y: (0.86, 0.43), .options: (0.41, 0.09), .menu: (0.59, 0.09), .l3: (0.26, 0.40), .r3: (0.70, 0.40)]
        let tall: [Part: (Double, Double)] = [.l2: (0.12, 0.465), .l1: (0.12, 0.535), .r2: (0.88, 0.465), .r1: (0.88, 0.535), .leftStick: (0.21, 0.69), .dpad: (0.21, 0.885), .rightStick: (0.78, 0.885), .a: (0.78, 0.745), .b: (0.905, 0.685), .x: (0.655, 0.685), .y: (0.78, 0.625), .options: (0.42, 0.535), .menu: (0.58, 0.535), .l3: (0.45, 0.80), .r3: (0.55, 0.88)]
        landscape = wide.reduce(into: [:]) { $0[$1.key] = Place(x: $1.value.0, y: $1.value.1, hidden: !parts.contains($1.key)) }
        portrait = tall.reduce(into: [:]) { $0[$1.key] = Place(x: $1.value.0, y: $1.value.1, hidden: !parts.contains($1.key)) }
        custom = false
    }
    func shows(_ part: Part) -> Bool { landscape[part]?.hidden == false || portrait[part]?.hidden == false }
    mutating func show(_ part: Part, _ on: Bool) { landscape[part]?.hidden = !on; portrait[part]?.hidden = !on; custom = true }

    /// What a game reads from a controller, from the names in its code. Nil when it doesn't support one.
    static func detect(_ names: Set<String>) -> Set<Part>? {
        guard names.contains("extendedGamepad") || names.contains("physicalInputProfile") else { return nil }
        var parts = Set(Part.allCases.filter { !$0.names.allSatisfy { !names.contains($0) } })
        // Read by another name, so nothing can be told: show a whole controller.
        if parts.isDisjoint(with: [.leftStick, .rightStick, .dpad]) || parts.isDisjoint(with: [.a, .b, .x, .y]) { parts = Set(Part.allCases) }
        // Engines name every part. These two are rarely used, and in the way.
        parts.subtract([.l3, .r3])
        return parts
    }

    // MARK: The file
    /// The same rule is in StrataTouchPad.m.
    static func fileName(_ key: String) -> String {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.")
        let safe = key.map { (letter: Character) -> Character in allowed.contains(letter) ? letter : "_" }
        return String(safe) + ".plist"
    }
    private static func pack(_ places: [Part: Place]) -> [String: Any] {
        places.reduce(into: [:]) { $0[$1.key.rawValue] = ["x": $1.value.x, "y": $1.value.y, "scale": $1.value.scale, "hidden": $1.value.hidden] as [String: Any] }
    }
    private static func unpack(_ value: Any?) -> [Part: Place] {
        guard let map = value as? [String: [String: Any]] else { return [:] }
        return map.reduce(into: [:]) { result, item in
            guard let part = Part(rawValue: item.key), let x = item.value["x"] as? Double, let y = item.value["y"] as? Double else { return }
            result[part] = Place(x: min(1, max(0, x)), y: min(1, max(0, y)), scale: min(2, max(0.5, item.value["scale"] as? Double ?? 1)), hidden: item.value["hidden"] as? Bool ?? false)
        }
    }
    /// `defaults` is what "Reset" inside the game goes back to.
    func data(defaults: StrataPadLayout) throws -> Data {
        let values: [String: Any] = ["on": on, "custom": custom, "opacity": opacity, "haptics": haptics, "landscape": Self.pack(landscape), "portrait": Self.pack(portrait),
                                     "defaults": ["landscape": Self.pack(defaults.landscape), "portrait": Self.pack(defaults.portrait)] as [String: Any]]
        return try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
    }
    init() {}
    init?(_ data: Data) {
        guard let values = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else { return nil }
        on = values["on"] as? Bool ?? false; custom = values["custom"] as? Bool ?? false
        opacity = min(1, max(0.15, values["opacity"] as? Double ?? 0.55)); haptics = values["haptics"] as? Bool ?? true
        landscape = Self.unpack(values["landscape"]); portrait = Self.unpack(values["portrait"])
        guard !landscape.isEmpty, !portrait.isEmpty else { return nil }
    }
}

/// The names of Objective-C methods an app's code uses, read from its files.
enum StrataMethodNames {
    static func read(_ data: Data) -> Set<String> {
        guard data.count > 32 else { return [] }
        func word(_ at: Int) -> Int? {
            guard at >= 0, at + 4 <= data.count else { return nil }
            var value = 0
            for step in 0..<4 { value |= Int(data[data.startIndex + at + step]) << (8 * step) }
            return value
        }
        func big(_ at: Int) -> Int? { word(at).map { Int(UInt32(truncatingIfNeeded: $0).byteSwapped) } }
        // Several architectures in one file: the last 64-bit ARM one will do.
        if big(0) == 0xcafebabe, let count = big(4), count < 20 {
            var start: Int?
            for index in 0..<count where big(8 + index * 20) == 0x0100000c { start = big(16 + index * 20) }
            guard let start, start > 0, start < data.count else { return [] }
            return read(data.subdata(in: data.startIndex + start ..< data.endIndex))
        }
        guard word(0) == 0xfeedfacf, let commands = word(16), commands < 4096 else { return [] }
        func name(_ at: Int) -> String {
            guard at + 16 <= data.count else { return "" }
            let first = data.startIndex + at
            return String(decoding: data[first ..< first + 16].prefix { $0 != 0 }, as: UTF8.self)
        }
        var at = 32
        for _ in 0..<commands {
            guard let kind = word(at), let size = word(at + 4), size >= 8, at + size <= data.count else { return [] }
            if kind == 0x19, let sections = word(at + 64), sections < 1024 {
                for index in 0..<sections {
                    let section = at + 72 + index * 80
                    guard name(section) == "__objc_methname", let length = word(section + 40), let offset = word(section + 48), offset > 0, offset + length <= data.count else { continue }
                    let first = data.startIndex + offset
                    let text = data[first ..< first + length]
                    return Set(text.split(separator: 0).map { String(decoding: $0, as: UTF8.self) })
                }
            }
            at += size
        }
        return []
    }
    /// The app's own program and what it brings along.
    static func inside(_ bundle: URL) -> Set<String> {
        var files: [URL] = []
        if let info = NSDictionary(contentsOf: bundle.appendingPathComponent("Info.plist")), let program = info["CFBundleExecutable"] as? String { files.append(bundle.appendingPathComponent(program)) }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        if let walk = FileManager.default.enumerator(at: bundle.appendingPathComponent("Frameworks"), includingPropertiesForKeys: Array(keys)) {
            for case let file as URL in walk where file.pathExtension.isEmpty || file.pathExtension == "dylib" {
                if files.count > 200 { break }
                if let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true, (values.fileSize ?? 0) > 4096 { files.append(file) }
            }
        }
        return files.reduce(into: []) { names, file in if let data = try? Data(contentsOf: file, options: .alwaysMapped) { names.formUnion(read(data)) } }
    }
}
