import CoreGraphics
import Foundation

/// The on-screen controller of one game: what is on it and where. LiveContainer/StrataTouchPad.m reads and writes the same file.
struct StrataPadLayout: Equatable {
    enum Part: String, CaseIterable {
        case leftStick, rightStick, dpad, a, b, x, y, l1, r1, l2, r2, l3, r3, menu, options
        /// Extra buttons that record what is played and play it again.
        case m1, m2, m3, m4, m5, m6
        static let macroButtons: [Part] = [.m1, .m2, .m3, .m4, .m5, .m6]
        var isMacro: Bool { Self.macroButtons.contains(self) }
        var title: String {
            switch self {
            case .leftStick: return "Left stick"
            case .rightStick: return "Right stick"
            case .dpad: return "D-pad"
            case .l3: return "L3"
            case .r3: return "R3"
            case .menu: return "Menu"
            case .m1, .m2, .m3, .m4, .m5, .m6: return "Macro " + rawValue.dropFirst()
            case .options: return "Options"
            default: return rawValue.uppercased()
            }
        }
        var isButton: Bool { self != .leftStick && self != .rightStick && self != .dpad }
        /// In points, before scaling. The same numbers are in StrataTouchPad.m.
        var size: (width: Double, height: Double) {
            switch self {
            case .leftStick, .rightStick, .dpad: return (124, 124)
            case .a, .b, .x, .y: return (54, 54)
            case .l1, .r1, .l2, .r2: return (68, 40)
            case .l3, .r3: return (40, 40)
            case .menu, .options: return (36, 36)
            case .m1, .m2, .m3, .m4, .m5, .m6: return (46, 46)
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
            case .m1, .m2, .m3, .m4, .m5, .m6: return []
            }
        }
    }
    /// The middle of the part, as a share of the screen.
    /// A button's outline. `auto` is the usual one: round, or a pill when it is wide.
    enum Outline: String, CaseIterable {
        case auto, circle, pill, rounded, square
        var title: String { self == .auto ? "Usual" : rawValue.capitalized }
    }
    /// How a stick is drawn.
    enum StickLook: String, CaseIterable {
        case classic, ring, knob, cross, dish
        var title: String {
            switch self {
            case .classic: return "Classic"
            case .ring: return "Ring"
            case .knob: return "Middle only"
            case .cross: return "Crosshair"
            case .dish: return "Glass dish"
            }
        }
    }
    static let colorNames = ["white", "black", "red", "orange", "yellow", "green", "blue", "purple", "pink"]
    struct Place: Equatable { var x: Double; var y: Double; var scale = 1.0; var hidden = false }
    /// Whose buttons it looks like. The game can be told the same, so that it shows them too.
    enum Style: String, CaseIterable {
        case plain, xbox, playstation, nintendo
        var title: String {
            switch self {
            case .plain: return "Standard"
            case .xbox: return "Xbox"
            case .playstation: return "PlayStation"
            case .nintendo: return "Nintendo"
            }
        }
    }
    /// How the D-pad is drawn. Its four arrows light up one by one in each.
    enum Cross: String, CaseIterable {
        case cross, round, separate
        var title: String { self == .cross ? "One cross" : self == .round ? "Round" : "Four buttons" }
    }
    /// The middle and size of one arrow as shares of the D-pad: up, down, left, right. The same numbers are in StrataTouchPad.m.
    static func arm(_ index: Int, _ cross: Cross) -> (x: Double, y: Double, side: Double) {
        let ways = [(0.0, -1.0), (0, 1), (-1, 0), (1, 0)], away = cross == .round ? 0.3 : 0.33
        return (x: 0.5 + ways[index].0 * away, y: 0.5 + ways[index].1 * away, side: cross == .separate ? 0.36 : cross == .cross ? 0.34 : 0.3)
    }
    static let arrows = ["arrowtriangle.up.fill", "arrowtriangle.down.fill", "arrowtriangle.left.fill", "arrowtriangle.right.fill"]
    enum Mode: String, CaseIterable {
        case normal, hold, turbo
        var title: String { self == .normal ? "Normal" : self == .hold ? "Stays down until the next tap" : "Turbo" }
    }
    /// What a button says: an SF Symbol after "#", or text. The same table is in StrataTouchPad.m.
    static func face(_ part: Part, _ style: Style) -> String {
        let all: [Part: String] = [.dpad: "#dpad", .menu: "#line.3.horizontal", .options: "#ellipsis"]
        let own: [Part: String]
        switch style {
        case .plain: own = [:]
        case .xbox: own = [.l1: "LB", .r1: "RB", .l2: "LT", .r2: "RT", .options: "#square.on.square"]
        case .playstation: own = [.a: "#xmark", .b: "#circle", .x: "#square", .y: "#triangle", .options: "#square.and.arrow.up"]
        case .nintendo: own = [.a: "B", .b: "A", .x: "Y", .y: "X", .l1: "L", .r1: "R", .l2: "ZL", .r2: "ZR", .menu: "#plus", .options: "#minus"]
        }
        return own[part] ?? all[part] ?? part.rawValue.uppercased()
    }
    /// Its own sign, else the style's.
    func face(_ part: Part) -> String { labels[part] ?? Self.face(part, style) }
    /// Signs to choose from; all are in iOS 15.
    static let signs = ["bolt.fill", "flame.fill", "shield.fill", "burst.fill", "scope", "target", "hand.raised.fill", "hare.fill", "tortoise.fill", "figure.walk", "arrow.up", "arrow.down", "arrow.left", "arrow.right", "arrow.clockwise", "xmark", "circle", "square", "triangle", "plus", "minus", "star.fill", "heart.fill", "crown.fill", "key.fill", "bag.fill", "map.fill", "eye.fill", "magnifyingglass", "hammer.fill", "wrench.fill", "bandage.fill", "drop.fill", "leaf.fill", "snowflake", "wind", "sun.max.fill", "moon.fill", "car.fill", "airplane", "camera.fill", "message.fill", "person.2.fill", "house.fill", "gearshape.fill", "play.fill", "pause.fill", "line.3.horizontal"]
    static func name(_ part: Part, _ style: Style) -> String {
        if style == .playstation, let own = [Part.a: "Cross", .b: "Circle", .x: "Square", .y: "Triangle"][part] { return own }
        let face = face(part, style)
        return face.hasPrefix("#") || part == .leftStick || part == .rightStick ? part.title : face
    }
    /// How it looks. Held on its side and held upright can each have their own.
    struct Look: Equatable {
        var opacity = 0.55
        var style = Style.plain
        var cross = Cross.cross
        var colors = false
        var preset: Style?
    }
    /// One step of a macro: which buttons are down (bits as in LiveContainer/StrataSharedPad.h) and for how long.
    struct Step: Equatable { var mask: UInt32; var ms: Int }
    static let macroKeys = ["A", "B", "X", "Y", "L1", "R1", "L2", "R2", "L3", "R3", "Menu", "Options", "▲", "▼", "◀", "▶"]
    static let mostSteps = 12
    /// A button's own bit in those.
    static func bit(_ part: Part) -> Int? {
        // Macro buttons have bits of their own, above the controller's.
        if let macro = Part.macroButtons.firstIndex(of: part) { return 24 + macro }
        return [Part.a, .b, .x, .y, .l1, .r1, .l2, .r2, .l3, .r3, .menu, .options].firstIndex(of: part)
    }

