import SwiftUI

/// The keyboard's keys: choose a controller button, then tap the keys that press it on the drawn keyboard, or press
/// them on a real one. `game` nil is for all games; else this game's own keys, which start as the ones of all games.
@available(iOS 16.0, *)
struct StrataKeyMapView: View {
    var game: String? = nil
    @ObservedObject private var keyboard = StrataKeyboardInput.shared
    @State private var map: [String: StrataKeyboardMap.Bit] = [:]
    @State private var chosen = StrataKeyboardMap.Bit.a
    @State private var smart = StrataKeyboardInput.smart
    @State private var profile = ""
    @State private var mouse = StrataKeyboardInput.Resolved()

    private struct Target: Identifiable {
        let bit: StrataKeyboardMap.Bit
        let sign: String
        let color: Color
        var id: UInt32 { bit.rawValue }
    }
    private static let arrows = Color.cyan, shoulders = Color.purple, system = Color.gray
    private struct ButtonGroup: Identifiable { let id: String; let targets: [Target] }
    /// The buttons, grouped as on a controller.
    private static let groups: [ButtonGroup] = [
        ButtonGroup(id: "D-pad", targets: [Target(bit: .up, sign: "▲", color: arrows), Target(bit: .down, sign: "▼", color: arrows),
                  Target(bit: .left, sign: "◀", color: arrows), Target(bit: .right, sign: "▶", color: arrows)]),
        ButtonGroup(id: "Buttons", targets: [Target(bit: .a, sign: "A", color: .green), Target(bit: .b, sign: "B", color: .red),
                     Target(bit: .x, sign: "X", color: .blue), Target(bit: .y, sign: "Y", color: .orange)]),
        ButtonGroup(id: "Shoulders", targets: [Target(bit: .l1, sign: "L1", color: shoulders), Target(bit: .r1, sign: "R1", color: shoulders),
                       Target(bit: .l2, sign: "L2", color: shoulders), Target(bit: .r2, sign: "R2", color: shoulders)]),
        ButtonGroup(id: "Left stick", targets: [Target(bit: .moveUp, sign: "▲", color: .mint), Target(bit: .moveDown, sign: "▼", color: .mint),
                  Target(bit: .moveLeft, sign: "◀", color: .mint), Target(bit: .moveRight, sign: "▶", color: .mint)]),
        ButtonGroup(id: "Right stick", targets: [Target(bit: .lookUp, sign: "▲", color: .pink), Target(bit: .lookDown, sign: "▼", color: .pink),
                  Target(bit: .lookLeft, sign: "◀", color: .pink), Target(bit: .lookRight, sign: "▶", color: .pink)]),
        ButtonGroup(id: "Macros", targets: [Target(bit: .macro1, sign: "M1", color: .red), Target(bit: .macro2, sign: "M2", color: .red), Target(bit: .macro3, sign: "M3", color: .red),
                  Target(bit: .macro4, sign: "M4", color: .red), Target(bit: .macro5, sign: "M5", color: .red), Target(bit: .macro6, sign: "M6", color: .red)]),
        ButtonGroup(id: "Menu", targets: [Target(bit: .options, sign: "−", color: system), Target(bit: .menu, sign: "+", color: system),
                  Target(bit: .l3, sign: "L3", color: system), Target(bit: .r3, sign: "R3", color: system)]),
    ]
    /// Everything a mouse button can press.
    private static let choices: [(bit: Int, name: String)] = groups.flatMap { group -> [(bit: Int, name: String)] in
        group.targets.map { target in
            (bit: Int(target.bit.rawValue), name: ["Buttons", "Shoulders", "Menu", "Macros"].contains(group.id) ? target.sign : group.id + " " + target.sign)
        }
    }
    private static func target(_ bit: StrataKeyboardMap.Bit?) -> Target? {
        groups.flatMap { $0.targets }.first { $0.bit == bit }
    }

