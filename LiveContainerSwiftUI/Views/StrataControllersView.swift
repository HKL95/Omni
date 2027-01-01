import GameController
import SwiftUI

/// Settings › Controller › Controllers: everything that can play, who is which player, and the keyboard's keys.
@available(iOS 16.0, *)
struct StrataControllersView: View {
    /// A real controller as it is now.
    private struct Pad: Equatable, Identifiable {
        var id: String
        var name: String
        var battery: Int?
        var pressed: Bool
    }

    @ObservedObject private var keyboard = StrataKeyboardInput.shared
    @ObservedObject private var coop = StrataPadHost.shared
    @AppStorage(StrataKeyboardInput.playerKey, store: LCUtils.appGroupUserDefault) private var keyboardPlayer = 1
    @AppStorage("StrataCoopPlayer", store: LCUtils.appGroupUserDefault) private var coopPlayer = 2
    @AppStorage("StrataOnScreenMode", store: LCUtils.appGroupUserDefault) private var onScreen = "auto"
    @AppStorage(StrataKeyboardInput.choiceKey, store: LCUtils.appGroupUserDefault) private var choice = StrataInputChoice.automatic.rawValue
    @State private var pads: [Pad] = []
    @State private var order: [String: Int] = StrataControllersView.savedOrder
    @StateObject private var artwork = LiveBoardArtworkStore()
    @State private var floating = StrataPadLayout()
    @State private var common = StrataPadLayout()
    @State private var same = false
    @State private var asked = false
    private let clock = Timer.publish(every: 0.15, on: .main, in: .common).autoconnect()

    private static var savedOrder: [String: Int] {
        LCUtils.appGroupUserDefault.dictionary(forKey: StrataControllerOrder.key) as? [String: Int] ?? [:]
    }
    private static func read() -> [Pad] {
        let real = GCController.controllers().filter { !$0.isSnapshot && $0.vendorName != "Apple Touch Controller" }
        let ids = StrataControllerOrder.ids(real.map { $0.vendorName ?? "Controller" })
        return real.enumerated().map { index, pad in
            let level = pad.battery.flatMap { $0.batteryState == .unknown ? nil : Int(($0.batteryLevel * 100).rounded()) }
            let held = pad.extendedGamepad.map { pressed($0) } ?? false
            return Pad(id: ids[index], name: pad.vendorName ?? "Controller", battery: level, pressed: held)
        }
    }

    private static func pressed(_ game: GCExtendedGamepad) -> Bool {
        let buttons = [game.buttonA, game.buttonB, game.buttonX, game.buttonY, game.leftShoulder, game.rightShoulder]
        if buttons.contains(where: { $0.isPressed }) { return true }
        let axes: [Float] = [game.dpad.xAxis.value, game.dpad.yAxis.value, game.leftThumbstick.xAxis.value, game.leftThumbstick.yAxis.value]
        return axes.contains { abs($0) > 0.4 }
    }

