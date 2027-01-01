import SwiftUI

/// The VPN app that leads back to this iPhone, which SideStore and JIT need. An app signed with a free Apple ID may
/// not contain a VPN of its own, so another app holds the connection and Omni does the rest.
enum StrataVPNApp: String, CaseIterable {
    case localDevVPN, wireGuard, other
    var title: String {
        switch self {
        case .localDevVPN: return "LocalDevVPN"
        case .wireGuard: return "WireGuard"
        case .other: return "Another app"
        }
    }
}

@MainActor enum StrataVPN {
    static let key = "StrataAutoVPN", appKey = "StrataVPNApp", shortcutKey = "StrataVPNShortcut"
    static let wireGuard = URL(string: "https://apps.apple.com/app/wireguard/id1441195209")!
    private static var waiting = false
    private static var store: UserDefaults { LCUtils.appGroupUserDefault }
    static var hasLocalDevVPN: Bool { UIApplication.shared.canOpenURL(StrataTunnel.link) }
    static var app: StrataVPNApp {
        store.string(forKey: appKey).flatMap { StrataVPNApp(rawValue: $0) } ?? (hasLocalDevVPN ? .localDevVPN : .wireGuard)
    }
    /// LocalDevVPN has a link of its own; every other app needs the person's Shortcut.
    static var automatic: Bool { app == .localDevVPN ? store.object(forKey: key) as? Bool ?? true : store.bool(forKey: shortcutKey) }
    static func setAutomatic(_ on: Bool) { store.set(on, forKey: app == .localDevVPN ? key : shortcutKey) }
    static var device: String { StrataTunnel.device(store.string(forKey: "StrataJITDeviceAddress")) }

    /// The address of its connection, read from this iPhone's network interfaces. nil while it is off.
    static var tunnel: String? {
        let device = LCUtils.appGroupUserDefault.string(forKey: "StrataJITDeviceAddress") ?? ""
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var next = list
        while let item = next {
            next = item.pointee.ifa_next
            guard let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let shown = String(cString: text)
            if StrataTunnel.matches(name: String(cString: item.pointee.ifa_name), address: shown, device: device) { return shown }
        }
        return nil
    }
    static var connected: Bool { tunnel != nil }
    static var usesWireGuard: Bool { app == .wireGuard }
    static var name: String { app == .wireGuard ? "WireGuard" : app == .localDevVPN ? "LocalDevVPN" : "your VPN" }
    /// WireGuard only encrypts; Omni itself is the other end. Called whenever Omni comes to the front.
    static func listen() {
        if app == .wireGuard || tunnel == StrataTunnel.wireGuard { StrataLoopback.shared.start() }
    }
    /// Whether the connection really leads back. Only WireGuard needs the question: Omni may just have started answering.
    private static func settled() async -> Bool {
        guard tunnel == StrataTunnel.wireGuard else { return true }
        if !StrataLoopback.shared.running { StrataLoopback.shared.start() }
        // Right after Omni was closed and opened again, WireGuard takes up to 15 seconds to notice.
        for _ in 0..<18 { if await StrataLoopback.answers(device) { return true } }
        return false
    }
    /// Switches it on if it is off. Whatever the answer, the caller goes on: another VPN may do the same job.
    @discardableResult static func ready(asked: Bool = false) async -> Bool {
        if connected { return await settled() }
        guard automatic || asked && app == .localDevVPN, !waiting else { return false }
        waiting = true
        defer { waiting = false }
        // Opened by a link or a Shortcut, Omni is not quite in front yet, and iOS would refuse to open the VPN app.
        for _ in 0..<20 where UIApplication.shared.applicationState != .active { try? await Task.sleep(nanoseconds: 150_000_000) }
        guard UIApplication.shared.applicationState == .active else { return false }
        guard await UIApplication.shared.open(app == .localDevVPN ? StrataTunnel.link : StrataTunnel.shortcut) else { return false }
        // Only time in front counts: the VPN app may be asking for permission the first time.
        var here = 0
        let limit = Date().addingTimeInterval(180)
        while here < 24, Date() < limit {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard UIApplication.shared.applicationState == .active else { continue }
            here += 1
            // The route needs a moment after the address is there.
            if connected { try? await Task.sleep(nanoseconds: 700_000_000); return await settled() }
        }
        return false
    }
}

/// What the VPN does now, followed while it is on screen.
@MainActor final class StrataVPNStatus: ObservableObject {
    enum State { case off, connecting, on, silent }
    static let shared = StrataVPNStatus()
    @Published private(set) var state = State.off
    @Published private(set) var name = ""
    var text: String {
        switch state {
        case .off: return "Off"
        case .connecting: return "Connecting…"
        case .on: return "Connected"
        case .silent: return "On, no answer"
        }
    }
    func look() async {
        guard state != .connecting else { return }
        guard let tunnel = StrataVPN.tunnel else { set(.off, ""); return }
        let title = tunnel == StrataTunnel.wireGuard ? "WireGuard" : StrataVPN.app == .other ? "" : StrataVPNApp.localDevVPN.title
        if state == .on, name == title { return }
        // LocalDevVPN and others are known to answer; WireGuard only does with Omni's or SideStore's tunnel.
        if tunnel == StrataTunnel.wireGuard {
            if !StrataLoopback.shared.running { StrataLoopback.shared.start() }
            let answers = await StrataLoopback.answers(StrataVPN.device)
            guard state != .connecting else { return }
            set(answers ? .on : .silent, title)
        } else { set(.on, title) }
    }
    func connect() {
        guard state != .connecting else { return }
        set(.connecting, "")
        Task {
            await StrataVPN.ready(asked: true)
            state = .off
            await look()
        }
    }
    private func set(_ next: State, _ title: String) {
        if state != next { state = next }
        if name != title { name = title }
    }
}

