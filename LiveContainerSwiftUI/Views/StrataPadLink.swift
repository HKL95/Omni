import Foundation
import Network
import SwiftUI

/// The Network framework side of the link: the same options for listening, browsing and connecting, and exact reads.
/// Lets another phone with Omni play the game in front here. The other phone's floating controller sends each change
/// over Wi-Fi or directly between the phones, and this phone writes it into the same per-game file the floating
/// controller uses. No game code or data changes. A four-digit code, shown here, must be entered first.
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

@available(iOS 16.0, *)
/// This phone as the host: accepts a controller from another Omni while it is switched on under Windows & Guide.
/// Silence for more than a second lets go of the game's buttons, so nothing stays pressed if the other phone sleeps.
@MainActor final class StrataPadHost: ObservableObject {
    static let shared = StrataPadHost()
    nonisolated static let onKey = "StrataPadHostOn", codeKey = "StrataPadHostCode"
    private static var defaults: UserDefaults { LCUtils.appGroupUserDefault }

    @Published private(set) var code = ""
    @Published private(set) var linked = false
    private var listener: NWListener?
    private var link: NWConnection?
    private var lastFrame = Date.distantPast
    private var watch: Timer?
    private var driving = false
    /// Wrong codes in a row. After five, nothing connects for five minutes: four digits can't be guessed on a network.
    private var wrongCodes = 0
    private var lockedUntil = Date.distantPast

    /// Called when the switch changes, and when Omni starts.
    func apply() {
        guard Self.defaults.bool(forKey: Self.onKey) else { stop(); return }
        if let saved = Self.defaults.string(forKey: Self.codeKey), saved.count == StrataPadLinkWire.codeSize {
            code = saved
        } else {
            code = String(Int.random(in: 1000...9999))
            Self.defaults.set(code, forKey: Self.codeKey)
        }
        if listener == nil { start() }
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
        link?.cancel(); link = nil
        linked = false
        watch?.invalidate(); watch = nil
        releaseGame()
    }

    private func accept(_ new: NWConnection) {
        guard lockedUntil <= Date() else { new.cancel(); return }
        // One other phone at a time.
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
        StrataPadLinkWire.read(new, StrataPadLinkWire.codeSize) { [weak self, weak new] data in
            MainActor.assumeIsolatedCompat {
                guard let self = self, let new = new, new === self.link else { return }
                guard let data = data, let typed = String(data: data, encoding: .ascii), typed == self.code else {
                    self.wrongCodes += 1
                    if self.wrongCodes >= 5 { self.wrongCodes = 0; self.lockedUntil = Date().addingTimeInterval(300) }
                    new.cancel(); return
                }
                self.wrongCodes = 0
                new.send(content: Data([1]), completion: .contentProcessed { _ in })
                self.linked = true
                self.lastFrame = Date()
                self.startWatch()
                self.frames(new)
            }
        }
    }

    private func frames(_ link: NWConnection) {
        StrataPadLinkWire.read(link, StrataPadLinkWire.frameSize) { [weak self, weak link] data in
            MainActor.assumeIsolatedCompat {
                guard let self = self, let link = link, link === self.link else { return }
                guard let data = data, let frame = StrataPadLinkWire.decode(data) else { self.dropped(link); return }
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
        link = nil
        linked = false
        watch?.invalidate(); watch = nil
        releaseGame()
    }

    private func releaseGame() {
        guard driving else { return }
        driving = false
        StrataFloatingPad.shared.remote(nil)
    }
}

@available(iOS 16.0, *)
/// The other phone's side: its floating controller plays the game on a host instead of games on this phone.
@MainActor final class StrataPadClient: ObservableObject {
    static let shared = StrataPadClient()
    struct Host: Identifiable, Equatable {
        let id: String
        let name: String
        let endpoint: NWEndpoint
    }

    @Published private(set) var hosts: [Host] = []
    @Published private(set) var linked = false
    @Published private(set) var linkedName = ""
    @Published private(set) var connecting = ""
    @Published private(set) var failed = false
    private var browser: NWBrowser?
    private var link: NWConnection?
    private var latest = StrataFloatingPadState()
    private var beat: Timer?

    /// Only while the Windows & Guide page is open.
    func browse() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: StrataPadLinkWire.type, domain: nil), using: StrataPadLinkWire.parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolatedCompat {
                self?.hosts = results.compactMap { result in
                    guard case let .service(name, _, _, _) = result.endpoint else { return nil }
                    return Host(id: name, name: name, endpoint: result.endpoint)
                }.sorted { $0.name < $1.name }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stopBrowsing() {
        browser?.cancel(); browser = nil
        hosts = []
    }

    func connect(to host: Host, code: String) {
        disconnect()
        failed = false
        connecting = host.name
        let link = NWConnection(to: host.endpoint, using: StrataPadLinkWire.parameters)
        self.link = link
        link.stateUpdateHandler = { [weak self, weak link] state in
            MainActor.assumeIsolatedCompat {
                guard let self = self, let link = link, link === self.link else { return }
                switch state {
                case .ready:
                    link.send(content: Data(code.utf8), completion: .contentProcessed { _ in })
                    StrataPadLinkWire.read(link, 1) { [weak self, weak link] data in
                        MainActor.assumeIsolatedCompat {
                            guard let self = self, let link = link, link === self.link else { return }
                            guard data != nil else { self.lost(link); return }
                            self.linkedName = host.name
                            self.connecting = ""
                            self.linked = true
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

    /// Sends the controller's state. A repeat every quarter second keeps the host sure the phone is still there.
    func send(_ state: StrataFloatingPadState) {
        latest = state
        guard linked, let link = link else { return }
        // The floating controller's "open" bit stays here: the host adds its own.
        let data = StrataPadLinkWire.frame(buttons: state.buttons & ~StrataSharedActive, left: state.left, right: state.right)
        link.send(content: data, completion: .contentProcessed { _ in })
    }

    func disconnect() {
        beat?.invalidate(); beat = nil
        let was = linked || !connecting.isEmpty
        link?.cancel(); link = nil
        linked = false; connecting = ""; linkedName = ""
        latest = StrataFloatingPadState()
        if was { StrataFloatingPad.shared.linkChanged() }
    }

    /// The link failed to open, or was refused (wrong code), or ended.
    private func lost(_ closed: NWConnection) {
        guard closed === link else { return }
        disconnect()
        failed = true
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
