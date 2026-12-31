import SwiftUI

/// The keyboard's keys, shown on a controller: tap a button, then press the key that should press it.
/// `game` nil is for all games; else this game's own keys, which start as the ones of all games.
@available(iOS 16.0, *)
struct StrataKeyMapView: View {
    var game: String? = nil
    @ObservedObject private var keyboard = StrataKeyboardInput.shared
    @State private var map: [String: StrataKeyboardMap.Bit] = [:]
    @State private var waiting: StrataKeyboardMap.Bit?

    private struct Spot: Identifiable {
        let bit: StrataKeyboardMap.Bit
        let title: String
        /// Where it is on the drawing, 0 to 1 both ways.
        let x: CGFloat, y: CGFloat
        var color = Color.white
        var id: UInt32 { bit.rawValue }
    }
    private static let spots: [Spot] = [
        Spot(bit: .l2, title: "L2", x: 0.17, y: 0.07), Spot(bit: .r2, title: "R2", x: 0.83, y: 0.07),
        Spot(bit: .l1, title: "L1", x: 0.17, y: 0.22), Spot(bit: .r1, title: "R1", x: 0.83, y: 0.22),
        Spot(bit: .up, title: "▲", x: 0.2, y: 0.43), Spot(bit: .left, title: "◀", x: 0.085, y: 0.59),
        Spot(bit: .right, title: "▶", x: 0.315, y: 0.59), Spot(bit: .down, title: "▼", x: 0.2, y: 0.75),
        Spot(bit: .y, title: "Y", x: 0.8, y: 0.43, color: .yellow), Spot(bit: .x, title: "X", x: 0.685, y: 0.59, color: .blue),
        Spot(bit: .b, title: "B", x: 0.915, y: 0.59, color: .red), Spot(bit: .a, title: "A", x: 0.8, y: 0.75, color: .green),
        Spot(bit: .options, title: "−", x: 0.41, y: 0.4), Spot(bit: .menu, title: "+", x: 0.59, y: 0.4),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Label(hint, systemImage: waiting == nil ? "hand.tap" : "keyboard")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(waiting == nil ? Color.secondary : Color.accentColor)
                    .multilineTextAlignment(.center)
                picture
                if let game, StrataKeyboardInput.gameKeys[game] != nil {
                    Button("Use the keys of all games") { reset() }.buttonStyle(.bordered)
                } else if game == nil {
                    Button("Use the usual keys", role: .destructive) { reset() }.buttonStyle(.bordered)
                } else {
                    Text("Same as all games until you change one.").font(.footnote).foregroundStyle(.secondary)
                }
            }.padding(16)
        }
        .navigationTitle(game == nil ? "Keyboard keys" : "Keys for this game").navigationBarTitleDisplayMode(.inline)
        .onAppear { load() }
        .onDisappear { keyboard.capture = nil }
    }

    private var hint: String {
        if !keyboard.keyboardConnected { return "Connect a keyboard to change keys" }
        guard let waiting, let spot = Self.spots.first(where: { $0.bit == waiting }) else { return "Tap a button, then press a key" }
        return "Press the key for \(spot.title)"
    }

    private var picture: some View {
        GeometryReader { area in
            let side = min(area.size.width * 0.135, 62)
            ZStack {
                RoundedRectangle(cornerRadius: area.size.height * 0.34, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.26), Color(white: 0.1)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: area.size.height * 0.34, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: 16, y: 10)
                    .padding(.top, area.size.height * 0.28).padding(.bottom, area.size.height * 0.06)
                ForEach(Self.spots) { spot in
                    cap(spot, side: side).position(x: spot.x * area.size.width, y: spot.y * area.size.height + side * 0.12)
                }
            }
        }
        .aspectRatio(1.18, contentMode: .fit)
        .frame(maxWidth: 560)
    }

    private func cap(_ spot: Spot, side: CGFloat) -> some View {
        let chosen = waiting == spot.bit, shoulder = spot.y < 0.3
        let shape = RoundedRectangle(cornerRadius: shoulder ? 10 : side / 2, style: .continuous)
        return Button { listen(for: spot.bit) } label: {
            VStack(spacing: 0) {
                Text(spot.title).font(.system(size: side * 0.3, weight: .heavy, design: .rounded)).foregroundStyle(spot.color)
                Text(chosen ? "…" : keys(for: spot.bit)).font(.system(size: side * 0.2, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 3)
            }
            .frame(width: shoulder ? side * 1.6 : side, height: shoulder ? side * 0.72 : side)
            .background(shape.fill(chosen ? Color.accentColor : Color.black.opacity(0.55)))
            .overlay(shape.strokeBorder(chosen ? Color.white : spot.color.opacity(0.55), lineWidth: chosen ? 2.5 : 1.5))
            .shadow(color: chosen ? Color.accentColor.opacity(0.9) : .black.opacity(0.4), radius: chosen ? 12 : 4, y: chosen ? 0 : 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(spot.title): \(keys(for: spot.bit))")
    }

    /// The keys that press a button, the short way.
    private func keys(for bit: StrataKeyboardMap.Bit) -> String {
        let short = ["upArrow": "↑", "downArrow": "↓", "leftArrow": "←", "rightArrow": "→", "returnOrEnter": "⏎", "keypadEnter": "⌤", "escape": "Esc",
                     "spacebar": "Space", "delete": "⌫", "tab": "⇥", "leftShift": "⇧", "rightShift": "⇧", "leftCommand": "⌘", "rightCommand": "⌘",
                     "leftOption": "⌥", "rightOption": "⌥", "leftControl": "⌃", "rightControl": "⌃"]
        let names = map.filter { $0.value == bit }.keys.sorted()
        if names.isEmpty { return "–" }
        return names.prefix(2).map { short[$0] ?? ($0.count == 1 ? $0.uppercased() : $0) }.joined(separator: " ")
    }

    private func load() { map = StrataKeyboardMap.map(saved: StrataKeyboardInput.saved(for: game)) }
    private func reset() { StrataKeyboardInput.save(nil, for: game); waiting = nil; keyboard.capture = nil; load() }
    private func listen(for bit: StrataKeyboardMap.Bit) {
        waiting = bit
        keyboard.capture = { key in
            map = StrataKeyboardMap.bind(key, to: bit, in: map)
            StrataKeyboardInput.save(map.mapValues { Int($0.rawValue) }, for: game)
            waiting = nil
        }
    }
}

/// The on-screen controller of all games: the floating controller's, also on a co-op controller's screen.
@available(iOS 16.0, *)
struct StrataCommonLayoutView: View {
    @StateObject private var artwork = LiveBoardArtworkStore()
    @State private var layout = StrataPadLayout()
    @State private var pictures: [StrataPadLayout.Part: UIImage] = [:]
    @State private var editing = false
    private let parts = Set(StrataPadLayout.Part.allCases).subtracting([.l3, .r3])
    private var key: String { StrataFloatingPad.layoutKey }

    var body: some View {
        Form {
            Section {
                Button { editing = true } label: {
                    VStack(spacing: 10) {
                        StrataPadPair(layout: layout, pictures: pictures).strataUnturned()
                        Label("Arrange & try", systemImage: "hand.draw.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.blue)
                    }.contentShape(Rectangle())
                }.buttonStyle(.strataPlain)
            } footer: {
                Text("Every game uses this one, unless a game has its own controller switched on: then that game’s layout is used.")
            }
            Section("Style") {
                ForEach([StrataPadLayout.Style.playstation, .xbox, .nintendo], id: \.self) { style in
                    Button {
                        layout.apply(style, on: StrataPads.screen); save()
                    } label: {
                        HStack {
                            Text(style == .nintendo ? "Switch" : style.title).foregroundStyle(.primary)
                            Spacer()
                            if layout.preset == style { Image(systemName: "checkmark").foregroundStyle(.blue) }
                        }
                    }
                }
            }
            Section {
                HStack(spacing: 12) { Text("Opacity"); Slider(value: Binding(get: { layout.opacity }, set: { layout.opacity = $0; save() }), in: 0.15...1) }
                Button("Reset", role: .destructive) { layout = standard; pictures = [:]; save() }
            }
        }
        .navigationTitle("On-screen layout").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            layout = StrataPads.load(key) ?? standard
            pictures = StrataPads.pictures(layout)
        }
        .fullScreenCover(isPresented: $editing) {
            StrataPadEditor(app: nil, artwork: artwork, shown: parts, layout: $layout, pictures: $pictures, save: save).strataUnturned()
        }
    }

    private var standard: StrataPadLayout {
        var fresh = StrataPadLayout.standard(.plain, parts, StrataPads.screen)
        fresh.on = true
        return fresh
    }
    private func save() {
        layout.on = true
        StrataPads.save(layout, parts: parts, for: key)
    }
}