    var on = false
    /// A game's controller that is the same as the common one, and changes with it.
    var follows = false
    /// A button that plays these steps when pressed.
    var macros: [Part: [Step]] = [:]
    /// The look held upright, once it differs from the one on the side.
    var tall: Look?
    var style = Style.plain
    var cross = Cross.cross
    /// The user's own signs: an SF Symbol after "#", or a few letters.
    var labels: [Part: String] = [:]
    /// The standard layout it started from; "Reset" goes back to it.
    var preset: Style?
    var tell = true
    var colors = false
    /// A, B, X and Y move as one, and so do the shoulder buttons of each side.
    var linked = true
    /// Buttons that move together, as the person joined them; nil: as `linked` and `linkedShoulders` say.
    var groups: [[Part]]?
    /// L1 moves with L2, and R1 with R2. Off, each goes anywhere.
    var linkedShoulders = false
    /// Each button's own outline, width and height against the usual, see-through and colour.
    var outlines: [Part: Outline] = [:]
    var widths: [Part: Double] = [:]
    var heights: [Part: Double] = [:]
    var alphas: [Part: Double] = [:]
    var hues: [Part: String] = [:]
    var stickLooks: [Part: StickLook] = [:]
    /// The middle of a stick against the whole of it.
    var knobs: [Part: Double] = [:]
    /// Sticks whose own picture covers the whole stick, not just its middle.
    var wholePicture: Set<Part> = []
    static let stretchRange = 0.6...2.0, knobRange = 0.25...0.8

