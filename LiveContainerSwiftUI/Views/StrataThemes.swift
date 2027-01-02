import SwiftUI

/// A theme for the whole launcher: an animated scene behind every interface, and its accent colour. All of it is
/// drawn here, so nothing is downloaded and nothing belongs to anyone else.
enum StrataTheme: String, CaseIterable, Identifiable {
    case none, spaceship, starlight, orbs, shinobi, dino, donuts, glass, material, ocean, synthwave, sakura, arcade
    static let key = "StrataTheme"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "No theme"
        case .spaceship: return "Spaceship"
        case .starlight: return "Blinking stars"
        case .orbs: return "Energy orbs"
        case .shinobi: return "Shinobi night"
        case .dino: return "Dino eggs"
        case .donuts: return "Donuts"
        case .glass: return "Glass"
        case .material: return "Material"
        case .ocean: return "Deep sea"
        case .synthwave: return "Synthwave"
        case .sakura: return "Sakura"
        case .arcade: return "Pixel arcade"
        }
    }
    var accent: Color {
        switch self {
        case .none: return .accentColor
        case .spaceship: return Color(red: 0.35, green: 0.75, blue: 1)
        case .starlight: return Color(red: 0.72, green: 0.68, blue: 1)
        case .orbs: return Color(red: 0.35, green: 0.95, blue: 0.85)
        case .shinobi: return Color(red: 0.95, green: 0.32, blue: 0.30)
        case .dino: return Color(red: 0.55, green: 0.85, blue: 0.35)
        case .donuts: return Color(red: 1, green: 0.45, blue: 0.68)
        case .glass: return Color(red: 0.25, green: 0.55, blue: 1)
        case .material: return Color(red: 0.42, green: 0.80, blue: 0.55)
        case .ocean: return Color(red: 0.20, green: 0.80, blue: 0.90)
        case .synthwave: return Color(red: 1, green: 0.30, blue: 0.80)
        case .sakura: return Color(red: 1, green: 0.60, blue: 0.75)
        case .arcade: return Color(red: 1, green: 0.80, blue: 0.20)
        }
    }
    /// Top and bottom of the sky behind everything.
    var sky: [Color] {
        func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
        switch self {
        case .none: return [.black, .black]
        case .spaceship: return [c(0.01, 0.02, 0.07), c(0.04, 0.09, 0.20)]
        case .starlight: return [c(0.03, 0.02, 0.12), c(0.10, 0.07, 0.25)]
        case .orbs: return [c(0.04, 0.03, 0.14), c(0.02, 0.18, 0.24)]
        case .shinobi: return [c(0.05, 0.03, 0.09), c(0.22, 0.05, 0.08)]
        case .dino: return [c(0.05, 0.14, 0.10), c(0.20, 0.26, 0.08)]
        case .donuts: return [c(0.28, 0.12, 0.24), c(0.45, 0.24, 0.30)]
        case .glass: return [c(0.10, 0.16, 0.30), c(0.30, 0.20, 0.42)]
        case .material: return [c(0.07, 0.10, 0.09), c(0.11, 0.18, 0.15)]
        case .ocean: return [c(0.00, 0.22, 0.36), c(0.00, 0.04, 0.12)]
        case .synthwave: return [c(0.09, 0.02, 0.18), c(0.45, 0.08, 0.35)]
        case .sakura: return [c(0.14, 0.08, 0.22), c(0.40, 0.20, 0.32)]
        case .arcade: return [c(0.02, 0.02, 0.05), c(0.08, 0.05, 0.16)]
        }
    }
}