    private struct Cap { let key: String; let sign: String; var width: CGFloat = 1 }
    private static func letters(_ text: String) -> [Cap] { text.map { Cap(key: String($0), sign: String($0).uppercased()) } }
    /// A small keyboard. Widths are in keys.
    private static let rows: [[Cap]] = [
        [Cap(key: "escape", sign: "esc", width: 1.5)] + letters("1234567890") + [Cap(key: "delete", sign: "⌫", width: 1.5)],
        [Cap(key: "tab", sign: "⇥", width: 1.5)] + letters("qwertyuiop") + [Cap(key: "backslash", sign: "\\", width: 1.5)],
        [Cap(key: "capsLock", sign: "⇪", width: 1.75)] + letters("asdfghjkl") + [Cap(key: "semicolon", sign: ";"), Cap(key: "returnOrEnter", sign: "⏎", width: 2.25)],
        [Cap(key: "leftShift", sign: "⇧", width: 2.25)] + letters("zxcvbnm") + [Cap(key: "comma", sign: ","), Cap(key: "period", sign: "."), Cap(key: "slash", sign: "/"), Cap(key: "rightShift", sign: "⇧", width: 1.75)],
        [Cap(key: "leftControl", sign: "⌃"), Cap(key: "leftOption", sign: "⌥"), Cap(key: "leftCommand", sign: "⌘", width: 1.25), Cap(key: "spacebar", sign: "space", width: 4.5),
         Cap(key: "rightCommand", sign: "⌘", width: 1.25), Cap(key: "leftArrow", sign: "←"), Cap(key: "upArrow", sign: "↑"), Cap(key: "downArrow", sign: "↓"), Cap(key: "rightArrow", sign: "→")],
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                kind
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), spacing: 8, alignment: .top)], spacing: 10) {
                    ForEach(Self.groups) { group in buttons(group.id, group.targets) }
                }
                Label(hint, systemImage: keyboard.keyboardConnected ? "keyboard" : "hand.tap")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Self.target(chosen)?.color ?? .accentColor)
                    .multilineTextAlignment(.center)
                board
                HStack(spacing: 10) {
                    Button("Clear \(Self.target(chosen)?.sign ?? "")") { save(StrataKeyboardMap.clear(chosen, in: map)) }.buttonStyle(.bordered)
                    if let game, StrataKeyboardInput.gameKeys[game] != nil {
                        Button("Undo my changes") { reset() }.buttonStyle(.bordered)
                    } else if game == nil {
                        Button("Usual keys", role: .destructive) { reset() }.buttonStyle(.bordered)
                    }
                }
                mouseCard
            }.padding(14).frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .navigationTitle(game == nil ? "Keyboard keys" : "Keys for this game").navigationBarTitleDisplayMode(.inline)
        .onAppear { reload(); listen() }
        .onDisappear { keyboard.capture = nil }
    }

    private func reload() {
        profile = game.map(StrataKeyboardInput.choice(for:)) ?? ""
        mouse = StrataKeyboardInput.resolve(game)
        map = mouse.keys
    }
    /// Which layout this game starts from.
    @ViewBuilder private var kind: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let game {
                HStack {
                    Label("Kind of game", systemImage: "wand.and.stars").font(.subheadline.weight(.semibold))
                    Spacer()
                    Picker("Kind of game", selection: Binding(get: { profile }, set: { StrataKeyboardInput.choose($0, for: game); reload() })) {
                        Text("Automatic").tag("")
                        Text("Same as all games").tag("common")
                        ForEach(StrataKeyProfiles.all) { Text($0.title).tag($0.id) }
                    }.pickerStyle(.menu)
                }
                Text(StrataKeyboardInput.gameKeys[game] != nil ? "Changed by you for this game." : mouse.profile.map { "Using the \($0.title) layout." } ?? "Not a game Omni knows: using the keys of all games.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Toggle("Smart layouts", isOn: Binding(get: { smart }, set: { smart = $0; StrataKeyboardInput.smart = $0; StrataKeyboardInput.shared.forget() }))
                Text("A game Omni knows by name gets the layout for its kind. The keys below are for every other game.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(12).background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    private var mouseCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Mouse", systemImage: "computermouse").font(.subheadline.weight(.semibold))
            Toggle("Moving it aims (right stick)", isOn: Binding(get: { mouse.aims }, set: { set("aims", $0) }))
            if mouse.aims {
                Text("In a game the pointer is hidden and the mouse turns the view. Hold Control to use the pointer.").font(.caption).foregroundStyle(.secondary)
                HStack { Text("Aim speed"); Slider(value: Binding(get: { mouse.speed }, set: { set("speed", $0) }), in: 0.25...4) }
            }
            ForEach(["left", "middle", "right"], id: \.self) { button in
                let title = button == "middle" ? "Wheel click" : button.capitalized + " click"
                HStack {
                    Text(title)
                    Spacer()
                    Picker(title, selection: Binding(get: { mouse.mouse[button].map { Int($0.rawValue) } ?? -1 }, set: { set(button, $0) })) {
                        Text("Nothing").tag(-1)
                        ForEach(Self.choices, id: \.bit) { choice in Text(choice.name).tag(choice.bit) }
                    }.pickerStyle(.menu)
                }
            }
        }
        .padding(12).background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    private func set(_ name: String, _ value: Any) {
        var settings = StrataKeyboardInput.mouseSettings(game)
        settings[name] = value
        StrataKeyboardInput.saveMouse(settings, for: game)
        mouse = StrataKeyboardInput.resolve(game)
    }

    private var hint: String {
        let sign = Self.target(chosen)?.sign ?? ""
        return keyboard.keyboardConnected ? "Press or tap the keys for \(sign)" : "Tap the keys for \(sign)"
    }

    private func buttons(_ title: String, _ targets: [Target]) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                ForEach(targets) { target in
                    let on = chosen == target.bit, set = map.values.contains(target.bit)
                    Button { chosen = target.bit; listen() } label: {
                        Text(target.sign).font(.system(size: 14, weight: .heavy, design: .rounded))
                            .frame(maxWidth: .infinity).frame(height: 34)
                            .foregroundStyle(on ? Color.white : target.color)
                            .background(on ? target.color : target.color.opacity(set ? 0.16 : 0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(target.color.opacity(set ? 0 : 0.5), style: StrokeStyle(lineWidth: 1, dash: [3])))
                    }.buttonStyle(.plain)
                }
            }
        }.frame(maxWidth: .infinity)
    }

    /// Each key is one sign, in the colour of the button it presses.
    private var board: some View {
        GeometryReader { area in
            let widest = Self.rows.map { $0.reduce(0) { $0 + $1.width } }.max() ?? 13
            let unit = (area.size.width - 8) / widest
            VStack(spacing: 4) {
                ForEach(Array(Self.rows.enumerated()), id: \.offset) { _, row in
                    let total = row.reduce(0) { $0 + $1.width }
                    HStack(spacing: 0) {
                        ForEach(row, id: \.key) { cap in key(cap, width: cap.width * unit * widest / total, height: min(44, unit * 1.35)) }
                    }
                }
            }.padding(4).frame(width: area.size.width)
        }
        .aspectRatio(13.0 / 6.8, contentMode: .fit)
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func key(_ cap: Cap, width: CGFloat, height: CGFloat) -> some View {
        let target = Self.target(map[cap.key]), mine = map[cap.key] == chosen
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return Button {
            var next = map
            if mine { next[cap.key] = nil } else { next = StrataKeyboardMap.add(cap.key, to: chosen, in: map) }
            save(next)
        } label: {
            VStack(spacing: 1) {
                Text(cap.sign).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
                if let target { Text(target.sign).font(.system(size: 9, weight: .heavy, design: .rounded)).foregroundStyle(mine ? Color.white : target.color) }
            }
            .foregroundStyle(.white)
            .frame(width: max(0, width - 3), height: height)
            .background(shape.fill(mine ? (target?.color ?? .accentColor) : target.map { $0.color.opacity(0.28) } ?? Color(white: 0.24)))
            .overlay(shape.strokeBorder(target?.color ?? .white.opacity(0.08), lineWidth: target == nil ? 0.5 : 1.2))
            .frame(width: width)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(cap.sign + (target.map { ": " + $0.sign } ?? ""))
    }

    private func save(_ next: [String: StrataKeyboardMap.Bit]) {
        map = next
        StrataKeyboardInput.save(map.mapValues { Int($0.rawValue) }, for: game)
    }
    private func reset() {
        StrataKeyboardInput.save(nil, for: game)
        StrataKeyboardInput.saveMouse(nil, for: game)
        reload()
    }
    /// A key pressed on a real keyboard is added to the chosen button.
    private func listen() {
        keyboard.capture = { name in
            save(StrataKeyboardMap.add(name, to: chosen, in: map))
            listen()
        }
    }
}