    /// Partners that can be given one look.
    static let families: [[Part]] = [[.l1, .r1], [.l2, .r2], [.l3, .r3], [.leftStick, .rightStick], [.options, .menu], [.a, .b, .x, .y], Part.macroButtons]
    static func family(_ part: Part) -> [Part]? { families.first { $0.contains(part) } }
    /// Families that look the same, by their first button's name.
    var matched: Set<String> = []
    /// Buttons whose picture is drawn mirrored.
    var flipped: Set<Part> = []
    /// Pictures of the D-pad's arrows: 0 up, 1 down, 2 left, 3 right. Only 0: it is turned for the others.
    var arms: [Int: String] = [:]
    func isMatched(_ part: Part) -> Bool { Self.family(part).map { matched.contains($0[0].rawValue) } ?? false }
    /// Gives this button's shape, size, colour and picture to its partners, if they are to look the same.
    mutating func spread(_ part: Part) {
        guard let family = Self.family(part), matched.contains(family[0].rawValue) else { return }
        for other in family where other != part {
            outlines[other] = outlines[part]; widths[other] = widths[part]; heights[other] = heights[part]; alphas[other] = alphas[part]; hues[other] = hues[part]
            stickLooks[other] = stickLooks[part]; knobs[other] = knobs[part]; pictures[other] = pictures[part]
            if wholePicture.contains(part) { wholePicture.insert(other) } else { wholePicture.remove(other) }
            if let scale = landscape[part]?.scale { landscape[other]?.scale = scale }
            if let scale = portrait[part]?.scale { portrait[other]?.scale = scale }
        }
        custom = true
    }
    /// The partner on the other side shows the picture the other way round.
    func mirrored(_ part: Part) -> Bool { Self.family(part).map { $0.count == 2 && flipped.contains($0[1]) } ?? false }
    mutating func mirror(pictureOf part: Part, _ on: Bool) {
        guard let family = Self.family(part), family.count == 2 else { return }
        if on { flipped.insert(family[1]) } else { flipped.remove(family[1]) }
        custom = true
    }

    /// In points before scaling, as this person shaped it. The same in StrataTouchPad.m.
    func size(_ part: Part) -> (width: Double, height: Double) {
        let usual = part.size
        guard part.isButton else { return usual }
        var width = usual.width * (widths[part] ?? 1), height = usual.height * (heights[part] ?? 1)
        // A circle and a square are as high as they are wide.
        if outlines[part] == .circle || outlines[part] == .square { let side = min(usual.width, usual.height) * (widths[part] ?? 1); width = side; height = side }
        return (width, height)
    }
    /// Back to the usual for one button.
    mutating func plain(_ part: Part) {
        outlines[part] = nil; widths[part] = nil; heights[part] = nil; alphas[part] = nil; hues[part] = nil; stickLooks[part] = nil; knobs[part] = nil
        wholePicture.remove(part); labels[part] = nil; flipped.remove(part); custom = true
        if part == .dpad { arms = [:] }
    }
    /// One button's shape, size and look, given to every button.
    mutating func shapeAll(like part: Part) {
        for other in Part.allCases where other.isButton && other != part {
            outlines[other] = outlines[part]; widths[other] = widths[part]; heights[other] = heights[part]; alphas[other] = alphas[part]; hues[other] = hues[part]
        }
        custom = true
    }
    /// L1/L2 and R1/R2: side by side, or one above the other, around where they are now.
    mutating func arrangeShoulders(stacked: Bool, wide: Bool, room: Room) {
        guard room.width > 0, room.height > 0 else { return }
        for (one, two, outer) in [(Part.l1, Part.l2, -1.0), (.r1, .r2, 1.0)] {
            guard let first = places(wide)[one], let second = places(wide)[two] else { continue }
            let x = (first.x + second.x) / 2, y = (first.y + second.y) / 2
            if stacked {
                let apart = (size(one).height * first.scale + size(two).height * second.scale) / 2 + 8
                change(wide, two) { $0.x = x; $0.y = y - apart / 2 / room.height }
                change(wide, one) { $0.x = x; $0.y = y + apart / 2 / room.height }
            } else {
                let apart = (size(one).width * first.scale + size(two).width * second.scale) / 2 + 8
                // The trigger stays on the outside.
                change(wide, two) { $0.x = x + outer * apart / 2 / room.width; $0.y = y }
                change(wide, one) { $0.x = x - outer * apart / 2 / room.width; $0.y = y }
            }
        }
    }
    var sense = 1.0
    var turbo = 10.0
    /// Tilting the iPhone moves the right stick: 0 off, 1 while L2 is held, 2 always.
    var gyro = 0
    var gyroSpeed = 1.0
    var gyroFlip = false
    /// What a button does instead of its own.
    var sends: [Part: Part] = [:]
    var modes: [Part: Mode] = [:]
    /// A second button it presses at the same time.
    var also: [Part: Part] = [:]
    /// A stick starts where the thumb lands beside it.
    var floating = false
    /// How far a stick moves before the game notices.
    var dead = 0.08
    /// Off: the D-pad goes only up, down, left and right.
    var diagonals = true
    /// Almost gone while nobody touches it.
    var fades = false
    /// In a tall window the game is above and the controller below it.
    var apart = true
    /// The user's own pictures, by file name.
    var pictures: [Part: String] = [:]
    /// The person moved or hid something, so detection leaves it alone from now on.
    var custom = false
    var opacity = 0.55
    var haptics = true
    var landscape: [Part: Place] = [:]
    var portrait: [Part: Place] = [:]