/// How the chosen theme behaves.
struct StrataThemeOptions: Codable, Equatable {
    static let key = "StrataThemeOptions"
    var speed = 1.0
    /// How much there is of everything that moves.
    var amount = 1.0
    var dim = 0.0
    /// The game's own picture showing through, 0 not at all.
    var art = 0.0
    /// A colour of one's own for buttons and marks; empty: the theme's.
    var accent = ""
    /// Another theme while held sideways; empty: the same.
    var sideways = ""
    var daily = false

    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ usual: Value) -> Value { (try? values.decode(Value.self, forKey: key)) ?? usual }
        speed = min(2, max(0, read(.speed, 1))); amount = min(2, max(0.25, read(.amount, 1))); dim = min(0.7, max(0, read(.dim, 0)))
        art = min(1, max(0, read(.art, 0))); accent = read(.accent, ""); sideways = read(.sideways, ""); daily = read(.daily, false)
    }
    static func decode(_ text: String) -> StrataThemeOptions { (try? JSONDecoder().decode(Self.self, from: Data(text.utf8))) ?? .init() }
    var encoded: String { (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }

    /// The theme to draw now.
    func theme(_ chosen: StrataTheme, wide: Bool, date: Date = Date()) -> StrataTheme {
        guard chosen != .none else { return .none }
        if daily {
            let all = StrataTheme.allCases.filter { $0 != .none }
            return all[(Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0) % all.count]
        }
        return wide ? StrataTheme(rawValue: sideways).flatMap { $0 == .none ? nil : $0 } ?? chosen : chosen
    }
}

