import SwiftUI

/// LocalDevVPN, the free app that SideStore and JIT need. An app signed with a free Apple ID may not contain a VPN of
/// its own, so Omni switches that one on by itself: it opens for about a second and comes straight back.
@MainActor enum StrataVPN {
    static let key = "StrataAutoVPN"
    static let store = URL(string: "https://apps.apple.com/app/localdevvpn/id6755608044")!
    private static var waiting = false
    static var automatic: Bool { LCUtils.appGroupUserDefault.object(forKey: key) as? Bool ?? true }

    /// Whether its connection is up, read from this iPhone's network interfaces.
    static var connected: Bool {
        let device = LCUtils.appGroupUserDefault.string(forKey: "StrataJITDeviceAddress") ?? ""
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return false }
        defer { freeifaddrs(list) }
        var next = list
        while let item = next {
            next = item.pointee.ifa_next
            guard let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            if StrataTunnel.matches(name: String(cString: item.pointee.ifa_name), address: String(cString: text), device: device) { return true }
        }
        return false
    }
    /// Switches it on if it is off. Whatever the answer, the caller goes on: another VPN may do the same job.
    @discardableResult static func ready(asked: Bool = false) async -> Bool {
        if connected { return true }
        guard asked || automatic, !waiting, UIApplication.shared.applicationState == .active else { return false }
        waiting = true
        defer { waiting = false }
        guard await UIApplication.shared.open(StrataTunnel.link) else { return false }
        // Only time in front counts: LocalDevVPN may be asking for permission the first time.
        var here = 0
        let limit = Date().addingTimeInterval(180)
        while here < 24, Date() < limit {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard UIApplication.shared.applicationState == .active else { continue }
            here += 1
            // The route needs a moment after the address is there.
            if connected { try? await Task.sleep(nanoseconds: 700_000_000); return true }
        }
        return false
    }
}

/// In Settings › Refresh, the one place for it.
struct StrataVPNSection: View {
    @AppStorage(StrataVPN.key, store: LCUtils.appGroupUserDefault) private var automatic = true
    @State private var connected = false
    @State private var working = false
    @State private var missing = false
    private let clock = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    var body: some View {
        Section {
            StrataNotedToggle(title: "Connect when needed", note: "For updates, refresh, SideStore and JIT", isOn: $automatic)
            Button { connect() } label: {
                HStack {
                    Text(connected ? "Connected" : "Connect now").foregroundStyle(connected ? Color.primary : .blue)
                    Spacer(minLength: 8)
                    if working { ProgressView() } else { Image(systemName: connected ? "checkmark.circle.fill" : "circle").foregroundStyle(connected ? .green : .secondary) }
                }.contentShape(Rectangle())
            }.buttonStyle(.strataPlain).disabled(connected || working)
            if missing { Link("Get LocalDevVPN, free", destination: StrataVPN.store) }
        } header: { Text("LocalDevVPN") } footer: { Text("Omni opens it for a second and comes back. It replaces another VPN that is on.") }
        .onAppear { connected = StrataVPN.connected }
        .onReceive(clock) { _ in let now = StrataVPN.connected; if now != connected { connected = now } }
    }
    private func connect() {
        working = true
        Task {
            let done = await StrataVPN.ready(asked: true)
            connected = done; missing = !done; working = false
        }
    }
}
