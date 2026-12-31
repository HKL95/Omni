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

    var body: some View {
        Form {
            Section {
                if pads.isEmpty { Label("No controller connected", systemImage: "gamecontroller").foregroundStyle(.secondary) }
                ForEach(pads) { pad in row(pad) }
            } header: { Text("Controllers") } footer: {
                Text("Press a button to see which one it is. Reopen a game after changing players. A game that picks players by who presses first ignores this. To change a controller’s own buttons, use iOS Settings › General › Game Controller.")
            }
            // One place for what every game uses. A game's own are under Game Design › Controller.
            Section {
                NavigationLink { StrataCommonLayoutView() } label: { Label("On-screen layout", systemImage: "rectangle.and.hand.point.up.left.filled") }
                NavigationLink { StrataKeyMapView() } label: { Label("Keyboard keys", systemImage: "keyboard") }
            } header: { Text("Layout & keys, all games") } footer: {
                Text("A game can have its own of each: open the game’s menu, Game Design, Controller.")
            }
            Section {
                if keyboard.keyboardConnected || keyboard.mouseConnected {
                    playerPicker(keyboard.keyboardConnected ? "Keyboard & mouse" : "Mouse", symbol: "keyboard", $keyboardPlayer)
                    Picker("Plays", selection: $choice) {
                        Text("Automatic").tag(StrataInputChoice.automatic.rawValue)
                        Text("Keyboard & mouse").tag(StrataInputChoice.keyboard.rawValue)
                        Text("Controller").tag(StrataInputChoice.controller.rawValue)
                    }
                } else {
                    Label("No keyboard or mouse", systemImage: "keyboard").foregroundStyle(.secondary)
                }
            } header: { Text("Keyboard & mouse") } footer: {
                Text("Automatic switches to whichever you used last.")
            }
            Section {
                if coop.linked {
                    playerPicker(coop.linkedName, symbol: "iphone.gen3", $coopPlayer)
                } else {
                    Label("No phone connected", systemImage: "iphone.slash").foregroundStyle(.secondary)
                }
                NavigationLink { StrataCoopView() } label: { Label("Co-op Controller", systemImage: "person.2") }
            } header: { Text("Another phone") }
            Section {
                Picker("Show it", selection: $onScreen) {
                    Text("Automatic").tag("auto")
                    Text("Always").tag("always")
                    Text("Never").tag("never")
                }.pickerStyle(.segmented)
            } header: { Text("On-screen controller") } footer: {
                Text(onScreen == "always" ? "Shown in games even with controllers connected, so one more person can play on this screen. Reopen a game after changing."
                     : onScreen == "never" ? "Shown only when you ask for it from the handle."
                     : "Shown when a co-op controller joins and no other controller is connected, or when you switched the floating controller on.")
            }
        }
        .navigationTitle("Controllers").navigationBarTitleDisplayMode(.inline)
        .onAppear { pads = Self.read() }
        .onReceive(clock) { _ in
            let now = Self.read()
            if now != pads { pads = now }
        }
    }

    private func row(_ pad: Pad) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "gamecontroller.fill")
                .foregroundStyle(pad.pressed ? Color.white : Color.primary)
                .frame(width: 34, height: 34)
                .background(pad.pressed ? Color.green : Color(.secondarySystemFill), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: pad.name)
                if let battery = pad.battery { Text("\(battery)% battery").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Picker("Player", selection: Binding(get: { order[pad.id] ?? 0 }, set: { give($0, to: pad.id) })) {
                Text("Auto").tag(0)
                ForEach(1...4, id: \.self) { Text("Player \($0)").tag($0) }
            }
            .labelsHidden().pickerStyle(.menu)
        }
    }

    private func playerPicker(_ name: String, symbol: String, _ player: Binding<Int>) -> some View {
        HStack {
            Label { Text(verbatim: name) } icon: { Image(systemName: symbol) }
            Spacer()
            Picker("Player", selection: player) {
                Text("Player 1").tag(1)
                Text("Player 2").tag(2)
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 170)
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
