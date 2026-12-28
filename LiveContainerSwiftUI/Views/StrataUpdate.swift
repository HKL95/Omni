import SwiftUI

/// Looks for a new Omni on GitHub once a day and, when the person agrees, hands it to SideStore.
@MainActor final class StrataUpdate: ObservableObject {
    static let shared = StrataUpdate()
    static let onKey = "StrataUpdateCheck", betaKey = "StrataUpdateBeta"
    private static let nextKey = "StrataUpdateNext"
    @Published private(set) var found: StrataRelease?
    @Published private(set) var note: String?
    @Published private(set) var busy = false
    /// The home screen asks when this is set.
    @Published var asking = false
    private var defaults: UserDefaults { LCUtils.appGroupUserDefault }
    private var on: Bool { defaults.object(forKey: Self.onKey) as? Bool ?? true }

    private var beta: Bool { defaults.bool(forKey: Self.betaKey) }
    /// After the kind of updates was changed.
    func startOver() { found = nil; note = nil; defaults.removeObject(forKey: Self.nextKey) }

    /// Quiet unless there is something new.
    func checkDaily() async -> Bool {
        guard on, !busy, defaults.double(forKey: Self.nextKey) < Date().timeIntervalSince1970 else { return false }
        await check()
        if note != nil { return false }
        later(1)
        return found != nil
    }
    func later(_ days: Double) { defaults.set(Date().addingTimeInterval(days * 86400).timeIntervalSince1970, forKey: Self.nextKey) }
    func check() async {
        guard !busy else { return }
        busy = true; note = nil
        defer { busy = false }
        let beta = beta
        var request = URLRequest(url: StrataRelease.feed(beta: beta), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200,
              let release = StrataRelease.newest(data, bundled: UserDefaults.sideStoreExist(), beta: beta) else { note = "Couldn’t check. Try again later."; return }
        guard beta == self.beta else { return }
        found = StrataRelease.isNewer(release.title, than: StrataVersion.display) ? release : nil
    }
    func install() {
        guard let found else { return }
        later(1)
        if UserDefaults.sideStoreExist(), let link = found.link("sidestore") {
            // The app list opens the SideStore inside Omni, and asks first when games are still open.
            let model = DataManager.shared.model
            model.selectedTab = .apps; model.deepLink = link
            return
        }
        guard let link = found.link(LCUtils.store() == .AltStore ? "altstore" : "sidestore") else { return }
        UIApplication.shared.open(link, options: [:]) { opened in if !opened { UIApplication.shared.open(found.page) } }
    }
}

/// Asks on the home screen.
struct StrataUpdateAlert: ViewModifier {
    /// Something else is on screen.
    let blocked: Bool
    @ObservedObject private var update = StrataUpdate.shared
    func body(content: Content) -> some View {
        content
            .task {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard await update.checkDaily(), !blocked, UIApplication.shared.applicationState == .active else { return }
                update.asking = true
            }
            .background(
                Color.clear.alert((update.found?.title ?? "Omni") + " is available", isPresented: Binding(get: { update.asking && !blocked }, set: { if !$0 { update.asking = false } }), presenting: update.found) { release in
                    Button("Update") { update.install() }
                    Button("What’s new") { UIApplication.shared.open(release.page) }
                    Button("Later", role: .cancel) { update.later(3) }
                } message: { release in
                    Text("SideStore opens and asks once more (\(ByteCountFormatter.string(fromByteCount: release.bytes, countStyle: .file))). Connect LocalDevVPN first. Your games stay.")
                }
            )
    }
}

/// In Settings › About.
struct StrataUpdateSection: View {
    @ObservedObject private var update = StrataUpdate.shared
    @AppStorage(StrataUpdate.onKey, store: LCUtils.appGroupUserDefault) private var on = true
    @AppStorage(StrataUpdate.betaKey, store: LCUtils.appGroupUserDefault) private var beta = false
    @State private var checked = false
    var body: some View {
        Section("Updates") {
            Toggle("Check daily", isOn: $on)
            StrataNotedToggle(title: "Beta updates", note: beta ? "On: releases and betas" : "Off: releases only", isOn: Binding(get: { beta }, set: { beta = $0; checked = false; update.startOver() }))
                .disabled(update.busy)
            if let found = update.found {
                Button("Update to " + found.title) { update.asking = true }
            } else {
                Button { Task { await update.check(); checked = true } } label: {
                    HStack {
                        Text("Check now"); Spacer(minLength: 8)
                        if update.busy { ProgressView() } else { Text(update.note ?? (checked ? "Up to date" : "")).foregroundStyle(.secondary) }
                    }
                }.disabled(update.busy)
            }
        }
    }
}
