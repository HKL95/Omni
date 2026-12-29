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
    @AppStorage("StrataResumeAfterSystemClose", store: LCUtils.appGroupUserDefault) private var reopens = false
    @AppStorage("StrataKeepGuestAlive", store: LCUtils.appGroupUserDefault) private var alive = false
    @AppStorage("StrataPauseHidden", store: LCUtils.appGroupUserDefault) private var pauses = false
    @State private var unavailable = false
    var body: some View {
        Form {
            Section {
                StrataPicker("Fingers", selection: $touch, options: StrataReturn.touches, name: StrataReturn.touchTitle)
            } header: { Text("Touch") }
            Section {
                StrataNotedToggle(title: "Home button", note: "If iOS doesn’t use it itself", isOn: $home)
                StrataPicker("Hold for a second", selection: $combo, options: StrataReturn.combos, name: StrataReturn.comboTitle)
                Button("iPhone’s Home button setting") { unavailable = !LCUtils.strataOpenHomeButtonSettings() }
            } header: { Text("Controller") }
            Section {
                StrataNotedToggle(title: "Keep games open", note: "Continue where you left off", isOn: $keepsGames)
                if keepsGames { StrataNotedToggle(title: "Pause games you leave", note: "Faster when several games are open · beta", isOn: $pauses) }
                Toggle("Ask before closing a game", isOn: $confirm)
            } header: { Text("Leaving a game") }
            Section {
                StrataNotedToggle(title: "Keep running app alive", note: "Uses more battery", isOn: $alive)
                Toggle("Reopen app after iOS closes it", isOn: $reopens)
            } header: { Text("In the background") }
        }
        .navigationTitle("Return to Omni").navigationBarTitleDisplayMode(.inline)
        .alert("Couldn’t open that setting", isPresented: $unavailable) { Button("OK") {} } message: { Text("Needs iOS 27 and a connected controller.") }
    }
}
