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
    static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    private static func load<T: Decodable>(_ key: String) -> [T] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([T].self, from: $0) } ?? []
    }
    private static func store<T: Encodable>(_ value: [T], _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}

/// The game phone: accepts controllers while `onKey` is on. A trusted controller connects with no code; a new one types the code.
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
    private var link: NWConnection?
    private var lastFrame = Date.distantPast
    private var watch: Timer?
    private var driving = false
    /// Wrong codes in a row. After five, nothing connects for five minutes: four digits can't be guessed on a network.
    private var wrongCodes = 0
    private var lockedUntil = Date.distantPast

    /// Called when the switch changes, when a game starts, and when Omni starts.
    func apply() {
        // A saved game phone connects by itself, even when this phone accepts no controllers.
        StrataPadClient.shared.start()
        guard Self.defaults.bool(forKey: Self.onKey) else { stop(); return }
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

    private func start() {
        do {
            let listener = try NWListener(using: StrataPadLinkWire.parameters)
            listener.service = NWListener.Service(name: nil, type: StrataPadLinkWire.type)
            listener.newConnectionHandler = { [weak self] link in
                MainActor.assumeIsolatedCompat { self?.accept(link) }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            listener = nil
        }
    }

    private func stop() {
        listener?.cancel(); listener = nil
        endLink()
    }

    /// Ends the controller's connection here and lets go of its buttons.
    private func endLink() {
        link?.cancel(); link = nil
        linked = false; linkedName = ""; linkedId = nil
        watch?.invalidate(); watch = nil
        releaseGame()
    }

    private func accept(_ new: NWConnection) {
        guard lockedUntil <= Date() else { new.cancel(); return }
        // One controller at a time.
        link?.cancel()
        link = new
        linked = false
        new.stateUpdateHandler = { [weak self, weak new] state in
            MainActor.assumeIsolatedCompat {
                switch state {
                case .failed, .cancelled: self?.dropped(new)
                default: break
                }
            }
        }
        new.start(queue: .main)
        StrataPadLinkWire.read(new, StrataPadLinkWire.helloSize) { [weak self, weak new] data in
            MainActor.assumeIsolatedCompat {
                guard let self = self, let new = new, new === self.link else { return }
                guard let data, let hello = StrataPadLinkWire.parseHello(data) else { new.cancel(); return }
                let id = StrataPadStore.hex(hello.token)
                let known = StrataPadStore.trusted().contains { $0.id == id }
                guard known || hello.code == self.code else { self.wrongCode(new); return }
                self.wrongCodes = 0
                self.readName(new, id: id, known: known)
            }
        }
    }

    private func wrongCode(_ new: NWConnection) {
        wrongCodes += 1
        if wrongCodes >= 5 { wrongCodes = 0; lockedUntil = Date().addingTimeInterval(300) }
        new.cancel()
    }

    /// The controller's name follows its hello: one length byte, then the name.
    private func readName(_ new: NWConnection, id: String, known: Bool) {
        StrataPadLinkWire.read(new, 1) { [weak self, weak new] lengthData in
            MainActor.assumeIsolatedCompat {
                guard let self = self, let new = new, new === self.link, let lengthData, let length = lengthData.first else { return }
                if length == 0 { self.accepted(new, id: id, name: "Controller", known: known); return }
                StrataPadLinkWire.read(new, StrataPadLinkWire.nameLength(length)) { [weak self, weak new] nameData in
                    MainActor.assumeIsolatedCompat {
                        guard let self = self, let new = new, new === self.link else { return }
                        let name = nameData.map(StrataPadLinkWire.name).flatMap { $0.isEmpty ? nil : $0 } ?? "Controller"
                        self.accepted(new, id: id, name: name, known: known)
                    }
                }
            }
        }
    }

    private func accepted(_ new: NWConnection, id: String, name: String, known: Bool) {
        var all = StrataPadStore.trusted()
        if let index = all.firstIndex(where: { $0.id == id }) { all[index].name = name } else { all.append(StrataTrustedPhone(id: id, name: name, added: Date())) }
        StrataPadStore.saveTrusted(all)
        trusted = all
        new.send(content: Data([1]), completion: .contentProcessed { _ in })
        linked = true
        linkedName = name
        linkedId = id
        lastFrame = Date()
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

    private func startWatch() {
        watch?.invalidate()
        watch = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolatedCompat {
                guard let self = self, self.driving, Date().timeIntervalSince(self.lastFrame) > 1 else { return }
                self.releaseGame()
            }
        }
    }

    private func dropped(_ closed: NWConnection?) {
        guard let closed = closed, closed === link else { return }
        closed.cancel()
        endLink()
    }

    private func releaseGame() {
        guard driving else { return }
        driving = false
        StrataFloatingPad.shared.remote(nil)
    }
}

/// The controller phone: finds game phones, connects to saved ones by itself, and sends its controls to the one it is with.
@available(iOS 16.0, *)
@MainActor final class StrataPadClient: ObservableObject {
    static let shared = StrataPadClient()
    struct Host: Identifiable, Equatable {
        let id: String
        let name: String
        let endpoint: NWEndpoint
    }

    /// Game phones found around this one right now.
    @Published private(set) var hosts: [Host] = []
    /// Game phones this phone has paired with.
    @Published private(set) var saved: [StrataSavedHost] = []
    @Published private(set) var linked = false
    @Published private(set) var linkedName = ""
    @Published private(set) var connecting = ""
    @Published private(set) var failed = false
    private var browser: NWBrowser?
    private var link: NWConnection?
    private var linkedId: String?
    private var latest = StrataFloatingPadState()
    private var beat: Timer?
    /// After a link fails, nothing connects by itself for a while, so a wrong state doesn't loop.
    private var retryAfter = Date.distantPast

    /// At launch: finds the saved game phones, so that they connect without any tap.
    func start() {
        saved = StrataPadStore.saved()
        if !saved.isEmpty { browse() }
    }

    /// Only while a page shows the game phones, or while a saved one is to be found.
    func browse() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: StrataPadLinkWire.type, domain: nil), using: StrataPadLinkWire.parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolatedCompat {
                guard let self else { return }
                self.hosts = results.compactMap { result in
                    guard case let .service(name, _, _, _) = result.endpoint else { return nil }
                    return Host(id: name, name: name, endpoint: result.endpoint)
                }.sorted { $0.name < $1.name }
                self.connectSaved()
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stopBrowsing() {
        browser?.cancel(); browser = nil
        hosts = []
    }

    /// A saved game phone that is nearby connects by itself. Nothing is typed again.
    private func connectSaved() {
        guard !linked, connecting.isEmpty, Date() >= retryAfter else { return }
        guard let found = hosts.first(where: { host in saved.contains { $0.id == host.id } }) else { return }
        connect(to: found, code: nil)
    }

    /// Connects to a game phone. A code is needed only the first time; a saved game phone already knows this phone.
    func connect(to host: Host, code: String?) {
        endLink()
        failed = false
        connecting = host.name
        guard let hello = StrataPadLinkWire.hello(code: code ?? "0000", token: StrataPadStore.token()) else {
            connecting = ""; failed = true; return
        }
        let link = NWConnection(to: host.endpoint, using: StrataPadLinkWire.parameters)
        self.link = link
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
                            guard data != nil else { self.lost(link); return }
                            self.linkedName = host.name
                            self.linkedId = host.id
                            self.connecting = ""
                            self.linked = true
                            self.remember(host)
                            self.startBeat()
                            StrataFloatingPad.shared.linkChanged()
                        }
                    }
                case .failed, .cancelled:
                    self.lost(link)
                default:
                    break
                }
            }
        }
        link.start(queue: .main)
    }

    /// Adds a game phone to the saved list, or moves it to the top.
    private func remember(_ host: Host) {
        var all = StrataPadStore.saved()
        all.removeAll { $0.id == host.id }
        all.insert(StrataSavedHost(id: host.id, name: host.name, lastUsed: Date()), at: 0)
        StrataPadStore.saveSaved(all)
        saved = all
    }

    /// Takes a game phone off the saved list. Playing with it ends.
    func forget(_ host: StrataSavedHost) {
        var all = StrataPadStore.saved()
        all.removeAll { $0.id == host.id }
        StrataPadStore.saveSaved(all)
        saved = all
        if linkedId == host.id { disconnect() }
    }

    /// Sends the controller's state. A repeat every quarter second keeps the game phone sure the phone is still there.
    func send(_ state: StrataFloatingPadState) {
        latest = state
        guard linked, let link = link else { return }
        // The floating controller's "open" bit stays here: the game phone adds its own.
        let data = StrataPadLinkWire.frame(buttons: state.buttons & ~StrataSharedActive, left: state.left, right: state.right)
        link.send(content: data, completion: .contentProcessed { _ in })
    }

    func disconnect() {
        let was = linked || !connecting.isEmpty
        endLink()
        if was { StrataFloatingPad.shared.linkChanged() }
    }

    /// Clears the link on this phone only.
    private func endLink() {
        beat?.invalidate(); beat = nil
        link?.cancel(); link = nil
        linked = false; connecting = ""; linkedName = ""; linkedId = nil
        latest = StrataFloatingPadState()
    }

    /// The link failed to open, was refused (wrong code), or ended.
    private func lost(_ closed: NWConnection) {
        guard closed === link else { return }
        let wasLinked = linked
        endLink()
        failed = !wasLinked
        retryAfter = Date().addingTimeInterval(20)
        if wasLinked { StrataFloatingPad.shared.linkChanged() }
    }

    private func startBeat() {
        beat?.invalidate()
        beat = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolatedCompat {
                guard let self = self else { return }
                self.send(self.latest)
            }
        }
    }
}