/// The moving scene. Drawn at 30 pictures a second at most, and not at all while hidden or with Reduce Motion.
struct StrataThemeScene: View {
    let theme: StrataTheme
    var playing = true
    /// A small sample of exactly this theme, whatever the options say about which one shows.
    var sample = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(StrataThemeOptions.key, store: LCUtils.appGroupUserDefault) private var saved = ""
    var body: some View {
        let options = StrataThemeOptions.decode(saved)
        GeometryReader { geo in
            let shown = sample ? theme : options.theme(theme, wide: geo.size.width > geo.size.height)
            let still = reduceMotion || options.speed == 0
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing || still)) { time in
                Canvas { context, size in
                    StrataThemePainter(theme: shown, size: size, time: still ? 0 : (time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)) * options.speed, amount: options.amount)
                        .paint(&context)
                }
            }
            .background(LinearGradient(colors: shown.sky, startPoint: .top, endPoint: .bottom))
            .overlay(Color.black.opacity(sample ? 0 : options.dim))
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct StrataThemePainter {
    let theme: StrataTheme
    let size: CGSize
    let time: Double
    var amount = 1.0
    /// How many of something, by the chosen amount.
    private func many(_ count: Int) -> Range<Int> { 0..<max(1, Int((Double(count) * amount).rounded())) }
    private var unit: CGFloat { max(1, min(size.width, size.height) / 100) }

    /// The same number for the same piece every time, 0 to 1.
    private func random(_ piece: Int, _ salt: Int) -> Double {
        let value = sin(Double(piece * 127 + salt * 311) * 12.9898) * 43758.5453
        return value - value.rounded(.down)
    }
    /// A piece drifting across: `speed` screens a second, downwards when positive.
    private func place(_ piece: Int, speed: Double, sway: Double = 0) -> CGPoint {
        var y = (random(piece, 2) + time * speed * (0.6 + random(piece, 3))).truncatingRemainder(dividingBy: 1)
        if y < 0 { y += 1 }
        let x = random(piece, 1) + sin(time * 0.6 + Double(piece)) * sway
        return CGPoint(x: x * size.width, y: y * (size.height * 1.2) - size.height * 0.1)
    }
    private func dot(_ at: CGPoint, _ radius: CGFloat) -> Path { Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)) }
    private func glow(_ context: inout GraphicsContext, _ at: CGPoint, _ radius: CGFloat, _ color: Color) {
        context.fill(dot(at, radius), with: .radialGradient(Gradient(colors: [color, color.opacity(0)]), center: at, startRadius: 0, endRadius: radius))
    }
    private func stars(_ context: inout GraphicsContext, count: Int, twinkle: Bool) {
        for i in many(count) {
            let at = CGPoint(x: random(i, 11) * size.width, y: random(i, 12) * size.height)
            let light = twinkle ? 0.15 + 0.85 * abs(sin(time * (0.4 + random(i, 13)) + random(i, 14) * 6)) : 0.35 + random(i, 13) * 0.4
            context.fill(dot(at, unit * (0.15 + random(i, 15) * 0.35)), with: .color(.white.opacity(light)))
        }
    }

    func paint(_ context: inout GraphicsContext) {
        switch theme {
        case .none: break
        case .starlight:
            stars(&context, count: 140, twinkle: true)
            for i in 0..<7 {
                let at = CGPoint(x: random(i, 21) * size.width, y: random(i, 22) * size.height)
                let light = pow(max(0, sin(time * (0.5 + random(i, 23)) + random(i, 24) * 6)), 3)
                let long = unit * 4 * light
                var cross = Path(); cross.move(to: CGPoint(x: at.x - long, y: at.y)); cross.addLine(to: CGPoint(x: at.x + long, y: at.y))
                cross.move(to: CGPoint(x: at.x, y: at.y - long)); cross.addLine(to: CGPoint(x: at.x, y: at.y + long))
                context.stroke(cross, with: .color(.white.opacity(light)), lineWidth: unit * 0.35)
                glow(&context, at, long, theme.accent.opacity(0.5 * light))
            }
        case .spaceship:
            for i in many(90) {
                let at = place(i, speed: 0.22)
                var streak = Path(); streak.move(to: at); streak.addLine(to: CGPoint(x: at.x, y: at.y - unit * (1 + random(i, 5) * 5)))
                context.stroke(streak, with: .color(.white.opacity(0.2 + random(i, 6) * 0.6)), lineWidth: unit * 0.25)
            }
            glow(&context, CGPoint(x: size.width * 0.82, y: size.height * 0.16), unit * 26, Color(red: 0.55, green: 0.30, blue: 0.80).opacity(0.55))
            let x = size.width * (0.5 + 0.28 * sin(time * 0.17)), y = size.height * 0.8 + sin(time * 0.9) * unit * 2, s = unit * 7
            glow(&context, CGPoint(x: x, y: y + s * 0.9), s * (0.9 + 0.2 * sin(time * 14)), theme.accent)
            var wings = Path(); wings.move(to: CGPoint(x: x, y: y - s)); wings.addLine(to: CGPoint(x: x + s, y: y + s * 0.7)); wings.addLine(to: CGPoint(x: x, y: y + s * 0.3)); wings.addLine(to: CGPoint(x: x - s, y: y + s * 0.7)); wings.closeSubpath()
            context.fill(wings, with: .linearGradient(Gradient(colors: [.white, Color(white: 0.45)]), startPoint: CGPoint(x: x, y: y - s), endPoint: CGPoint(x: x, y: y + s)))
            context.fill(Path(ellipseIn: CGRect(x: x - s * 0.16, y: y - s * 0.45, width: s * 0.32, height: s * 0.6)), with: .color(theme.accent))
        case .orbs:
            stars(&context, count: 50, twinkle: false)
            for i in many(7) {
                let turn = time * (0.12 + random(i, 31) * 0.1) + Double(i) * 0.9
                let at = CGPoint(x: size.width * (0.5 + 0.42 * cos(turn)), y: size.height * (0.15 + random(i, 32) * 0.72) + CGFloat(sin(turn * 2)) * unit * 4)
                let r = unit * (3 + random(i, 33) * 4)
                glow(&context, at, r * 3, theme.accent.opacity(0.35))
                context.fill(dot(at, r), with: .radialGradient(Gradient(colors: [.white, theme.accent, Color(red: 0.25, green: 0.2, blue: 0.75)]), center: CGPoint(x: at.x - r * 0.3, y: at.y - r * 0.35), startRadius: 0, endRadius: r * 1.5))
                var arc = Path(); arc.move(to: CGPoint(x: at.x - r * 1.5, y: at.y))
                for step in 1...6 { arc.addLine(to: CGPoint(x: at.x - r * 1.5 + r * 0.5 * CGFloat(step), y: at.y + CGFloat(random(step + Int(time * 12), i) - 0.5) * r)) }
                context.stroke(arc, with: .color(.white.opacity(0.5)), lineWidth: unit * 0.25)
            }
        case .shinobi:
            let moon = CGPoint(x: size.width * 0.74, y: size.height * 0.2)
            glow(&context, moon, unit * 30, Color(red: 1, green: 0.45, blue: 0.35).opacity(0.5))
            context.fill(dot(moon, unit * 12), with: .color(Color(red: 1, green: 0.88, blue: 0.76)))
            var roofs = Path(); roofs.move(to: CGPoint(x: 0, y: size.height))
            for i in 0...8 {
                let x = size.width * CGFloat(i) / 8, top = size.height * (0.80 + random(i, 41) * 0.12)
                roofs.addLine(to: CGPoint(x: x - size.width / 16, y: top)); roofs.addLine(to: CGPoint(x: x, y: top - unit * 5)); roofs.addLine(to: CGPoint(x: x + size.width / 16, y: top))
            }
            roofs.addLine(to: CGPoint(x: size.width, y: size.height)); roofs.closeSubpath()
            context.fill(roofs, with: .color(.black.opacity(0.75)))
            for i in many(26) { leaf(&context, i, Color(red: 0.75, green: 0.18, blue: 0.15)) }
            for i in 0..<3 {
                let phase = (time * 0.25 + random(i, 42)).truncatingRemainder(dividingBy: 1)
                let at = CGPoint(x: size.width * CGFloat(phase * 1.3 - 0.15), y: size.height * (0.25 + random(i, 43) * 0.4))
                var star = Path()
                for point in 0..<8 {
                    let angle = time * 9 + Double(point) * .pi / 4, r = unit * (point % 2 == 0 ? 3 : 1)
                    let p = CGPoint(x: at.x + CGFloat(cos(angle)) * r, y: at.y + CGFloat(sin(angle)) * r)
                    if point == 0 { star.move(to: p) } else { star.addLine(to: p) }
                }
                star.closeSubpath(); context.fill(star, with: .color(Color(white: 0.8)))
            }
        case .dino:
            for i in many(24) { leaf(&context, i, Color(red: 0.35, green: 0.65, blue: 0.25)) }
            let shells: [Color] = [Color(red: 0.95, green: 0.90, blue: 0.75), Color(red: 0.70, green: 0.88, blue: 0.80), Color(red: 0.96, green: 0.76, blue: 0.55)]
            for i in 0..<7 {
                let w = unit * (9 + random(i, 51) * 5), x = size.width * (0.08 + 0.14 * CGFloat(i)), y = size.height * (0.90 - random(i, 52) * 0.05)
                let wobble = pow(max(0, sin(time * 0.7 + random(i, 53) * 6)), 8) * sin(time * 18) * 0.14
                var egg = context
                egg.translateBy(x: x, y: y); egg.rotate(by: .radians(wobble))
                let shape = Path(ellipseIn: CGRect(x: -w / 2, y: -w * 1.25, width: w, height: w * 1.3))
                egg.fill(shape, with: .color(shells[i % 3]))
                for spot in 0..<4 { egg.fill(dot(CGPoint(x: CGFloat(random(i * 7 + spot, 54) - 0.5) * w * 0.55, y: -w * CGFloat(0.35 + random(i * 7 + spot, 55) * 0.6)), w * 0.08), with: .color(.black.opacity(0.18))) }
            }
        case .donuts:
            let icing: [Color] = [theme.accent, Color(red: 0.55, green: 0.32, blue: 0.20), Color(red: 0.55, green: 0.85, blue: 0.90), Color(red: 1, green: 0.85, blue: 0.35)]
            for i in many(14) {
                var at = place(i, speed: 0.035, sway: 0.02)
                at.x = random(i, 1) * size.width
                let r = unit * (5 + random(i, 61) * 5)
                context.stroke(dot(at, r), with: .color(Color(red: 0.90, green: 0.68, blue: 0.40)), lineWidth: r * 0.9)
                context.stroke(dot(at, r), with: .color(icing[i % icing.count]), lineWidth: r * 0.6)
                for bit in 0..<9 {
                    let angle = time * 0.4 + Double(bit) * 0.7 + Double(i)
                    let p = CGPoint(x: at.x + CGFloat(cos(angle)) * r, y: at.y + CGFloat(sin(angle)) * r)
                    context.fill(dot(p, r * 0.07), with: .color(bit % 2 == 0 ? .white : Color(red: 0.4, green: 0.9, blue: 0.5)))
                }
            }
        case .glass:
            let tints: [Color] = [Color(red: 0.3, green: 0.6, blue: 1), Color(red: 0.8, green: 0.4, blue: 1), Color(red: 1, green: 0.55, blue: 0.6), Color(red: 0.4, green: 0.9, blue: 0.9)]
            for i in 0..<8 {
                let at = CGPoint(x: size.width * (random(i, 71) + 0.08 * sin(time * 0.21 + Double(i))), y: size.height * (random(i, 72) + 0.07 * cos(time * 0.17 + Double(i))))
                glow(&context, at, unit * (24 + random(i, 73) * 20), tints[i % 4].opacity(0.55))
            }
            for i in many(5) {
                let r = unit * (8 + random(i, 74) * 9), at = place(i, speed: -0.02, sway: 0.03)
                context.fill(dot(at, r), with: .color(.white.opacity(0.07)))
                context.stroke(dot(at, r), with: .color(.white.opacity(0.22)), lineWidth: unit * 0.3)
            }
        case .material:
            let tints: [Color] = [theme.accent, Color(red: 0.55, green: 0.72, blue: 1), Color(red: 0.98, green: 0.78, blue: 0.45), Color(red: 0.85, green: 0.62, blue: 0.95)]
            for i in many(12) {
                var shape = context
                let at = place(i, speed: -0.018, sway: 0.015), s = unit * (9 + random(i, 81) * 12)
                shape.translateBy(x: at.x, y: at.y); shape.rotate(by: .radians(time * 0.08 * (random(i, 82) - 0.5) * 4 + Double(i)))
                let box = CGRect(x: -s / 2, y: -s / 2, width: s, height: s)
                let path = i % 3 == 0 ? Path(ellipseIn: box) : Path(roundedRect: box, cornerRadius: s * (i % 3 == 1 ? 0.32 : 0.12), style: .continuous)
                shape.fill(path, with: .color(tints[i % 4].opacity(0.16)))
            }
        case .ocean:
            for i in 0..<5 {
                var ray = Path(); let x = size.width * (0.12 + 0.19 * CGFloat(i)) + CGFloat(sin(time * 0.3 + Double(i))) * unit * 5
                ray.move(to: CGPoint(x: x, y: 0)); ray.addLine(to: CGPoint(x: x + unit * 7, y: 0)); ray.addLine(to: CGPoint(x: x + unit * 22, y: size.height)); ray.addLine(to: CGPoint(x: x + unit * 4, y: size.height)); ray.closeSubpath()
                context.fill(ray, with: .linearGradient(Gradient(colors: [.white.opacity(0.10), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.8)))
            }
            for i in many(45) {
                let at = place(i, speed: -0.05, sway: 0.012), r = unit * (0.5 + random(i, 91) * 1.8)
                context.stroke(dot(at, r), with: .color(.white.opacity(0.35)), lineWidth: unit * 0.22)
            }
        case .synthwave:
            stars(&context, count: 60, twinkle: true)
            let horizon = size.height * 0.62, sun = CGPoint(x: size.width / 2, y: horizon - unit * 8)
            context.fill(dot(sun, unit * 20), with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.85, blue: 0.35), theme.accent]), startPoint: CGPoint(x: sun.x, y: sun.y - unit * 20), endPoint: CGPoint(x: sun.x, y: sun.y + unit * 20)))
            context.fill(Path(CGRect(x: 0, y: horizon, width: size.width, height: size.height - horizon)), with: .color(Color(red: 0.06, green: 0.01, blue: 0.12)))
            var grid = Path()
            for i in -8...8 { grid.move(to: CGPoint(x: size.width / 2, y: horizon)); grid.addLine(to: CGPoint(x: size.width / 2 + size.width * CGFloat(i) * 0.22, y: size.height)) }
            for i in 0..<12 {
                let depth = (Double(i) + (time * 1.2).truncatingRemainder(dividingBy: 1)) / 12
                let y = horizon + (size.height - horizon) * CGFloat(depth * depth)
                grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(theme.accent.opacity(0.65)), lineWidth: unit * 0.25)
        case .sakura:
            glow(&context, CGPoint(x: size.width * 0.2, y: size.height * 0.15), unit * 35, Color.white.opacity(0.22))
            for i in many(48) { leaf(&context, i, i % 3 == 0 ? .white.opacity(0.85) : theme.accent) }
        case .arcade:
            let cell = unit * 2.4
            let shades: [Color] = [theme.accent, Color(red: 0.3, green: 0.9, blue: 1), Color(red: 1, green: 0.35, blue: 0.5), Color(red: 0.5, green: 1, blue: 0.45)]
            for i in many(70) {
                let at = place(i, speed: 0.06)
                context.fill(Path(CGRect(x: (at.x / cell).rounded() * cell, y: (at.y / cell).rounded() * cell, width: cell * 0.8, height: cell * 0.8)), with: .color(shades[i % 4].opacity(0.25 + random(i, 95) * 0.5)))
            }
        }
    }
    private func leaf(_ context: inout GraphicsContext, _ i: Int, _ color: Color) {
        var piece = context
        let at = place(i, speed: 0.045, sway: 0.05), s = unit * (1.6 + random(i, 7) * 2)
        piece.translateBy(x: at.x, y: at.y); piece.rotate(by: .radians(time * (random(i, 8) - 0.5) * 3 + Double(i)))
        var path = Path(); path.move(to: CGPoint(x: -s, y: 0))
        path.addQuadCurve(to: CGPoint(x: s, y: 0), control: CGPoint(x: 0, y: -s * 0.9))
        path.addQuadCurve(to: CGPoint(x: -s, y: 0), control: CGPoint(x: 0, y: s * 0.9))
        piece.fill(path, with: .color(color))
    }
}

