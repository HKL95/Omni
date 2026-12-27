import SwiftUI
import GameController

/// How to get back to Omni from a running game. The same keys are read by StrataGuestControls.m.
enum StrataReturn {
    static let touchKey = "StrataReturnTouch", homeKey = "StrataReturnHomeButton", comboKey = "StrataReturnCombo", confirmKey = "StrataReturnConfirm"
    static let touches = ["three", "threeDouble", "four", "off"]
    static let combos = ["menuOptions", "shoulders", "off"]
    static var homeButton: Bool { LCUtils.appGroupUserDefault.object(forKey: homeKey) as? Bool ?? true }
    static func touchTitle(_ id: String) -> String {
        switch id { case "four": return "Four-finger tap"; case "threeDouble": return "Three-finger double tap"; case "off": return "Off"; default: return "Three-finger tap" }
    }
    static func comboTitle(_ id: String) -> String {
        switch id { case "shoulders": return "L1 + R1 + Menu"; case "off": return "Off"; default: return "Menu + Options" }
    }
}

struct StrataReturnSettings: View {
    @AppStorage(StrataReturn.touchKey, store: LCUtils.appGroupUserDefault) private var touch = "three"
    @AppStorage(StrataReturn.homeKey, store: LCUtils.appGroupUserDefault) private var home = true
    @AppStorage(StrataReturn.comboKey, store: LCUtils.appGroupUserDefault) private var combo = "menuOptions"
    @AppStorage(StrataReturn.confirmKey, store: LCUtils.appGroupUserDefault) private var confirm = true
    @AppStorage("StrataSeamlessSwitching", store: LCUtils.appGroupUserDefault) private var keepsGames = true
    @State private var unavailable = false
    var body: some View {
        Form {
            Section {
                StrataPicker("Fingers", selection: $touch, options: StrataReturn.touches, name: StrataReturn.touchTitle)
            } header: { Text("Touch") } footer: { Text("Works anywhere in a game. A change applies the next time a game opens.") }
            Section {
                Toggle("Home button", isOn: $home)
                StrataPicker("Hold for a second", selection: $combo, options: StrataReturn.combos, name: StrataReturn.comboTitle)
                Button("iPhone’s Home button setting") { unavailable = !LCUtils.strataOpenHomeButtonSettings() }
            } header: { Text("Controller") } footer: { Text("iOS can keep the Home button for itself. If it still opens something else, change it in iPhone Settings › General › Game Controller, or hold the buttons above instead.") }
            Section {
                Toggle("Keep games open", isOn: $keepsGames)
                Toggle("Ask before closing a game", isOn: $confirm)
            } footer: { Text("Kept open, a game waits behind Omni and continues where you left it. Close it from its menu with Close Game. Games that can’t be kept open, such as HostJIT or Classic Mode, close when you return, so unsaved progress is lost.") }
        }
        .navigationTitle("Return to Omni").navigationBarTitleDisplayMode(.inline)
        .alert("Couldn’t open that setting", isPresented: $unavailable) { Button("OK") {} } message: { Text("It needs iOS 27 and a connected controller. You can also open iPhone Settings › General › Game Controller.") }
    }
}