    // MARK: Looks for each way of holding it
    private var base: Look {
        get { Look(opacity: opacity, style: style, cross: cross, colors: colors, preset: preset) }
        set { opacity = newValue.opacity; style = newValue.style; cross = newValue.cross; colors = newValue.colors; preset = newValue.preset }
    }
    func look(_ wide: Bool) -> Look { wide ? base : tall ?? base }
    /// Changes one orientation's look and leaves the other as it is.
    mutating func editLook(wide: Bool, _ work: (inout Look) -> Void) {
        var upright = tall ?? base
        if wide { var side = base; work(&side); base = side } else { work(&upright) }
        tall = upright == base ? nil : upright
        custom = true
    }
    /// As it is drawn held this way.
    func oriented(_ wide: Bool) -> StrataPadLayout {
        var layout = self
        layout.base = look(wide)
        return layout
    }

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
        // Macro buttons stay away until added, and stay once they are.
        let added = Part.macroButtons.filter { shows($0) }
        landscape = wide.reduce(into: [:]) { $0[$1.key] = Place(x: $1.value.0, y: $1.value.1, hidden: !parts.contains($1.key)) }
        portrait = tall.reduce(into: [:]) { $0[$1.key] = Place(x: $1.value.0, y: $1.value.1, hidden: !parts.contains($1.key)) }
        addMacroPlaces()
        for part in added { show(part, true) }
        custom = false
    }
    private mutating func addMacroPlaces() {
        for (index, part) in Part.macroButtons.enumerated() {
            let x = 0.32 + Double(index) * 0.072
            if landscape[part] == nil { landscape[part] = Place(x: x, y: 0.24, hidden: true) }
            if portrait[part] == nil { portrait[part] = Place(x: 0.15 + Double(index) * 0.14, y: 0.415, hidden: true) }
        }
    }

    // MARK: Standard layouts
    /// The screen in points with what covers it: the rounded corners, the camera and the home bar.
    struct Screen: Equatable { var width: Double; var height: Double; var left = 0.0; var right = 0.0; var top = 0.0; var bottom = 0.0 }
    /// Both ways to hold this iPhone, from its upright one. On its side the camera is left or right, so both are kept clear.
    static func screens(_ upright: Screen) -> (wide: Screen, tall: Screen) {
        let camera = upright.top > 24 ? upright.top : 0
        return (wide: Screen(width: upright.height, height: upright.width, left: camera, right: camera, bottom: upright.bottom > 0 ? 21 : 0), tall: upright)
    }
    static func standard(_ style: Style, _ parts: Set<Part>, _ screen: Screen) -> StrataPadLayout {
        var layout = automatic(parts)
        layout.apply(style, on: screen)
        return layout
    }
    /// What "Reset" goes back to.
    func fresh(_ parts: Set<Part>, _ screen: Screen) -> StrataPadLayout { preset.map { Self.standard($0, parts, screen) } ?? .automatic(parts) }
    /// The places of a real controller, sized for this screen. Buttons that were hidden stay hidden.
    /// `wide` nil: both ways of holding it.
    mutating func apply(_ style: Style, on upright: Screen, wide: Bool? = nil) {
        let screens = Self.screens(upright)
        let change = { (look: inout Look) in look.style = style; look.preset = style; look.cross = style == .playstation ? .separate : style == .xbox ? .round : .cross }
        if let wide { editLook(wide: wide, change) } else { var look = base; change(&look); base = look; tall = nil }
        custom = true
        labels = [:]
        if wide != false { put(style, screens.wide, wide: true) }
        if wide != true { put(style, screens.tall, wide: false) }
    }
    private mutating func put(_ style: Style, _ screen: Screen, wide: Bool) {
        let width = screen.width, height = screen.height
        guard width > 0, height > 0 else { return }
        let size = min(1.3, max(0.8, min(width, height) / 390)), left = max(8, screen.left + 4), right = width - max(8, screen.right + 4)
        // The thumbs rest on two clusters at each side: one high at the edge, one low and further in.
        let half = 72 * size
        let low = height - screen.bottom - 6 - 62 * size
        let high = low - (wide ? 150 : 140) * size
        let far = wide ? 98 * size : max(0, min(98 * size, width / 2 - 66 * size - left - half))
        let shoulders = max(screen.top + 8 + 20 * size, high - half - 30 * size)
        var spots: [Part: (Double, Double)] = [.l2: (left + 34 * size, shoulders), .l1: (left + 110 * size, shoulders), .r2: (right - 34 * size, shoulders), .r1: (right - 110 * size, shoulders)]
        // PlayStation has its D-pad high and both sticks low; Xbox and Switch have the left stick high.
        let sony = style == .playstation
        spots[sony ? .dpad : .leftStick] = (left + half, high)
        spots[sony ? .leftStick : .dpad] = (left + half + far, low)
        spots[.rightStick] = (right - half - far, low)
        let reach = 54 * size * 0.84
        spots[.a] = (right - half, high + reach); spots[.b] = (right - half + reach, high); spots[.x] = (right - half - reach, high); spots[.y] = (right - half, high - reach)
        if wide {
            let apart = (sony ? 78 : 58) * size
            spots[.options] = (width / 2 - apart, 8 + 18 * size); spots[.menu] = (width / 2 + apart, 8 + 18 * size)
            spots[.l3] = (left + half + far + 86 * size, low + 40 * size); spots[.r3] = (right - half - far - 86 * size, low + 40 * size)
        } else {
            spots[.options] = (width / 2 - 22 * size, high - 60 * size); spots[.menu] = (width / 2 + 22 * size, high - 60 * size)
            spots[.l3] = (left + 20 * size, low + 40 * size); spots[.r3] = (right - 20 * size, low + 40 * size)
        }
        for (part, spot) in spots { change(wide, part) { $0.x = spot.0 / width; $0.y = spot.1 / height; $0.scale = size } }
    }

    /// One orientation only.
    mutating func reset(wide: Bool, _ parts: Set<Part>, _ screen: Screen) {
        let fresh = fresh(parts, screen)
        if wide { landscape = fresh.landscape } else { portrait = fresh.portrait }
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
        parts.subtract([.l3, .r3] + Part.macroButtons)
        return parts
    }

    // MARK: Arranging
    static let faces: [Part] = [.a, .b, .x, .y]
    private static let groups: [[Part]] = [faces, [.l1, .l2], [.r1, .r2]]
    private static let twins: [(Part, Part)] = [(.l1, .r1), (.l2, .r2), (.l3, .r3), (.options, .menu), (.leftStick, .rightStick)]
    typealias Room = (width: Double, height: Double)
    var teams: [[Part]] { groups ?? ((linked ? [Self.faces] : []) + (linkedShoulders ? [[.l1, .l2], [.r1, .r2]] : [])) }
    func mates(_ part: Part) -> [Part] { teams.first { $0.contains(part) } ?? [part] }
    /// Both buttons, and whatever already moves with either, move together from now.
    mutating func join(_ one: Part, _ two: Part) {
        let both = Set(mates(one) + mates(two))
        groups = teams.filter { Set($0).isDisjoint(with: both) } + [Part.allCases.filter { both.contains($0) }]
        custom = true
    }
    /// One button goes its own way.
    mutating func leave(_ part: Part) {
        groups = teams.map { $0.filter { $0 != part } }.filter { $0.count > 1 }
        custom = true
    }
    /// The button this one was dropped against, if they don't already move together.
    func touching(_ part: Part, wide: Bool, room: Room) -> Part? {
        guard let place = places(wide)[part] else { return nil }
        let mine = size(part), team = mates(part)
        var best: (part: Part, gap: Double)?
        for (other, there) in places(wide) where !team.contains(other) && !there.hidden {
            let dx = abs(place.x - there.x) * room.width - (mine.width * place.scale + size(other).width * there.scale) / 2
            let dy = abs(place.y - there.y) * room.height - (mine.height * place.scale + size(other).height * there.scale) / 2
            let gap = max(dx, dy)
            if gap < 12, best.map({ gap < $0.gap }) ?? true { best = (other, gap) }
        }
        return best?.part
    }
    static func twin(_ part: Part) -> Part? { twins.first { $0.0 == part }?.1 ?? twins.first { $0.1 == part }?.0 }
    /// What the controller covers on a screen of this size, with its own "…" button. StrataTouchPad.m keeps parts clear of the edges in the same way.
    func covered(width: Double, height: Double, top: Double, left: Double, right: Double, bottom: Double) -> [CGRect] {
        guard on, width > 1, height > 1 else { return [] }
        let parts = places(width > height).compactMap { part, place -> CGRect? in
            guard !place.hidden else { return nil }
            let scale = min(2, max(0.5, place.scale)), wide = size(part).width * scale, high = size(part).height * scale
            let x = min(max(place.x * width, max(4, left * 0.6) + wide / 2), width - max(4, right * 0.6) - wide / 2)
            let y = min(max(place.y * height, 4 + high / 2), height - max(4, bottom * 0.5) - high / 2)
            return CGRect(x: x - wide / 2, y: y - high / 2, width: wide, height: high)
        }
        return parts + [CGRect(x: width / 2 - 24, y: max(6, top), width: 48, height: 28)]
    }
    func places(_ wide: Bool) -> [Part: Place] { wide ? landscape : portrait }
    mutating func change(_ wide: Bool, _ part: Part, _ work: (inout Place) -> Void) {
        guard var place = places(wide)[part] else { return }
        work(&place)
        place.x = min(1, max(0, place.x)); place.y = min(1, max(0, place.y)); place.scale = min(2, max(0.5, place.scale))
        if wide { landscape[part] = place } else { portrait[part] = place }
        custom = true
    }
    /// The nearest line another button or the middle of the screen makes; x also looks for the mirror image.
    func snap(_ part: Part, x: Double, y: Double, wide: Bool, room: Room, near: Double = 7) -> (x: Double?, y: Double?) {
        let mates = mates(part)
        var xs = [0.5], ys = [0.5]
        for (other, place) in places(wide) where !mates.contains(other) && !place.hidden {
            xs += [place.x, 1 - place.x]; ys.append(place.y)
            // Edge to edge with a neighbour, so rows and stacks make themselves.
            guard let mine = places(wide)[part] else { continue }
            let across = (size(part).width * mine.scale + size(other).width * place.scale) / 2 + 6, down = (size(part).height * mine.scale + size(other).height * place.scale) / 2 + 6
            if abs(y - place.y) * room.height < down - 6 { xs += [place.x - across / room.width, place.x + across / room.width] }
            if abs(x - place.x) * room.width < across - 6 { ys += [place.y - down / room.height, place.y + down / room.height] }
        }
        func nearest(_ all: [Double], _ value: Double, _ length: Double) -> Double? {
            guard let best = all.min(by: { abs($0 - value) < abs($1 - value) }), abs(best - value) * length < near else { return nil }
            return best
        }
        return (x: nearest(xs, x, room.width), y: nearest(ys, y, room.height))
    }
    /// Moves a part, with its group, which stops at the edge as a whole.
    mutating func move(_ part: Part, x: Double, y: Double, wide: Bool, room: Room) {
        guard let from = places(wide)[part], room.width > 0, room.height > 0 else { return }
        var dx = x - from.x, dy = y - from.y
        let mates = mates(part)
        for mate in mates {
            guard let place = places(wide)[mate], !place.hidden || mate == part else { continue }
            let halfX = size(mate).width * place.scale / 2 / room.width, halfY = size(mate).height * place.scale / 2 / room.height
            dx = min(max(dx, halfX - place.x), 1 - halfX - place.x); dy = min(max(dy, halfY - place.y), 1 - halfY - place.y)
        }
        for mate in mates { change(wide, mate) { $0.x += dx; $0.y += dy } }
    }
    /// A group grows from its middle, so its shape stays.
    mutating func resize(_ part: Part, to scale: Double, wide: Bool) {
        let all = places(wide), mates = mates(part).filter { all[$0] != nil }
        guard let old = all[part]?.scale, !mates.isEmpty else { return }
        let factor = min(2, max(0.5, scale)) / old, count = Double(mates.count)
        let x = mates.reduce(0) { $0 + all[$1]!.x } / count, y = mates.reduce(0) { $0 + all[$1]!.y } / count
        for mate in mates {
            change(wide, mate) { place in
                let before = place.scale
                place.scale = min(2, max(0.5, before * factor))
                place.x = x + (place.x - x) * place.scale / before; place.y = y + (place.y - y) * place.scale / before
            }
        }
    }
    /// A, B, X and Y in an even diamond of one size, around where they are now.
    mutating func align(wide: Bool, room: Room) {
        let all = Self.faces.compactMap { places(wide)[$0] }
        guard all.count == 4, room.width > 0, room.height > 0 else { return }
        let scale = all.reduce(0) { $0 + $1.scale } / 4, reach = 54 * scale * 0.84, edge = reach + 27 * scale
        let x = min(max(all.reduce(0) { $0 + $1.x } / 4 * room.width, edge), room.width - edge), y = min(max(all.reduce(0) { $0 + $1.y } / 4 * room.height, edge), room.height - edge)
        for (part, wayX, wayY) in [(Part.a, 0.0, 1.0), (.b, 1, 0), (.x, -1, 0), (.y, 0, -1)] {
            change(wide, part) { $0.x = (x + reach * wayX) / room.width; $0.y = (y + reach * wayY) / room.height; $0.scale = scale }
        }
    }
    /// Puts the same button of the other side opposite this one, at the same size.
    mutating func mirror(_ part: Part, wide: Bool) {
        guard let twin = Self.twin(part), let place = places(wide)[part] else { return }
        change(wide, twin) { $0.x = 1 - place.x; $0.y = place.y; $0.scale = place.scale }
    }
    /// Buttons that lie on each other; round ones may come close at their corners.
    func overlaps(wide: Bool, room: Room) -> Set<Part> {
        let all = places(wide).filter { !$0.value.hidden }.map { (part: $0.key, x: $0.value.x * room.width, y: $0.value.y * room.height, w: size($0.key).width * $0.value.scale, h: size($0.key).height * $0.value.scale) }
        var result: Set<Part> = []
        for (index, one) in all.enumerated() {
            for two in all.dropFirst(index + 1) {
                let dx = abs(one.x - two.x), dy = abs(one.y - two.y), wide = (one.w + two.w) / 2 - 8, high = (one.h + two.h) / 2 - 8
                let bothRound = one.w == one.h && two.w == two.h
                let hit: Bool = bothRound ? (dx * dx + dy * dy).squareRoot() < wide : (dx < wide && dy < high)
                if hit { result.formUnion([one.part, two.part]) }
            }
        }
        return result
    }
    /// What was changed about a button's work, in a few words.
    func job(_ part: Part) -> String? {
        if let steps = macros[part], !steps.isEmpty { return "Macro: \(steps.count) steps" }
        var words: [String] = []
        if let other = sends[part] { words.append("Works as " + Self.name(other, style)) }
        if let other = also[part] { words.append("with " + Self.name(other, style)) }
        if let mode = modes[part], mode != .normal { words.append(mode == .turbo ? "Turbo" : "Stays down") }
        return words.isEmpty ? nil : words.joined(separator: " · ")
    }
    /// Another layout for this game. Its pictures stay, since they are this game's own files.
    mutating func take(_ other: StrataPadLayout) {
        let kept = (on, pictures)
        self = other
        (on, pictures) = kept
        follows = false
        custom = true
    }
    /// Alike in everything a person can set.
    func same(as other: StrataPadLayout) -> Bool {
        var one = self, two = other
        one.on = false; two.on = false; one.follows = false; two.follows = false; one.custom = false; two.custom = false
        return one == two
    }
    /// Places and look of one way of holding it, taken over by the other.
    mutating func copy(fromWide wide: Bool) {
        let look = look(wide)
        if wide { portrait = landscape } else { landscape = portrait }
        editLook(wide: !wide) { $0 = look }
    }
    /// Both sides of the screen exchanged, for the other hand.
    mutating func flip(wide: Bool) { for part in Part.allCases { change(wide, part) { $0.x = 1 - $0.x } } }
    static func isNX2Apple(_ names: Set<String>) -> Bool { names.contains("padsChanged:") && names.contains("updateControlsVisibility") }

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
        var values: [String: Any] = ["on": on, "custom": custom, "opacity": opacity, "haptics": haptics, "style": style.rawValue, "tell": tell, "colors": colors, "linked": linked, "sense": sense, "turbo": turbo, "cross": cross.rawValue, "floating": floating, "dead": dead, "diagonals": diagonals, "fades": fades, "apart": apart, "linkedShoulders": linkedShoulders, "gyro": gyro, "gyroSpeed": gyroSpeed, "gyroFlip": gyroFlip]
        if let preset { values["preset"] = preset.rawValue }
        values["follows"] = follows
        values["macros"] = Dictionary(uniqueKeysWithValues: macros.filter { !$0.value.isEmpty }.map { item in (item.key.rawValue, item.value.map { ["b": Int($0.mask), "t": $0.ms] }) })
        if let tall {
            var look: [String: Any] = ["opacity": tall.opacity, "style": tall.style.rawValue, "cross": tall.cross.rawValue, "colors": tall.colors]
            if let preset = tall.preset { look["preset"] = preset.rawValue }
            values["tall"] = look
        }
        func named<Value>(_ map: [Part: Value]) -> [String: Value] { Dictionary(uniqueKeysWithValues: map.map { ($0.key.rawValue, $0.value) }) }
        values["outlines"] = named(outlines.mapValues(\.rawValue)); values["widths"] = named(widths); values["heights"] = named(heights)
        values["alphas"] = named(alphas); values["hues"] = named(hues); values["sticks"] = named(stickLooks.mapValues(\.rawValue)); values["knobs"] = named(knobs)
        values["wholePicture"] = wholePicture.map(\.rawValue).sorted()
        if let groups { values["groups"] = groups.map { $0.map(\.rawValue) } }
        values["matched"] = matched.sorted(); values["flipped"] = flipped.map(\.rawValue).sorted()
        values["arms"] = Dictionary(uniqueKeysWithValues: arms.map { (String($0.key), $0.value) })
        values["labels"] = Dictionary(uniqueKeysWithValues: labels.map { ($0.key.rawValue, $0.value) })
        values["sends"] = Dictionary(uniqueKeysWithValues: sends.map { ($0.key.rawValue, $0.value.rawValue) })
        values["also"] = Dictionary(uniqueKeysWithValues: also.map { ($0.key.rawValue, $0.value.rawValue) })
        values["modes"] = Dictionary(uniqueKeysWithValues: modes.map { ($0.key.rawValue, $0.value.rawValue) })
        values["pictures"] = Dictionary(uniqueKeysWithValues: pictures.map { ($0.key.rawValue, $0.value) })
        let places: [String: Any] = [ "landscape": Self.pack(landscape), "portrait": Self.pack(portrait),
                                     "defaults": ["landscape": Self.pack(defaults.landscape), "portrait": Self.pack(defaults.portrait)] as [String: Any]]
        values.merge(places) { $1 }
        return try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
    }
    init() {}
    init?(_ data: Data) {
        guard let values = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else { return nil }
        on = values["on"] as? Bool ?? false; custom = values["custom"] as? Bool ?? false
        opacity = min(1, max(0.15, values["opacity"] as? Double ?? 0.55)); haptics = values["haptics"] as? Bool ?? true
        style = (values["style"] as? String).flatMap { Style(rawValue: $0) } ?? .plain
        tell = values["tell"] as? Bool ?? true; colors = values["colors"] as? Bool ?? false; linked = values["linked"] as? Bool ?? true
        sense = min(2, max(0.5, values["sense"] as? Double ?? 1)); turbo = min(30, max(2, values["turbo"] as? Double ?? 10))
        cross = (values["cross"] as? String).flatMap { Cross(rawValue: $0) } ?? .cross
        preset = (values["preset"] as? String).flatMap { Style(rawValue: $0) }
        follows = values["follows"] as? Bool ?? false
        for (name, list) in values["macros"] as? [String: [[String: Int]]] ?? [:] {
            guard let part = Part(rawValue: name), part.isButton else { continue }
            let steps = list.prefix(Self.mostSteps).compactMap { step -> Step? in
                guard let mask = step["b"], let ms = step["t"] else { return nil }
                return Step(mask: UInt32(truncatingIfNeeded: mask) & 0xffff, ms: min(2000, max(30, ms)))
            }
            if !steps.isEmpty { macros[part] = steps }
        }
        if let look = values["tall"] as? [String: Any] {
            tall = Look(opacity: min(1, max(0.15, look["opacity"] as? Double ?? opacity)), style: (look["style"] as? String).flatMap { Style(rawValue: $0) } ?? style,
                        cross: (look["cross"] as? String).flatMap { Cross(rawValue: $0) } ?? cross, colors: look["colors"] as? Bool ?? colors,
                        preset: (look["preset"] as? String).flatMap { Style(rawValue: $0) })
        }
        for (name, value) in values["labels"] as? [String: String] ?? [:] { if let part = Part(rawValue: name), !value.isEmpty { labels[part] = String(value.prefix(40)) } }
        for (name, value) in values["sends"] as? [String: String] ?? [:] { if let part = Part(rawValue: name), let other = Part(rawValue: value) { sends[part] = other } }
        for (name, value) in values["also"] as? [String: String] ?? [:] { if let part = Part(rawValue: name), let other = Part(rawValue: value), other.isButton { also[part] = other } }
        floating = values["floating"] as? Bool ?? false; diagonals = values["diagonals"] as? Bool ?? true; fades = values["fades"] as? Bool ?? false; apart = values["apart"] as? Bool ?? true
        dead = min(0.4, max(0, values["dead"] as? Double ?? 0.08))
        gyro = min(2, max(0, values["gyro"] as? Int ?? 0)); gyroSpeed = min(3, max(0.25, values["gyroSpeed"] as? Double ?? 1))
        gyroFlip = values["gyroFlip"] as? Bool ?? false
        linkedShoulders = values["linkedShoulders"] as? Bool ?? false
        func read<Value>(_ key: String, _ turn: (Any) -> Value?) -> [Part: Value] {
            (values[key] as? [String: Any] ?? [:]).reduce(into: [:]) { result, item in if let part = Part(rawValue: item.key), let value = turn(item.value) { result[part] = value } }
        }
        func within(_ range: ClosedRange<Double>) -> (Any) -> Double? { { ($0 as? NSNumber).map { min(range.upperBound, max(range.lowerBound, $0.doubleValue)) } } }
        outlines = read("outlines") { ($0 as? String).flatMap(Outline.init(rawValue:)) }
        widths = read("widths", within(Self.stretchRange)); heights = read("heights", within(Self.stretchRange))
        alphas = read("alphas", within(0.15...1)); hues = read("hues") { ($0 as? String).flatMap { Self.colorNames.contains($0) ? $0 : nil } }
        stickLooks = read("sticks") { ($0 as? String).flatMap(StickLook.init(rawValue:)) }; knobs = read("knobs", within(Self.knobRange))
        wholePicture = Set((values["wholePicture"] as? [String] ?? []).compactMap(Part.init(rawValue:)))
        matched = Set(values["matched"] as? [String] ?? [])
        flipped = Set((values["flipped"] as? [String] ?? []).compactMap(Part.init(rawValue:)))
        for (name, file) in values["arms"] as? [String: String] ?? [:] { if let index = Int(name), (0..<4).contains(index) { arms[index] = file } }
        groups = (values["groups"] as? [[String]]).map { all in all.map { $0.compactMap(Part.init(rawValue:)) }.filter { $0.count > 1 } }
        for (name, value) in values["modes"] as? [String: String] ?? [:] { if let part = Part(rawValue: name), let mode = Mode(rawValue: value) { modes[part] = mode } }
        for (name, value) in values["pictures"] as? [String: String] ?? [:] { if let part = Part(rawValue: name) { pictures[part] = value } }
        landscape = Self.unpack(values["landscape"]); portrait = Self.unpack(values["portrait"])
        guard !landscape.isEmpty, !portrait.isEmpty else { return nil }
        addMacroPlaces()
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
