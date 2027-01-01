import Foundation
import Network
import SwiftUI
import UIKit

extension StrataPadLinkWire {
    static var parameters: NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true; tcp.keepaliveIdle = 4; tcp.keepaliveInterval = 2; tcp.keepaliveCount = 3; tcp.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    /// Reads exactly `count` bytes, or calls back with nil when the link ends first.
    static func read(_ link: NWConnection, _ count: Int, _ body: @escaping (Data?) -> Void) {
        link.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
            guard error == nil, let data = data, data.count == count else { body(nil); return }
            body(data)
        }
    }
}

/// A controller phone that the game phone trusts: it connects again without a code.
struct StrataTrustedPhone: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var added: Date
}

/// A game phone that this phone has paired with: it connects to it again by itself, once the game phone is nearby.
struct StrataSavedHost: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var lastUsed: Date
}

/// Everything the two sides keep between launches, in the app group so every copy of Omni sees the same list.
enum StrataPadStore {
    static let trustedKey = "StrataPadTrusted", savedKey = "StrataPadSavedHosts", tokenKey = "StrataPadToken"
    private static var defaults: UserDefaults { LCUtils.appGroupUserDefault }

    static func trusted() -> [StrataTrustedPhone] { load(trustedKey) }
    static func saveTrusted(_ all: [StrataTrustedPhone]) { store(all, trustedKey) }
    static func saved() -> [StrataSavedHost] { load(savedKey) }
    static func saveSaved(_ all: [StrataSavedHost]) { store(all, savedKey) }

    /// This phone's own identity, made once. It is sent to a game phone, which then knows this phone again.
    static func token() -> [UInt8] {
        if let data = defaults.data(forKey: tokenKey), data.count == StrataPadLinkWire.tokenSize { return [UInt8](data) }
        let made = (0..<StrataPadLinkWire.tokenSize).map { _ in UInt8.random(in: 0...255) }
        defaults.set(Data(made), forKey: tokenKey)
        return made
    }
    /// Marks this iPhone's own announcement, so it never lists itself. It says nothing else and opens nothing.
    static func own() -> String {
        if let saved = defaults.string(forKey: "StrataPadSelf") { return saved }
        let made = UUID().uuidString
        defaults.set(made, forKey: "StrataPadSelf")
        return made
    }
    static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    private static func load<T: Decodable>(_ key: String) -> [T] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([T].self, from: $0) } ?? []
    }
    private static func store<T: Encodable>(_ value: [T], _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}

/// The game phone: accepts controllers while `onKey` is on. A trusted controller connects with no code; a new one types
/// the code. It tells the controller about once a second that it is there, and whether a game is open.
@available(iOS 16.0, *)
@MainActor final class StrataPadHost: ObservableObject {
    static let shared = StrataPadHost()
    nonisolated static let onKey = "StrataPadHostOn", codeKey = "StrataPadHostCode"
    private static var defaults: UserDefaults { LCUtils.appGroupUserDefault }

    @Published private(set) var code = ""
    @Published private(set) var linked = false
    @Published private(set) var linkedName = ""
    @Published private(set) var trusted: [StrataTrustedPhone] = []
    private var linkedId: String?
    private var listener: NWListener?
    private var ready = false
    private var watchingApp = false
    private var link: NWConnection?
    /// Connections that have not said who they are yet. They never disturb the controller that is playing.
    private var pending: [NWConnection] = []
    private var lastFrame = Date.distantPast
    private var watch: Timer?
    private var beats = 0
    private var driving = false
    /// Wrong codes in a row. After five, nothing connects for five minutes: four digits can't be guessed on a network.
    private var wrongCodes = 0
    private var lockedUntil = Date.distantPast

    /// Listening because a paired controller may want to join the open game. Not saved.
    private var automatic = false
    private var declined = false
    private var closing: DispatchWorkItem?
    var on: Bool { Self.defaults.bool(forKey: Self.onKey) || automatic }

