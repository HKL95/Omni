import GameController
import SwiftUI

/// Magic Keyboard and mouse on iPad: their presses play the game in front, as a controller's buttons do.
@available(iOS 16.0, *)
@MainActor final class StrataKeyboardInput: ObservableObject {
    static let shared = StrataKeyboardInput()
    static let choiceKey = "StrataInputChoice", keysKey = "StrataKeyboardKeys", playerKey = "StrataKeyboardPlayer"

    @Published private(set) var keyboardConnected = false
    @Published private(set) var mouseConnected = false
    private var held: Set<String> = []
    private var mouse: Set<String> = []
    private var last: UInt32 = 0
    private var started = false
    /// When the keyboard, mouse or a controller was last used: Automatic plays whichever was used last.
    private var keyboardAt = Date.distantPast
    private var controllerAt = Date.distantPast
    private var timer: Timer?
    /// Set while a button waits for its new key: the next key goes here instead of the game.
    var capture: ((String) -> Void)?
    /// What plays now, for the settings page.
    @Published private(set) var activeMode = ""

    static var choice: StrataInputChoice {
        StrataInputChoice(rawValue: LCUtils.appGroupUserDefault.string(forKey: choiceKey) ?? "") ?? .automatic
    }

    /// At launch: listens for a keyboard or mouse, now or when one is connected.
    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        for name in [Notification.Name.GCKeyboardDidConnect, .GCKeyboardDidDisconnect, .GCMouseDidConnect, .GCMouseDidDisconnect] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.attach() }
            }
        }
        attach()
        // Reads the controllers only: it never takes over a game's own handlers.
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    /// A controller counts as used when a button is pressed or a stick or the pad is pushed.
    private func tick() {
        guard keyboardConnected else { return }
        for pad in GCController.controllers() where !pad.isSnapshot && pad.vendorName != "Apple Touch Controller" {
            guard let gamepad = pad.extendedGamepad else { continue }
            let pressed = [gamepad.buttonA, gamepad.buttonB, gamepad.buttonX, gamepad.buttonY].contains { $0.isPressed }
                || [gamepad.leftThumbstick, gamepad.rightThumbstick].contains { abs($0.xAxis.value) > 0.25 || abs($0.yAxis.value) > 0.25 }
                || abs(gamepad.dpad.xAxis.value) > 0.25 || abs(gamepad.dpad.yAxis.value) > 0.25
            if pressed { controllerAt = Date() }
        }
        send()
    }

    private func attach() {
        keyboardConnected = GCKeyboard.coalesced != nil
        mouseConnected = GCMouse.current != nil
        if let input = GCKeyboard.coalesced?.keyboardInput {
            input.keyChangedHandler = { [weak self] _, _, key, pressed in
                MainActor.assumeIsolated { self?.keyChanged(key, pressed) }
            }
        }
        if let input = GCMouse.current?.mouseInput {
            input.leftButton.valueChangedHandler = { [weak self] _, _, pressed in
                MainActor.assumeIsolated { self?.mouseChanged("left", pressed) }
            }
            input.rightButton?.valueChangedHandler = { [weak self] _, _, pressed in
                MainActor.assumeIsolated { self?.mouseChanged("right", pressed) }
            }
            // Moving or scrolling the mouse counts as using it.
            input.mouseMovedHandler = { [weak self] _, _, _ in MainActor.assumeIsolated { self?.keyboardAt = Date() } }
            input.scroll.valueChangedHandler = { [weak self] _, _, _ in MainActor.assumeIsolated { self?.keyboardAt = Date() } }
        }
    }

    private func keyChanged(_ key: GCKeyCode, _ pressed: Bool) {
        guard let name = Self.name(key) else { return }
        if let capture, pressed { self.capture = nil; capture(name); return }
        keyboardAt = Date()
        if pressed { held.insert(name) } else { held.remove(name) }
        send()
    }

    private func mouseChanged(_ name: String, _ pressed: Bool) {
        keyboardAt = Date()
        if pressed { mouse.insert(name) } else { mouse.remove(name) }
        send()
    }

    /// Sends what is held now, once a change is made. Nothing is sent while the keyboard is not the one playing.
    private func send() {
        let controller = GCController.controllers().contains { !$0.isSnapshot && $0.vendorName != "Apple Touch Controller" }
        let plays = Self.choice.keyboardPlays(controllerConnected: controller, keyboardUsedLast: keyboardAt >= controllerAt)
        let mode = plays ? "Keyboard & mouse" : "Controller"
        if mode != activeMode { activeMode = mode }
        let own = LCUtils.appGroupUserDefault.dictionary(forKey: Self.keysKey) as? [String: Int] ?? [:]
        let bits = plays ? StrataKeyboardMap.buttons(keys: held, mouse: mouse, map: StrataKeyboardMap.map(saved: own)) : 0
        guard bits != last else { return }
        last = bits
        StrataFloatingPad.shared.keyboard(bits)
    }

    /// The name of a key, as StrataKeyboardMap reads it.
    private static func name(_ key: GCKeyCode) -> String? {
        switch key {
        case .upArrow: return "upArrow"
        case .downArrow: return "downArrow"
        case .leftArrow: return "leftArrow"
        case .rightArrow: return "rightArrow"
        case .returnOrEnter: return "returnOrEnter"
        case .escape: return "escape"
        case .tab: return "tab"
        case .spacebar: return "spacebar"
        case .keyW: return "w"
        case .keyA: return "a"
        case .keyS: return "s"
        case .keyD: return "d"
        case .keyZ: return "z"
        case .keyX: return "x"
        case .keyC: return "c"
        case .keyV: return "v"
        case .keyJ: return "j"
        case .keyK: return "k"
        case .keyU: return "u"
        case .keyI: return "i"
        case .keyQ: return "q"
        case .keyE: return "e"
        case .keyR: return "r"
        case .keyB: return "b"
        case .keyF: return "f"
        case .keyG: return "g"
        case .keyH: return "h"
        case .keyL: return "l"
        case .keyM: return "m"
        case .keyN: return "n"
        case .keyO: return "o"
        case .keyP: return "p"
        case .keyT: return "t"
        case .keyY: return "y"
        case .leftShift: return "leftShift"
        default: return nil
        }
    }
}