/// Settings › Theme: everything about how Omni looks, in one place.
struct StrataThemeHub: View {
    let app: LCAppModel?
    let artwork: LiveBoardArtworkStore
    /// Starts arranging the home screen; nil where no interface in use has one to arrange.
    let arrange: (() -> Void)?
    let close: () -> Void
    @AppStorage(StrataTheme.key, store: LCUtils.appGroupUserDefault) private var chosen = StrataTheme.none.rawValue
    var body: some View {
        Form {
            Section {
                StrataPageLink { StrataThemesPage() } label: {
                    HStack {
                        Label("Animated themes", systemImage: "paintbrush.fill")
                        Spacer(minLength: 8)
                        Text((StrataTheme(rawValue: chosen) ?? .none).title).foregroundStyle(.secondary)
                    }
                }.accessibilityIdentifier("theme.themes")
            } footer: {
                Text("While a theme is on, game art is not shown behind your games. Choose No theme to see it again, or raise Game picture under Animated themes.")
            }
            Section {
                ForEach([StrataCustomizePage.background, .icons, .buttons, .name]) { page in
                    StrataPageLink { StrataCustomizePageView(page: page, app: app, artwork: artwork, close: close) } label: { Label(page.title, systemImage: page.symbol) }
                        .accessibilityIdentifier("theme." + page.rawValue)
                }
                StrataPageLink { StrataArtworkFillPage(apps: DataManager.shared.model.apps) } label: { Label("Game Artwork", systemImage: "photo.stack.fill") }
                    .accessibilityIdentifier("theme.artwork")
                if let arrange {
                    Button(action: arrange) { Label("Customize Homepage", systemImage: "hand.draw.fill").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
                        .buttonStyle(.strataPlain).accessibilityIdentifier("theme.customize")
                }
            }
        }
        .navigationTitle("Theme").navigationBarTitleDisplayMode(.inline)
    }
}

/// Settings › Themes: every theme moving, tap one to use it.
struct StrataThemesPage: View {
    @AppStorage(StrataTheme.key, store: LCUtils.appGroupUserDefault) private var chosen = StrataTheme.none.rawValue
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 170), spacing: 12)], spacing: 16) {
                ForEach(StrataTheme.allCases) { theme in tile(theme) }
            }.padding(16)
            if chosen != StrataTheme.none.rawValue { controls.padding(.horizontal, 16).padding(.bottom, 24) }
        }
        .safeAreaInset(edge: .bottom) {
            if chosen != StrataTheme.none.rawValue {
                Text("A theme replaces game art. Tap No theme to see it again.").font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).padding(8).frame(maxWidth: .infinity).background(.bar)
            }
        }
        .navigationTitle("Themes").navigationBarTitleDisplayMode(.inline)
    }
    @AppStorage(StrataThemeOptions.key, store: LCUtils.appGroupUserDefault) private var saved = ""
    private func option<Value>(_ path: WritableKeyPath<StrataThemeOptions, Value>) -> Binding<Value> {
        Binding(get: { StrataThemeOptions.decode(saved)[keyPath: path] }, set: { var next = StrataThemeOptions.decode(saved); next[keyPath: path] = $0; saved = next.encoded })
    }
    /// Everything that can be changed about the theme in use.
    private var controls: some View {
        let options = StrataThemeOptions.decode(saved)
        return VStack(alignment: .leading, spacing: 14) {
            Text("Make it yours").font(.title3.weight(.semibold))
            slider("Speed", "gauge", option(\.speed), 0...2)
            slider("Amount", "circle.grid.3x3.fill", option(\.amount), 0.25...2)
            slider("Darken", "moon.fill", option(\.dim), 0...0.7)
            slider("Game picture", "photo.fill", option(\.art), 0...1)
            Text("Button colour").font(.subheadline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach([""] + StrataPadLayout.colorNames.filter { $0 != "black" }, id: \.self) { name in
                        let on = options.accent == name
                        Button { option(\.accent).wrappedValue = name } label: {
                            Group {
                                if let hue = StrataOwnDesign.Hue(rawValue: name) { Circle().fill(hue.paint) }
                                else { Circle().fill(AngularGradient(colors: [.red, .yellow, .green, .blue, .purple, .red], center: .center)) }
                            }.frame(width: 30, height: 30).overlay(Circle().strokeBorder(Color.primary.opacity(on ? 1 : 0.25), lineWidth: on ? 3 : 1))
                        }.buttonStyle(.plain).accessibilityLabel(name.isEmpty ? "The theme’s colour" : name.capitalized)
                    }
                }.padding(.vertical, 2)
            }
            Toggle("A new theme every day", isOn: option(\.daily))
            if !options.daily {
                HStack {
                    Text("Held sideways")
                    Spacer()
                    Picker("Held sideways", selection: option(\.sideways)) {
                        Text("Same theme").tag("")
                        ForEach(StrataTheme.allCases.filter { $0 != .none }) { Text($0.title).tag($0.rawValue) }
                    }.pickerStyle(.menu)
                }
            }
            Button("Usual settings", role: .destructive) { saved = "" }
        }
        .padding(14).background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    private func slider(_ title: String, _ symbol: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(.secondary)
            Text(title).font(.subheadline).frame(width: 96, alignment: .leading)
            Slider(value: value, in: range).accessibilityLabel(title)
        }
    }
    private func tile(_ theme: StrataTheme) -> some View {
        let on = chosen == theme.rawValue, shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            chosen = theme.rawValue
            // "A new theme every day" would otherwise hide the one just chosen.
            if StrataThemeOptions.decode(saved).daily { option(\.daily).wrappedValue = false }
        } label: {
            VStack(spacing: 7) {
                Color(.tertiarySystemFill).aspectRatio(0.62, contentMode: .fit)
                    .overlay {
                        if theme == .none { Image(systemName: "circle.slash").font(.largeTitle).foregroundStyle(.secondary) }
                        else { StrataThemeScene(theme: theme, playing: on, sample: true) }
                    }
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(on ? theme.accent : Color.primary.opacity(0.12), lineWidth: on ? 3 : 1))
                    .overlay(alignment: .topTrailing) { if on { Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.white, theme == .none ? Color.blue : theme.accent).padding(7) } }
                Text(theme.title).font(.caption.weight(on ? .bold : .regular)).foregroundStyle(.primary)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.title).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The theme's accent colour over the whole launcher.
struct StrataThemeTint: ViewModifier {
    @AppStorage(StrataTheme.key, store: LCUtils.appGroupUserDefault) private var chosen = StrataTheme.none.rawValue
    @AppStorage(StrataThemeOptions.key, store: LCUtils.appGroupUserDefault) private var saved = ""
    func body(content: Content) -> some View {
        let options = StrataThemeOptions.decode(saved), theme = options.theme(StrataTheme(rawValue: chosen) ?? .none, wide: false)
        content.tint(theme == .none ? nil : StrataOwnDesign.Hue(rawValue: options.accent)?.paint ?? theme.accent)
    }
}