/// In Settings › Refresh, the one place for it.
struct StrataVPNSection: View {
    @AppStorage(StrataVPN.appKey, store: LCUtils.appGroupUserDefault) private var saved = ""
    @AppStorage(StrataVPN.key, store: LCUtils.appGroupUserDefault) private var opens = true
    @AppStorage(StrataVPN.shortcutKey, store: LCUtils.appGroupUserDefault) private var shortcut = false
    @ObservedObject private var status = StrataVPNStatus.shared
    @State private var asks = false
    private var app: StrataVPNApp { StrataVPNApp(rawValue: saved) ?? StrataVPN.app }
    private var canConnect: Bool { app == .localDevVPN || shortcut }
    var body: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: status.state == .on ? "checkmark.shield.fill" : status.state == .silent ? "exclamationmark.shield.fill" : "shield.slash")
                    .font(.title3).foregroundStyle(status.state == .on ? Color.green : status.state == .silent ? .orange : .secondary).frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(status.text)
                    if !status.name.isEmpty { Text(status.name).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 8)
                if status.state == .connecting { ProgressView() }
                else if status.state == .off, canConnect { Button("Connect") { status.connect() }.buttonStyle(.strataDefault).foregroundStyle(.blue).accessibilityIdentifier("vpn.connect") }
            }
            StrataPicker("App", selection: Binding(get: { app }, set: { saved = $0.rawValue; StrataVPN.listen() }), options: StrataVPNApp.allCases) { $0.title }
            if app == .localDevVPN {
                StrataNotedToggle(title: "Connect when needed", note: "Opens it for a second", isOn: $opens)
            } else {
                if app == .wireGuard { StrataPageLink { StrataWireGuardGuide() } label: { Label("Set up WireGuard", systemImage: "wand.and.stars") } }
                StrataNotedToggle(title: "Connect when needed", note: "Runs your Shortcut “Omni VPN”", isOn: Binding(get: { shortcut }, set: { if $0 { asks = true } else { shortcut = false } }))
            }
        } header: { Text("VPN") } footer: { Text(footer) }
        .alert("Shortcut “Omni VPN”", isPresented: $asks) {
            Button("I have it") { shortcut = true }
            Button("Open Shortcuts") { shortcut = true; UIApplication.shared.open(URL(string: "shortcuts://create-shortcut")!) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Make a Shortcut with one action, Set VPN › Connect to your VPN, and name it Omni VPN.") }
        .task {
            while !Task.isCancelled {
                await status.look()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }
    private var footer: String {
        switch app {
        case .localDevVPN: return StrataVPN.hasLocalDevVPN ? "Replaces another VPN that is on." : "Not installed, and no longer in the App Store. Choose WireGuard."
        case .wireGuard: return "Free in the App Store. Omni answers it on this iPhone; nothing leaves it."
        case .other: return "StosVPN and others that lead to \(StrataVPN.device)."
        }
    }
}

private struct StrataWireGuardGuide: View {
    @ObservedObject private var status = StrataVPNStatus.shared
    @State private var file: URL?
    var body: some View {
        Form {
            Section("1") { Link(destination: StrataVPN.wireGuard) { Label("Get WireGuard", systemImage: "arrow.down.app") } }
            Section {
                if #available(iOS 16.0, *), let file { ShareLink(item: file) { Label("Send the tunnel to WireGuard", systemImage: "square.and.arrow.up") }.accessibilityIdentifier("wireguard.share") }
            } header: { Text("2") } footer: { Text("Choose WireGuard. Or save it to Files, then in WireGuard: + › Create from file or archive.") }
            Section {
                HStack { Text("Switch Omni on in WireGuard"); Spacer(minLength: 8); Text(status.text).foregroundStyle(status.state == .on ? Color.green : .secondary) }
            } header: { Text("3") } footer: { Text("Keep it always on: tap Omni in WireGuard › Edit, and turn on Wi-Fi and Cellular at the bottom. Then Omni can also refresh in the background.") }
            Section { Text("Pairing file: iOS 26.4 and later need the newer RPPairing kind with WireGuard.").font(.footnote).foregroundStyle(.secondary) }
        }
        .navigationTitle("WireGuard").navigationBarTitleDisplayMode(.inline)
        .onAppear { file = Self.write(); StrataVPN.listen() }
        .task {
            while !Task.isCancelled {
                await status.look()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }
    private static func write() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Omni.conf")
        return (try? Data(StrataWireGuardPeer.file(device: StrataVPN.device).utf8).write(to: url, options: .atomic)) == nil ? nil : url
    }
}
