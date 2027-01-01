import GameController
import Network
import SwiftUI

/// Finds other Omnis nearby, over Wi-Fi or directly between the phones, and agrees on a game to open.
/// It runs only while its page is open. The game's own multiplayer does the rest.
@MainActor final class StrataPlayTogether: ObservableObject {
    typealias Message = StrataPlayMessage
    struct Player: Identifiable, Equatable { let id: String; var name: String; var address: String?; var games: [Message.Game] }
    struct Invite: Identifiable { let player: Player; let game: Message.Game; var id: String { player.id + game.bundle } }
    private final class Link { let connection: NWConnection; var peer: String?; var buffer = Data(); init(_ connection: NWConnection) { self.connection = connection } }

    @Published private(set) var players: [Player] = []
    @Published private(set) var denied = false
    @Published private(set) var waiting: Invite?
    @Published var invited: Invite?
    @Published var note: String?
    var agreed: ((Message.Game) -> Void)?
    // Declared for Omni since Strata 4.0, so nothing about the app changes for games. Other devices using it are ignored by name.
    private static let type = "_presence._tcp", prefix = "omni-play-"
    private let me = UUID().uuidString
    private var hello = Message(kind: .hello)
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var links: [ObjectIdentifier: Link] = [:]
    private var dialled: Set<String> = []

    func start(name: String, games: [Message.Game]) {
        hello = Message(kind: .hello, id: me, name: name.isEmpty ? "Player" : name, address: Self.address(), games: Array(games.prefix(500)))
        if listener != nil { for link in links.values { send(hello, link) }; return }
        do {
            let listener = try NWListener(using: Self.parameters())
            listener.service = NWListener.Service(name: Self.prefix + me, type: Self.type)
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else { return }
                MainActor.assumeIsolatedCompat { self.open(connection) }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch { note = error.localizedDescription }
        browse()
    }
    func stop() {
        listener?.cancel(); listener = nil
        browser?.cancel(); browser = nil
        for link in links.values { link.connection.cancel() }
        links = [:]; dialled = []; players = []; waiting = nil; invited = nil
    }
    private static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true; tcp.keepaliveIdle = 4; tcp.keepaliveInterval = 2; tcp.keepaliveCount = 3; tcp.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }
    private func browse() {
        let options = NWParameters(); options.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: Self.type, domain: nil), using: options)
        browser.stateUpdateHandler = { [weak self] state in
            // -65570: the person turned Local Network off for Omni.
            guard let self else { return }
            let refused: Bool
            if case .waiting(let error) = state, case .dns(let code) = error, code == -65570 { refused = true } else { refused = false }
            MainActor.assumeIsolatedCompat { self.denied = refused }
        }
        browser.browseResultsChangedHandler = { [weak self] _, _ in
            guard let self else { return }
            MainActor.assumeIsolatedCompat { self.dial() }
        }
        browser.start(queue: .main)
        self.browser = browser
    }
    /// Of each pair only one side connects, so there is never a second link.
    private func dial() {
        for result in browser?.browseResults ?? [] {
            guard case .service(let name, _, _, _) = result.endpoint, name.hasPrefix(Self.prefix) else { continue }
            let peer = String(name.dropFirst(Self.prefix.count))
            guard me < peer, !dialled.contains(peer), dialled.count < 16 else { continue }
            dialled.insert(peer)
            open(NWConnection(to: result.endpoint, using: Self.parameters()), peer: peer)
        }
    }
    private func open(_ connection: NWConnection, peer: String? = nil) {
        guard listener != nil, links.count < 16 else { connection.cancel(); return }
        let link = Link(connection); link.peer = peer
        links[ObjectIdentifier(link)] = link
        connection.stateUpdateHandler = { [weak self, weak link] state in
            guard let self, let link else { return }
            MainActor.assumeIsolatedCompat {
                switch state {
                case .ready: self.send(self.hello, link); self.receive(link)
                case .failed, .cancelled: self.close(link)
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }
    private func close(_ link: Link) {
        guard links.removeValue(forKey: ObjectIdentifier(link)) != nil else { return }
        link.connection.cancel()
        guard let peer = link.peer else { return }
        players.removeAll { $0.id == peer }
        if waiting?.player.id == peer { waiting = nil }
        if invited?.player.id == peer { invited = nil }
        guard dialled.remove(peer) != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.dial() }
    }
    private func send(_ message: Message, _ link: Link) {
        guard let line = message.line else { return }
        link.connection.send(content: line, completion: .contentProcessed { _ in })
    }
    private func receive(_ link: Link) {
        link.connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self, weak link] data, _, ended, error in
            guard let self, let link else { return }
            MainActor.assumeIsolatedCompat {
                if let data { link.buffer.append(data) }
                for message in Message.take(from: &link.buffer) { self.handle(message, link) }
                if ended || error != nil || link.buffer.count > Message.limit { self.close(link) } else { self.receive(link) }
            }
        }
    }
    private func handle(_ message: Message, _ link: Link) {
        if message.kind == .hello {
            guard !message.id.isEmpty, message.id != me, link.peer == nil || link.peer == message.id else { return }
            link.peer = message.id
            players.removeAll { $0.id == message.id }
            players.append(Player(id: message.id, name: message.name.isEmpty ? "Player" : message.name, address: message.address, games: message.games))
            players.sort { $0.name < $1.name }
            return
        }
        guard let player = players.first(where: { $0.id == link.peer }) else { return }
        switch message.kind {
        case .invite:
            guard let theirs = message.game, let mine = hello.games.first(where: { Message.same($0, theirs) }), invited == nil else { send(Message(kind: .decline), link); return }
            invited = Invite(player: player, game: mine)
        case .accept:
            guard let waiting, waiting.player.id == player.id else { return }
            self.waiting = nil; agreed?(waiting.game)
        case .decline:
            if waiting?.player.id == player.id { waiting = nil; note = player.name + " can’t play now." }
        case .hello: break
        }
    }
    func shared(with player: Player) -> [Message.Game] { hello.games.filter { mine in player.games.contains { Message.same($0, mine) } } }
    func invite(_ player: Player, _ game: Message.Game) {
        guard let link = links.values.first(where: { $0.peer == player.id }) else { return }
        waiting = Invite(player: player, game: game)
        send(Message(kind: .invite, game: game), link)
    }
    func cancelInvite() { waiting = nil }
    func answer(_ invite: Invite, yes: Bool) {
        invited = nil
        guard let link = links.values.first(where: { $0.peer == invite.player.id }) else { return }
        send(Message(kind: yes ? .accept : .decline), link)
        if yes { agreed?(invite.game) }
    }
    /// This phone's address on Wi-Fi, or as a hotspot: some games ask for it to join.
    static func address() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var found: [String: String] = [:]
        for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            found[String(cString: item.pointee.ifa_name)] = String(cString: host)
        }
        return found["en0"] ?? found["bridge100"]
    }
}

