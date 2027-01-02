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
    private var last: [Double] = []
    /// Mouse movement since the last step, for aiming.
    private var moved = (x: 0.0, y: 0.0)
    private var aiming: Timer?
    private var still = 0
    /// What each game plays with, so that it isn't worked out at every press.
    private var cache: [String: Resolved] = [:]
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
        lockPointer()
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
            input.middleButton?.valueChangedHandler = { [weak self] _, _, pressed in
                MainActor.assumeIsolated { self?.mouseChanged("middle", pressed) }
            }
            // Moving the mouse aims, in games whose layout says so.
            input.mouseMovedHandler = { [weak self] _, x, y in MainActor.assumeIsolated { self?.mouseMoved(Double(x), Double(y)) } }
            input.scroll.valueChangedHandler = { [weak self] _, _, _ in MainActor.assumeIsolated { self?.keyboardAt = Date() } }
        }
    }

    private func keyChanged(_ key: GCKeyCode, _ pressed: Bool) {
        guard let name = Self.name(key) else { return }
        if let capture, pressed { self.capture = nil; capture(name); return }
        keyboardAt = Date()
        if pressed { held.insert(name) } else { held.remove(name) }
        if name.hasSuffix("Control") { lockPointer() }
        send()
    }

    private func mouseChanged(_ name: String, _ pressed: Bool) {
        keyboardAt = Date()
        if pressed { mouse.insert(name) } else { mouse.remove(name) }
        send()
    }

    private func mouseMoved(_ x: Double, _ y: Double) {
        keyboardAt = Date()
        guard resolved().aims, !freed else { return }
        moved = (moved.x + x, moved.y + y)
        guard aiming == nil else { return }
        still = 0
        aiming = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.aimStep() }
        }
    }
    private func aimStep() {
        still = moved.x == 0 && moved.y == 0 ? still + 1 : 0
        send()
        moved = (0, 0)
        // The stick has gone back to the middle: nothing more to do until the mouse moves.
        if still > 3 { aiming?.invalidate(); aiming = nil }
    }
    private func resolved() -> Resolved {
        let game = MultitaskDockManager.shared.frontKey()
        if let known = cache[game ?? ""] { return known }
        let found = Self.resolve(game)
        cache[game ?? ""] = found
        return found
    }
    /// After a setting changed.
    func forget() { cache = [:] }
    /// Holding Control gives the pointer back while the mouse aims.
    private var freed: Bool { held.contains("leftControl") || held.contains("rightControl") }
    /// The pointer is held only while a game is in front and the mouse aims there; Omni's own screens keep it.
    private func lockPointer() {
        let game = mouseConnected && MultitaskDockManager.shared.gameInFront?.appSceneVC?.isAppRunning == true
        StrataPointerLock.set(game && resolved().aims && !freed && UIApplication.shared.applicationState == .active)
    }

    /// Sends what is held now, once a change is made. Nothing is sent while the keyboard is not the one playing.
    private func send() {
        let controller = GCController.controllers().contains { !$0.isSnapshot && $0.vendorName != "Apple Touch Controller" }
        let plays = Self.choice.keyboardPlays(controllerConnected: controller, keyboardUsedLast: keyboardAt >= controllerAt)
        let mode = plays ? "Keyboard & mouse" : "Controller"
        if mode != activeMode { activeMode = mode }
        let use = resolved()
        // Control belongs to the pointer while the mouse aims, and clicks then stay with the pointer.
        let keys = use.aims ? held.subtracting(["leftControl", "rightControl"]) : held
        let bits = plays ? StrataKeyboardMap.buttons(keys: keys, mouse: use.aims && freed ? [] : mouse, map: use.keys, clicks: use.mouse) : 0
        var (left, right) = StrataKeyboardMap.sticks(bits)
        if plays, use.aims {
            let aim = StrataKeyboardMap.aim(dx: moved.x, dy: moved.y, speed: use.speed)
            if aim.x != 0 || aim.y != 0 { right = aim }
        }
        let next = [Double(bits & 0x3f00ffff), left.x, left.y, right.x, right.y]
        guard next != last else { return }
        last = next
        StrataFloatingPad.shared.keyboard(bits & 0x3f00ffff, left: CGPoint(x: left.x, y: left.y), right: CGPoint(x: right.x, y: right.y))
    }

    /// The name of a key, as StrataKeyboardMap reads it.
    private static func name(_ key: GCKeyCode) -> String? { names[Int(key.rawValue)] }
    private static let names: [Int: String] = Dictionary(uniqueKeysWithValues: StrataKeyboardMap.codes.map { ($0.value, $0.key) })

    static let gameKeysKey = "StrataKeyboardGameKeys"
    /// A game's own keys when it has them, else the keys for all games.
    static func saved(for game: String?) -> [String: Int] {
        if let game, let own = gameKeys[game], !own.isEmpty { return own }
        return LCUtils.appGroupUserDefault.dictionary(forKey: keysKey) as? [String: Int] ?? [:]
    }
    static var gameKeys: [String: [String: Int]] { LCUtils.appGroupUserDefault.dictionary(forKey: gameKeysKey) as? [String: [String: Int]] ?? [:] }
    /// `keys` nil: back to the usual ones, or for a game, to the keys of all games.
    static func save(_ keys: [String: Int]?, for game: String?) {
        let store = LCUtils.appGroupUserDefault
        defer { if let game { publish(game) } else { shared.forget() } }
        if let game {
            var all = gameKeys
            all[game] = keys
            store.set(all, forKey: gameKeysKey)
        } else if let keys {
            store.set(keys, forKey: keysKey)
        } else {
            store.removeObject(forKey: keysKey)
        }
    }

    // MARK: Smart layouts
    static let smartKey = "StrataKeySmart", profileKey = "StrataKeyProfile", mouseKey = "StrataMouseSettings", resolvedKey = "StrataKeyboardResolved"
    struct Resolved: Equatable {
        var keys: [String: StrataKeyboardMap.Bit] = StrataKeyboardMap.keys
        var mouse: [String: StrataKeyboardMap.Bit] = StrataKeyboardMap.mouse
        var aims = false
        var speed = 1.0
        /// The layout in use, when it is one for a kind of game.
        var profile: StrataKeyProfiles.Profile?
    }
    static var smart: Bool {
        get { LCUtils.appGroupUserDefault.object(forKey: smartKey) as? Bool ?? true }
        set { LCUtils.appGroupUserDefault.set(newValue, forKey: smartKey) }
    }
    /// "" chooses by the game's name, "common" keeps the keys of all games, else a profile's id.
    static func choice(for game: String) -> String { (LCUtils.appGroupUserDefault.dictionary(forKey: profileKey) as? [String: String])?[game] ?? "" }
    static func choose(_ id: String, for game: String) {
        var all = LCUtils.appGroupUserDefault.dictionary(forKey: profileKey) as? [String: String] ?? [:]
        all[game] = id.isEmpty ? nil : id
        LCUtils.appGroupUserDefault.set(all, forKey: profileKey)
        // A newly chosen layout replaces keys changed by hand before.
        save(nil, for: game)
        publish(game)
    }
    private static func app(_ game: String) -> LCAppModel? { DataManager.shared.model.apps.first { liveBoardAppKey($0) == game } }
    /// The layout made for this game's name, or for Switch games in general.
    static func detected(_ game: String) -> StrataKeyProfiles.Profile? {
        guard let app = app(game) else { return nil }
        if let found = StrataKeyProfiles.detect(app.appInfo.displayName()) { return found.profile }
        let path: String? = app.appInfo.bundlePath()
        let info = path.flatMap { NSDictionary(contentsOfFile: $0 + "/Info.plist") }
        return info?["DMTitleID"] != nil || app.bundleIdentifier.hasPrefix("org.nxnative.") ? StrataKeyProfiles.profile("switch") : nil
    }
    static func mouseSettings(_ game: String?) -> [String: Any] {
        (LCUtils.appGroupUserDefault.dictionary(forKey: mouseKey) as? [String: [String: Any]])?[game ?? ""] ?? [:]
    }
    static func saveMouse(_ settings: [String: Any]?, for game: String?) {
        var all = LCUtils.appGroupUserDefault.dictionary(forKey: mouseKey) as? [String: [String: Any]] ?? [:]
        all[game ?? ""] = settings
        LCUtils.appGroupUserDefault.set(all, forKey: mouseKey)
        if let game { publish(game) } else { shared.forget() }
    }
    static func resolve(_ game: String?) -> Resolved {
        var result = Resolved()
        if let game {
            let chosen = choice(for: game)
            result.profile = chosen.isEmpty ? (smart ? detected(game) : nil) : StrataKeyProfiles.profile(chosen)
        }
        let own = game.flatMap { gameKeys[$0] } ?? [:]
        if !own.isEmpty { result.keys = StrataKeyboardMap.map(saved: own) }
        else if let profile = result.profile { result.keys = profile.keys }
        else { result.keys = StrataKeyboardMap.map(saved: saved(for: nil)) }
        if let profile = result.profile { result.mouse = profile.mouse }
        // In a game the mouse turns the view unless the person says otherwise.
        result.aims = game != nil
        // The mouse as set for all games, then as set for this one.
        var layers = [mouseSettings(game)]
        if result.profile == nil { layers.insert(mouseSettings(nil), at: 0) }
        for settings in layers {
            for button in ["left", "right", "middle"] {
                if let raw = settings[button] as? Int { result.mouse[button] = raw >= 0 ? StrataKeyboardMap.Bit(rawValue: UInt32(raw)) : nil }
            }
            if let aims = settings["aims"] as? Bool { result.aims = aims }
            if let speed = settings["speed"] as? Double { result.speed = min(4, max(0.25, speed)) }
        }
        return result
    }
    /// Written where a game that runs by itself reads it.
    static func publish(_ game: String) {
        let use = resolve(game)
        var all = LCUtils.appGroupUserDefault.dictionary(forKey: resolvedKey) ?? [:]
        all[game] = ["keys": use.keys.mapValues { Int($0.rawValue) }, "mouse": use.mouse.mapValues { Int($0.rawValue) }, "aims": use.aims, "speed": use.speed] as [String: Any]
        LCUtils.appGroupUserDefault.set(all, forKey: resolvedKey)
        shared.forget()
    }
}

/// Asks iPadOS to hold the pointer. Omni's screens are SwiftUI's, so the question is answered for every controller.
@MainActor enum StrataPointerLock {
    static var wanted = false
    private static var ready = false
    static func set(_ on: Bool) {
        guard on != wanted else { return }
        wanted = on
        if !ready {
            ready = true
            if let original = class_getInstanceMethod(UIViewController.self, #selector(getter: UIViewController.prefersPointerLocked)),
               let mine = class_getInstanceMethod(UIViewController.self, #selector(UIViewController.strataPointerLocked)) {
                method_exchangeImplementations(original, mine)
            }
        }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                var controller = window.rootViewController
                while let current = controller { current.setNeedsUpdateOfPrefersPointerLocked(); controller = current.presentedViewController }
            }
        }
    }
}
extension UIViewController {
    @objc func strataPointerLocked() -> Bool { MainActor.assumeIsolated { StrataPointerLock.wanted } }
}