    /// A paired controller needs no switch: Omni listens while a game is open, and stops a minute after the last one closes.
    func gameOpened(_ open: Bool) {
        closing?.cancel(); closing = nil
        if open {
            guard !automatic, !declined, !StrataPadStore.trusted().isEmpty else { return }
            automatic = true
            apply()
        } else if automatic {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolatedCompat { self?.automatic = false; self?.apply() }
            }
            closing = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: work)
        }
    }

    /// The switch in the floating controller and the handle.
    func toggle() {
        objectWillChange.send()
        if on {
            Self.defaults.set(false, forKey: Self.onKey); automatic = false; declined = true
        } else {
            Self.defaults.set(true, forKey: Self.onKey); declined = false
        }
        apply()
    }

    /// Called when the switch changes, when Omni starts, and when Omni comes back to the front.
    func apply() {
        // A controller screen that was open when Omni closed comes back, even when this phone accepts no controllers.
        StrataPadClient.shared.start()
        watchApp()
        guard on else { stop(); return }
        if let saved = Self.defaults.string(forKey: Self.codeKey), saved.count == StrataPadLinkWire.codeSize {
            code = saved
        } else {
            code = String(Int.random(in: 1000...9999))
            Self.defaults.set(code, forKey: Self.codeKey)
        }
        trusted = StrataPadStore.trusted()
        if listener == nil { start() }
    }

    /// Takes a controller off the trusted list. Its connection, if it is playing now, ends.
    func forget(_ phone: StrataTrustedPhone) {
        StrataPadStore.saveTrusted(StrataPadStore.trusted().filter { $0.id != phone.id })
        trusted = StrataPadStore.trusted()
        if linkedId == phone.id { endLink() }
    }

    /// iOS closes a listener while Omni is in the background. It is opened again on return.
    private func watchApp() {
        guard !watchingApp else { return }
        watchingApp = true
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolatedCompat {
                guard let self, !self.ready else { return }
                self.listener?.cancel(); self.listener = nil
                self.apply()
            }
        }
    }

    private func start() {
        do {
            let listener = try NWListener(using: StrataPadLinkWire.parameters)
            listener.service = NWListener.Service(name: nil, type: StrataPadLinkWire.type, txtRecord: NWTXTRecord(["o": StrataPadStore.own()]))
            listener.newConnectionHandler = { [weak self] link in
                MainActor.assumeIsolatedCompat { self?.arrived(link) }
            }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                MainActor.assumeIsolatedCompat {
                    guard let self, let listener, listener === self.listener else { return }
                    switch state {
                    case .ready: self.ready = true
                    case .failed:
                        self.ready = false
                        listener.cancel(); self.listener = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolatedCompat { self.apply() } }
                    default: break
                    }
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            listener = nil
        }
    }

    private func stop() {
        listener?.cancel(); listener = nil; ready = false
        pending.forEach { $0.cancel() }; pending = []
        endLink()
    }

    /// Ends the controller's connection here and lets go of its buttons.
    private func endLink() {
        let was = link != nil
        link?.cancel(); link = nil
        linked = false; linkedName = ""; linkedId = nil
        watch?.invalidate(); watch = nil
        releaseGame()
        if was { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func arrived(_ new: NWConnection) {
        guard lockedUntil <= Date() else { new.cancel(); return }
        pending.append(new)
        new.stateUpdateHandler = { [weak self, weak new] state in
            MainActor.assumeIsolatedCompat {
                switch state {
                case .failed, .cancelled: self?.dropped(new)
                default: break
                }
            }
        }
        new.start(queue: .main)
        // One that never says who it is is closed.
        DispatchQueue.main.asyncAfter(deadline: .now() + StrataPadLinkPolicy.connectLimit) { [weak self, weak new] in
            MainActor.assumeIsolatedCompat {
                guard let self, let new, self.pending.contains(where: { $0 === new }) else { return }
                new.cancel()
            }
        }
        StrataPadLinkWire.read(new, StrataPadLinkWire.helloSize) { [weak self, weak new] data in
            MainActor.assumeIsolatedCompat {
                guard let self = self, let new = new else { return }
                guard let data, let hello = StrataPadLinkWire.parseHello(data) else { new.cancel(); return }
                let id = StrataPadStore.hex(hello.token)
                let known = StrataPadStore.trusted().contains { $0.id == id }
                guard known || hello.code == self.code else { self.refuse(new, code: hello.code); return }
                self.wrongCodes = 0
                self.readName(new, id: id)
            }
        }
    }

    private func refuse(_ new: NWConnection, code: String) {
        // 0000 is what a phone sends when it expects to be trusted: it is never a code, so it is not a guess.
        if code != "0000" {
            wrongCodes += 1
            if wrongCodes >= 5 { wrongCodes = 0; lockedUntil = Date().addingTimeInterval(300) }
        }
        answer(new, StrataPadLinkWire.refused)
    }

    private func answer(_ new: NWConnection, _ byte: UInt8) {
        new.send(content: Data([byte]), completion: .contentProcessed { [weak new] _ in new?.cancel() })
    }

    /// The controller's name follows its hello: one length byte, then the name.
    private func readName(_ new: NWConnection, id: String) {
        StrataPadLinkWire.read(new, 1) { [weak self, weak new] lengthData in
            MainActor.assumeIsolatedCompat {
                guard let self = self, let new = new, let lengthData, let length = lengthData.first else { return }
                if length == 0 { self.accepted(new, id: id, name: "Controller"); return }
                StrataPadLinkWire.read(new, StrataPadLinkWire.nameLength(length)) { [weak self, weak new] nameData in
                    MainActor.assumeIsolatedCompat {
                        guard let self = self, let new = new else { return }
                        let name = nameData.map(StrataPadLinkWire.name).flatMap { $0.isEmpty ? nil : $0 } ?? "Controller"
                        self.accepted(new, id: id, name: name)
                    }
                }
            }
        }
    }

    private func accepted(_ new: NWConnection, id: String, name: String) {
        // One controller at a time: another phone can't push out one that is playing. The same phone replaces itself.
        if link != nil, linkedId != id, Date().timeIntervalSince(lastFrame) < 3 { answer(new, StrataPadLinkWire.busy); return }
        endLink()
        pending.removeAll { $0 === new }
        link = new
        var all = StrataPadStore.trusted()
        if let index = all.firstIndex(where: { $0.id == id }) { all[index].name = name } else { all.append(StrataTrustedPhone(id: id, name: name, added: Date())) }
        StrataPadStore.saveTrusted(all)
        trusted = all
        new.send(content: Data([StrataPadLinkWire.accepted]), completion: .contentProcessed { _ in })
        linked = true
        linkedName = name
        linkedId = id
        lastFrame = Date()
        // The game phone may be played with the controller alone, so it must not lock.
        UIApplication.shared.isIdleTimerDisabled = true
        beat()
        startWatch()
        frames(new)
    }

    private func frames(_ link: NWConnection) {
        StrataPadLinkWire.read(link, StrataPadLinkWire.frameSize) { [weak self, weak link] data in
            MainActor.assumeIsolatedCompat {
                guard let self = self, let link = link, link === self.link else { return }
                guard let data, let frame = StrataPadLinkWire.decode(data) else { self.dropped(link); return }
                var state = StrataFloatingPadState()
                state.buttons = frame.buttons; state.left = frame.left; state.right = frame.right
                self.lastFrame = Date()
                self.driving = true
                StrataFloatingPad.shared.remote(state)
                self.frames(link)
            }
        }
    }

    /// Says "I'm here", and whether a game is open.
    private func beat() {
        let playing = MultitaskDockManager.shared.gameInFront?.appSceneVC?.isAppRunning == true
        link?.send(content: Data([playing ? StrataPadLinkWire.playing : StrataPadLinkWire.waiting]), completion: .contentProcessed { _ in })
    }

    private func startWatch() {
        watch?.invalidate()
        beats = 0
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolatedCompat {
                guard let self = self else { return }
                let quiet = Date().timeIntervalSince(self.lastFrame)
                if quiet > 6 { self.endLink(); return }
                if self.driving, quiet > 1 { self.releaseGame() }
                self.beats += 1
                if self.beats % 4 == 0 { self.beat() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }

    private func dropped(_ closed: NWConnection?) {
        guard let closed = closed else { return }
        pending.removeAll { $0 === closed }
        guard closed === link else { return }
        endLink()
    }

    private func releaseGame() {
        guard driving else { return }
        driving = false
        StrataFloatingPad.shared.remote(nil)
    }
}

/// What the controller phone is doing, in words the person can act on.
enum StrataPadStatus: Equatable {
    case off, searching, connecting, waiting, playing, refused, busy

    var text: String {
        switch self {
        case .off: return "Off"
        case .searching: return "Looking for the game phone…"
        case .connecting: return "Connecting…"
        case .waiting: return "Connected. Open a game on the game phone."
        case .playing: return "Connected. You are player 2."
        case .refused: return "Not accepted. Exit and pair again."
        case .busy: return "Another controller is playing."
        }
    }
    var connected: Bool { self == .waiting || self == .playing }
}

/// The controller phone. While `target` is set the controller screen is open, and it stays connected to that game
/// phone: it finds it, connects, notices when it goes quiet, and connects again, until Exit is tapped.
@available(iOS 16.0, *)
@MainActor final class StrataPadClient: ObservableObject {
    static let shared = StrataPadClient()
    struct Host: Identifiable, Equatable {
        let id: String
        let name: String
        let endpoint: NWEndpoint
    }
    private static let targetKey = "StrataPadControllerHost"

    /// Game phones found around this one right now.
    @Published private(set) var hosts: [Host] = []
    /// Game phones this phone has paired with.
    @Published private(set) var saved: [StrataSavedHost] = []
    /// The game phone whose controller screen is open.
    @Published private(set) var target: StrataSavedHost?
    @Published private(set) var status = StrataPadStatus.off
    /// The name of the game phone being paired with, while that is going on.
    @Published private(set) var pairing = ""
    @Published private(set) var pairFailed = false
    /// iOS does not let Omni look for phones on this network.
    @Published private(set) var blocked = false
    var linked: Bool { status.connected }

    private var started = false
    private var browser: NWBrowser?
    private var link: NWConnection?
    private var latest = StrataFloatingPadState()
    private var timer: Timer?
    private var connectingSince: Date?
    private var lastHeard = Date.distantPast
    private var searchingSince = Date()
    private var retryAt = Date.distantPast

    /// At launch: loads the saved game phones, and opens the controller screen again if it was open.
    func start() {
        guard !started else { return }
        started = true
        saved = StrataPadStore.saved()
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolatedCompat {
                guard let self, self.target != nil || self.browser != nil else { return }
                self.retryAt = .distantPast
                self.searchAgain()
            }
        }
        let id = LCUtils.appGroupUserDefault.string(forKey: Self.targetKey)
        guard let host = saved.first(where: { $0.id == id }) else { return }
        // The window is not there yet at launch.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolatedCompat { self?.open(host) }
        }
    }

    func browse() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: StrataPadLinkWire.type, domain: nil), using: StrataPadLinkWire.parameters)
        let own = StrataPadStore.own()
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolatedCompat {
                guard let self else { return }
                self.hosts = results.compactMap { result in
                    guard case let .service(name, _, _, _) = result.endpoint else { return nil }
                    if case let .bonjour(record) = result.metadata, record.dictionary["o"] == own { return nil }
                    return Host(id: name, name: name, endpoint: result.endpoint)
                }.sorted { $0.name < $1.name }
                self.tick()
            }
        }
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            MainActor.assumeIsolatedCompat {
                guard let self, let browser, browser === self.browser else { return }
                switch state {
                case .ready: self.blocked = false
                case .waiting: self.blocked = true
                case .failed: self.searchAgain()
                default: break
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
        searchingSince = Date()
    }

    private func searchAgain() {
        browser?.cancel(); browser = nil
        hosts = []
        browse()
    }

    /// The page closed. An open controller screen keeps searching.
    func stopBrowsing() {
        guard target == nil, pairing.isEmpty else { return }
        browser?.cancel(); browser = nil
        hosts = []
    }

    /// Opens the controller screen for a saved game phone.
    func open(_ host: StrataSavedHost) {
        endLink()
        target = host
        status = .searching
        retryAt = .distantPast
        LCUtils.appGroupUserDefault.set(host.id, forKey: Self.targetKey)
        UIApplication.shared.isIdleTimerDisabled = true
        quiet(true)
        browse()
        startTimer()
        StrataFloatingPad.shared.linkChanged()
        tick()
    }

    /// Exit: closes the controller screen. The pairing stays, for next time.
    func close() {
        guard target != nil else { return }
        endLink()
        target = nil
        status = .off
        LCUtils.appGroupUserDefault.removeObject(forKey: Self.targetKey)
        UIApplication.shared.isIdleTimerDisabled = false
        quiet(false)
        stopTimer()
        StrataFloatingPad.shared.linkChanged()
    }

    /// Behind the controller screen, Omni rests: no music, videos or moving backgrounds.
    private func quiet(_ on: Bool) {
        StrataGameSounds.shared.hush("coop", on)
        NotificationCenter.default.post(name: on ? LiveBoardControllerInput.pauseNotification : LiveBoardControllerInput.resumeNotification, object: nil)
    }

    /// The first time, with the code shown on the game phone.
    func pair(_ host: Host, code: String) {
        pairFailed = false
        pairing = host.name
        startTimer()
        connect(to: host, code: code)
    }

    /// Takes a game phone off the saved list.
    func forget(_ host: StrataSavedHost) {
        if target?.id == host.id { close() }
        var all = StrataPadStore.saved()
        all.removeAll { $0.id == host.id }
        StrataPadStore.saveSaved(all)
        saved = all
    }

    /// Sends the controller's state. A repeat every quarter second keeps the game phone sure this phone is still there.
    func send(_ state: StrataFloatingPadState) {
        latest = state
        guard linked, let link = link else { return }
        // The floating controller's "open" bit stays here: the game phone adds its own.
        let data = StrataPadLinkWire.frame(buttons: state.buttons & ~StrataSharedActive, left: state.left, right: state.right)
        link.send(content: data, completion: .contentProcessed { [weak self, weak link] error in
            guard error != nil else { return }
            MainActor.assumeIsolatedCompat { if let link { self?.failed(link) } }
        })
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolatedCompat {
                guard let self else { return }
                if self.linked { self.send(self.latest) }
                self.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        guard target == nil, pairing.isEmpty else { return }
        timer?.invalidate(); timer = nil
    }

    /// Does what StrataPadLinkPolicy says is next.
    private func tick() {
        guard target != nil || !pairing.isEmpty else { return }
        let found = hosts.first { $0.id == target?.id }
        let state = StrataPadLinkPolicy.State(wanted: target != nil && status != .refused, linked: linked,
                                              connectingFor: connectingSince.map { Date().timeIntervalSince($0) },
                                              quietFor: Date().timeIntervalSince(lastHeard), retryIn: retryAt.timeIntervalSinceNow,
                                              found: found != nil, searchingFor: Date().timeIntervalSince(searchingSince))
        switch StrataPadLinkPolicy.next(state) {
        case .connect: if let found { connect(to: found, code: nil) }
        case .giveUp, .lost: if let link { failed(link) }
        case .searchAgain: searchAgain()
        case .nothing: break
        }
    }

    /// A code is needed only the first time; a saved game phone already knows this phone.
    private func connect(to host: Host, code: String?) {
        endLink()
        guard let hello = StrataPadLinkWire.hello(code: code ?? "0000", token: StrataPadStore.token()) else { return }
        let link = NWConnection(to: host.endpoint, using: StrataPadLinkWire.parameters)
        self.link = link
        connectingSince = Date()
        if target != nil { status = .connecting }
        link.stateUpdateHandler = { [weak self, weak link] state in
            MainActor.assumeIsolatedCompat {
                guard let self = self, let link = link, link === self.link else { return }
                switch state {
                case .ready:
                    let me = UIDevice.current.name
                    link.send(content: hello + StrataPadLinkWire.nameField(me), completion: .contentProcessed { _ in })
                    StrataPadLinkWire.read(link, 1) { [weak self, weak link] data in
                        MainActor.assumeIsolatedCompat {
                            guard let self = self, let link = link, link === self.link else { return }
                            self.answered(data?.first, host: host, link: link)
                        }
                    }
                case .failed:
                    self.failed(link)
                default:
                    break
                }
            }
        }
        link.start(queue: .main)
    }

    private func answered(_ byte: UInt8?, host: Host, link: NWConnection) {
        switch byte {
        case StrataPadLinkWire.accepted:
            connectingSince = nil
            lastHeard = Date()
            let entry = remember(host)
            let pairedNow = !pairing.isEmpty
            pairing = ""
            if pairedNow || target == nil {
                target = entry
                LCUtils.appGroupUserDefault.set(entry.id, forKey: Self.targetKey)
                UIApplication.shared.isIdleTimerDisabled = true
                quiet(true)
                startTimer()
            }
            status = .waiting
            listen(link)
            StrataFloatingPad.shared.linkChanged()
        case StrataPadLinkWire.refused:
            endLink()
            if !pairing.isEmpty { pairing = ""; pairFailed = true; stopTimer() } else { status = .refused }
        case StrataPadLinkWire.busy:
            endLink()
            retryAt = Date().addingTimeInterval(5)
            if !pairing.isEmpty { pairing = ""; pairFailed = true; stopTimer() } else { status = .busy }
        default:
            failed(link)
        }
    }

    /// The game phone's "I'm here", about once a second. The link ending shows up here at once.
    private func listen(_ link: NWConnection) {
        link.receive(minimumIncompleteLength: 1, maximumLength: 64) { [weak self, weak link] data, _, ended, error in
            MainActor.assumeIsolatedCompat {
                guard let self, let link, link === self.link else { return }
                if let byte = data?.last {
                    self.lastHeard = Date()
                    let next: StrataPadStatus = byte == StrataPadLinkWire.playing ? .playing : .waiting
                    if next != self.status { self.status = next }
                }
                if ended || error != nil { self.failed(link) } else { self.listen(link) }
            }
        }
    }

    /// Adds a game phone to the saved list, or moves it to the top.
    private func remember(_ host: Host) -> StrataSavedHost {
        let entry = StrataSavedHost(id: host.id, name: host.name, lastUsed: Date())
        var all = StrataPadStore.saved()
        all.removeAll { $0.id == host.id }
        all.insert(entry, at: 0)
        StrataPadStore.saveSaved(all)
        saved = all
        return entry
    }

    /// Clears the link on this phone only.
    private func endLink() {
        link?.cancel(); link = nil
        connectingSince = nil
        latest = StrataFloatingPadState()
        if status.connected || status == .connecting { status = .searching }
    }

    /// The link failed to open, or ended. The controller screen stays, and another try follows.
    private func failed(_ closed: NWConnection) {
        guard closed === link else { return }
        let wasPairing = !pairing.isEmpty
        endLink()
        retryAt = Date().addingTimeInterval(1.5)
        if wasPairing { pairing = ""; pairFailed = true; stopTimer() }
    }
}