struct StrataPlayTogetherView: View {
    typealias Game = StrataPlayMessage.Game
    let apps: [LCAppModel]
    /// Closes Settings, then opens the game.
    let play: (LCAppModel) -> Void
    var header: AnyView? = nil
    @StateObject private var room = StrataPlayTogether()
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    @AppStorage("StrataPlayerName", store: LCUtils.appGroupUserDefault) private var player = ""
    @Environment(\.scenePhase) private var phase
    @State private var pads: [GCController] = []

    private func game(_ app: LCAppModel) -> Game { Game(bundle: app.bundleIdentifier, name: names.name(app)) }
    /// Locked and hidden games are never mentioned to others.
    private var open: [LCAppModel] {
        apps.filter { !$0.uiIsLocked && !$0.uiIsHidden && !($0.appInfo is StrataPhoneAppInfo) && !($0.appInfo is BuiltInSideStoreAppInfo) && !($0.appInfo is StrataSettingsAppInfo) }
    }
    private func app(_ game: Game) -> LCAppModel? { open.first { $0.bundleIdentifier == game.bundle } }
    private func connect() { room.start(name: player.trimmingCharacters(in: .whitespaces), games: open.map(game)) }

    var body: some View {
        List {
            if let header { header }
            Section { HStack { Text("Your name"); TextField("Player", text: $player).multilineTextAlignment(.trailing).submitLabel(.done).onSubmit(connect) } }
            nearby
            Section("Controllers on this iPhone") {
                ForEach(pads, id: \.self) { pad in Label(pad.vendorName ?? "Controller", systemImage: "gamecontroller.fill") }
                if pads.isEmpty { Text("None connected").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Play with Friends").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            pads = GCController.controllers()
            room.agreed = { game in if let app = app(game) { play(app) } }
            connect()
        }
        .onDisappear { room.stop() }
        .onChange(of: phase) { next in if next == .active { connect() } else if next == .background { room.stop() } }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in pads = GCController.controllers() }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in pads = GCController.controllers() }
        .alert("Play together?", isPresented: Binding(get: { room.invited != nil }, set: { _ in }), presenting: room.invited) { invite in
            Button("Join") { room.answer(invite, yes: true) }
            Button("Not now", role: .cancel) { room.answer(invite, yes: false) }
        } message: { invite in Text(invite.player.name + " wants to play " + invite.game.name + ".") }
        .alert("Play Together", isPresented: Binding(get: { room.note != nil }, set: { if !$0 { room.note = nil } })) { Button("OK") { room.note = nil } } message: { Text(room.note ?? "") }
    }
    @ViewBuilder private var nearby: some View {
        if room.denied {
            Section("Nearby") {
                Text("Local Network is off for Omni.")
                Button("Open iPhone Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
            }
        } else if room.players.isEmpty {
            Section("Nearby") { HStack(spacing: 10) { ProgressView(); Text("Open this page on the other iPhone too").foregroundStyle(.secondary) } }
        }
        ForEach(room.players) { person in
            Section(person.name) {
                let games = room.shared(with: person)
                ForEach(games, id: \.self) { game in row(person, game) }
                if games.isEmpty { Text("No games in common").foregroundStyle(.secondary) }
                if let address = person.address {
                    Button { UIPasteboard.general.string = address } label: {
                        HStack { Text("Address").foregroundStyle(.primary); Spacer(); Text(address).foregroundStyle(.secondary); Image(systemName: "doc.on.doc").foregroundStyle(.secondary) }.contentShape(Rectangle())
                    }.buttonStyle(.strataPlain).accessibilityHint("Copies it, for games that join by address")
                }
            }
        }
    }
    private func row(_ person: StrataPlayTogether.Player, _ game: Game) -> some View {
        let asked = room.waiting?.player.id == person.id && room.waiting?.game == game
        return Button { if asked { room.cancelInvite() } else { room.invite(person, game) } } label: {
            HStack(spacing: 12) {
                if let app = app(game) { LiveBoardIconImage(app: app, dark: false).frame(width: 34, height: 34).strataIcon(radius: 8, size: 34) }
                Text(verbatim: game.name).foregroundStyle(.primary).lineLimit(1)
                Spacer(minLength: 8)
                if asked { ProgressView() } else { Text("Invite").foregroundStyle(.blue) }
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain)
    }
}