/// Settings › Keyboard & Mouse: which one plays, what is connected, and which key is which button.
@available(iOS 16.0, *)
struct StrataKeyboardSettingsView: View {
    @AppStorage(StrataKeyboardInput.choiceKey, store: LCUtils.appGroupUserDefault) private var choice = StrataInputChoice.automatic.rawValue
    @ObservedObject private var input = StrataKeyboardInput.shared

    var body: some View {
        Form {
            Section {
                Picker("Plays", selection: $choice) {
                    Text("Automatic").tag(StrataInputChoice.automatic.rawValue)
                    Text("Keyboard & mouse").tag(StrataInputChoice.keyboard.rawValue)
                    Text("Controller").tag(StrataInputChoice.controller.rawValue)
                }
            } footer: {
                Text("Automatic switches to whichever you used last: a controller, or the keyboard and mouse.")
            }
            Section {
                if choice == StrataInputChoice.automatic.rawValue, !input.activeMode.isEmpty {
                    Label("Now playing with \(input.activeMode)", systemImage: "gamecontroller").foregroundStyle(.blue)
                }
                Label(input.keyboardConnected ? "Keyboard connected" : "No keyboard", systemImage: "keyboard")
                    .foregroundStyle(input.keyboardConnected ? Color.primary : Color.secondary)
                Label(input.mouseConnected ? "Mouse connected" : "No mouse", systemImage: "computermouse")
                    .foregroundStyle(input.mouseConnected ? Color.primary : Color.secondary)
            } header: { Text("Connected") }
            Section {
                Label("Arrow keys or W A S D: move", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                Label("Z or J: A        X or K: B", systemImage: "a.circle")
                Label("C or U: X        V or I: Y", systemImage: "x.circle")
                Label("Q / E: L1 / R1    Tab / R: L2 / R2", systemImage: "l.button.roundedbottom.horizontal")
                Label("Enter: Options    Escape: Menu", systemImage: "line.3.horizontal")
                Label("Mouse left: A    right: B", systemImage: "computermouse")
            } header: { Text("Keys") } footer: {
                Text("The mouse moves no sticks yet. Keys work in games that read a controller.")
            }
        }
        .navigationTitle("Keyboard & Mouse").navigationBarTitleDisplayMode(.inline)
    }
}