    private var linked: Bool { keyboard.keyboardConnected || keyboard.mouseConnected }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                devices
                screen
                keys
                friend
            }.padding(14).frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Controllers").navigationBarTitleDisplayMode(.inline)
        .onAppear { pads = Self.read(); load() }
        .onReceive(clock) { _ in
            let now = Self.read()
            if now != pads { pads = now }
        }
    }

    private func card<Content: View>(_ title: String, _ symbol: String, note: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol).font(.headline)
            content()
            Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// Everything that can play, as tiles. A tile lights up while its buttons are pressed.
    private var devices: some View {
        card("Who plays", "person.2.fill", note: "Reopen a game after changing players. A game that picks players by who presses first ignores this. A controller’s own buttons are changed in iOS Settings › General › Game Controller.") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 10)], spacing: 10) {
                ForEach(pads) { pad in
                    tile("gamecontroller.fill", pad.name, pad.battery.map { "\($0)%" }, lit: pad.pressed) {
                        Picker("Player", selection: Binding(get: { order[pad.id] ?? 0 }, set: { give($0, to: pad.id) })) {
                            Text("Auto").tag(0)
                            ForEach(1...4, id: \.self) { Text("Player \($0)").tag($0) }
                        }.labelsHidden().pickerStyle(.menu)
                    }
                }
                if linked { tile("keyboard.fill", keyboard.keyboardConnected ? "Keyboard & mouse" : "Mouse", nil) { players($keyboardPlayer) } }
                if coop.linked { tile("iphone.gen3", coop.linkedName, nil) { players($coopPlayer) } }
                if pads.isEmpty && !linked && !coop.linked { tile("gamecontroller", "No controller", nil) { Text("Connect one").font(.caption).foregroundStyle(.secondary) } }
            }
        }
    }
    private func tile<Control: View>(_ symbol: String, _ name: String, _ detail: String?, lit: Bool = false, @ViewBuilder control: () -> Control) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title2)
                .foregroundStyle(lit ? Color.white : Color.accentColor)
                .frame(width: 50, height: 50)
                .background(lit ? Color.green : Color.accentColor.opacity(0.14), in: Circle())
            Text(verbatim: name).font(.caption.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center).frame(height: 32)
            if let detail { Label(detail, systemImage: "battery.75").font(.caption2).foregroundStyle(.secondary) }
            control()
        }
        .padding(8).frame(maxWidth: .infinity)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    private func players(_ player: Binding<Int>) -> some View {
        Picker("Player", selection: player) {
            Text("P1").tag(1)
            Text("P2").tag(2)
        }.labelsHidden().pickerStyle(.segmented)
    }

    /// The two controllers drawn on the screen, side by side: same page and same editor for both.
    private var screen: some View {
        card("On-screen controllers", "hand.tap.fill", note: "On-screen is what a game starts with when you switch its controller on (game’s menu, Game Design, Controller). A game you changed keeps its own, and the water drop uses it there.") {
            HStack(spacing: 10) {
                controller("Water drop", "drop.fill", StrataPads.floatingKey, floating)
                controller("On-screen", "rectangle.inset.filled.and.person.filled", StrataPads.commonKey, common)
            }
            Toggle(isOn: Binding(get: { same }, set: { on in
                if on { asked = true } else { same = false; StrataPads.same = false }
            })) { Label("Keep both the same", systemImage: "link") }
            .confirmationDialog("Which one should both be?", isPresented: $asked, titleVisibility: .visible) {
                Button("Water drop’s layout") { match(floating, to: StrataPads.commonKey) }
                Button("On-screen’s layout") { match(common, to: StrataPads.floatingKey) }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Show on screen").font(.subheadline)
                Picker("Show it", selection: $onScreen) {
                    Text("Automatic").tag("auto")
                    Text("Always").tag("always")
                    Text("Never").tag("never")
                }.pickerStyle(.segmented)
                Text(onScreen == "always" ? "Even with controllers connected. Reopen a game after changing."
                     : onScreen == "never" ? "Only when you ask for it from the handle."
                     : "When a co-op controller joins with no other controller, or when you switch the water drop on.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private func controller(_ title: String, _ symbol: String, _ key: String, _ layout: StrataPadLayout) -> some View {
        NavigationLink { StrataPadView(artwork: artwork, target: key) } label: {
            VStack(spacing: 8) {
                StrataPadPicture(layout: layout.oriented(true), pictures: StrataPads.pictures(layout)).strataUnturned()
                    .background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                HStack(spacing: 4) {
                    Image(systemName: symbol).font(.caption)
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func match(_ layout: StrataPadLayout, to key: String) {
        StrataPads.same = true; same = true
        StrataPads.copy(layout, to: key)
        load()
    }
    private func load() {
        floating = StrataPads.load(StrataPads.floatingKey) ?? StrataPads.plain()
        common = StrataPads.load(StrataPads.commonKey) ?? StrataPads.plain()
        same = StrataPads.same
    }

    private var keys: some View {
        card("Keyboard & mouse", "keyboard.fill", note: linked ? "Automatic switches to whichever you used last." : "Connect a keyboard or mouse to play with it.") {
            NavigationLink { StrataKeyMapView() } label: {
                HStack(spacing: 12) {
                    VStack(spacing: 3) {
                        ForEach([10, 9, 7], id: \.self) { count in
                            HStack(spacing: 3) { ForEach(0..<count, id: \.self) { _ in RoundedRectangle(cornerRadius: 2).fill(Color.secondary.opacity(0.55)).frame(width: 9, height: 9) } }
                        }
                    }.padding(8).background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text("Keys for all games").font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if linked {
                Picker("Plays", selection: $choice) {
                    Text("Automatic").tag(StrataInputChoice.automatic.rawValue)
                    Text("Keyboard").tag(StrataInputChoice.keyboard.rawValue)
                    Text("Controller").tag(StrataInputChoice.controller.rawValue)
                }.pickerStyle(.segmented)
            }
        }
    }

    private var friend: some View {
        card("Another phone", "person.line.dotted.person.fill", note: coop.linked ? "\(coop.linkedName) is connected." : "A second iPhone becomes a controller.") {
            NavigationLink { StrataCoopView() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "iphone").font(.largeTitle)
                    Image(systemName: coop.linked ? "wifi" : "ellipsis").font(.title3).foregroundStyle(coop.linked ? Color.green : .secondary)
                    Image(systemName: "iphone.gen3").font(.largeTitle).foregroundStyle(coop.linked ? Color.primary : .secondary)
                    Spacer()
                    Text("Co-op Controller").font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    private func give(_ player: Int, to id: String) {
        order = StrataControllerOrder.assign(player == 0 ? nil : player, to: id, in: order)
        LCUtils.appGroupUserDefault.set(order, forKey: StrataControllerOrder.key)
        // Shows on the controller's own lights now; a game gets the order when it opens.
        let real = GCController.controllers().filter { !$0.isSnapshot && $0.vendorName != "Apple Touch Controller" }
        let ids = StrataControllerOrder.ids(real.map { $0.vendorName ?? "Controller" })
        for (index, pad) in real.enumerated() {
            pad.playerIndex = order[ids[index]].flatMap { GCControllerPlayerIndex(rawValue: $0 - 1) } ?? .indexUnset
        }
    }
}
