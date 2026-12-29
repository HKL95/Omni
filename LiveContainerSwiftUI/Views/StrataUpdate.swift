import SwiftUI

/// Looks for a new Omni on GitHub once a day and, when the person agrees, hands it to SideStore.
@MainActor final class StrataUpdate: ObservableObject {
    static let shared = StrataUpdate()
    static let onKey = "StrataUpdateCheck", betaKey = "StrataUpdateBeta", wayKey = "StrataUpdateWay"
    /// Everything on top of the interface closes, so that SideStore can open.
    static let clearNotification = Notification.Name("StrataUpdateClear")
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
              let release = StrataRelease.newest(data, beta: beta) else { note = "Couldn’t check. Try again later."; return }
        guard beta == self.beta else { return }
        found = StrataRelease.isNewer(release.title, than: StrataVersion.display) ? release : nil
    }
    // MARK: What is installed
    static var edition: StrataRelease.Edition { UserDefaults.sideStoreExist() ? .full : .plain }
    static var installer: StrataInstaller? {
        let store: StrataInstaller.Store
        switch LCUtils.store() {
        case .SideStore: store = .sideStore
        case .AltStore: store = .altStore
        default: store = .unknown
        }
        let reachable = URL(string: "sidestore://").map { UIApplication.shared.canOpenURL($0) } ?? false
        // What was picked in Settings › Refresh comes first.
        switch StrataRefresher(rawValue: LCUtils.appGroupUserDefault.string(forKey: StrataAutoRefresh.withKey) ?? "") {
        case .bariStore: return .bariStore
        case .sideStore: return UserDefaults.sideStoreExist() ? .builtIn : .sideStore
        default: return StrataInstaller.known(bundled: UserDefaults.sideStoreExist(), store: store, reachable: reachable, chosen: LCUtils.appGroupUserDefault.string(forKey: wayKey))
        }
    }
    static var extensions: StrataExtensions {
        let part = Bundle.main.builtInPlugInsURL?.appendingPathComponent("LiveProcess.appex")
        let main = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }
        let own = part.flatMap { try? Data(contentsOf: $0.appendingPathComponent("embedded.mobileprovision")) }
        return StrataExtensions.read(main: main, part: own, installed: part.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
    }

    // MARK: Installing
    /// Nothing covers the interface.
    static var free: Bool {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
        return !windows.contains { !$0.isHidden && $0.windowLevel == .normal && $0.rootViewController?.presentedViewController != nil }
    }
    /// Says what went wrong, or nothing.
    func install(_ edition: StrataRelease.Edition, with way: StrataInstaller) async -> String? {
        guard let found, let file = found.files[edition] else { return "That file isn’t in this release." }
        defaults.set(way.rawValue, forKey: Self.wayKey)
        switch way {
        case .builtIn:
            guard UserDefaults.sideStoreExist(), let link = found.link(edition, "sidestore") else { return "This Omni has no SideStore inside." }
            later(1)
            NotificationCenter.default.post(name: Self.clearNotification, object: nil)
            Task {
                // The app list opens SideStore, and may first ask about games that are still open: it has to be in front.
                for _ in 0..<40 where !Self.free { try? await Task.sleep(nanoseconds: 150_000_000) }
                try? await Task.sleep(nanoseconds: 250_000_000)
                let model = DataManager.shared.model
                model.selectedTab = .apps; model.deepLink = link
            }
            return nil
        case .sideStore, .altStore:
            await StrataVPN.ready()
            guard let link = found.link(edition, way == .altStore ? "altstore" : "sidestore") else { return "That file isn’t in this release." }
            guard await UIApplication.shared.open(link) else { return way.title + " didn’t open. Is it installed?" }
        case .bariStore:
            await StrataVPN.ready()
            guard let link = StrataBariStore.install(file.address) else { return "That file isn’t in this release." }
            guard await UIApplication.shared.open(link) else { return "BariStore didn’t open. Is a-Shell installed?" }
        case .file:
            guard await UIApplication.shared.open(file.address) else { return "Couldn’t open the download." }
        }
        later(1)
        return nil
    }
}

/// Asks on the home screen, once nothing else is in front.
struct StrataUpdatePrompt: ViewModifier {
    @ObservedObject private var update = StrataUpdate.shared
    func body(content: Content) -> some View {
        content
            .task {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard await update.checkDaily() else { return }
                while !Task.isCancelled, !StrataUpdate.free || UIApplication.shared.applicationState != .active { try? await Task.sleep(nanoseconds: 2_000_000_000) }
                guard !Task.isCancelled, update.found != nil else { return }
                update.asking = true
            }
            .background(Color.clear.sheet(isPresented: $update.asking) { StrataUpdateView(close: { update.asking = false }).preferredColorScheme(.dark).strataControllerPanel(dismiss: { update.asking = false }) })
    }
}

/// What gets installed, by whom, and what to answer. Omni fills in what it can tell and asks for the rest.
struct StrataUpdateView: View {
    let close: () -> Void
    @ObservedObject private var update = StrataUpdate.shared
    @State private var edition = StrataUpdate.edition
    @State private var way = StrataUpdate.installer
    @State private var failure: String?
    @State private var working = false
    private let installed = StrataUpdate.edition
    private let extensions = StrataUpdate.extensions
    var body: some View {
        NavigationView {
            Form {
                Section {
                    HStack(spacing: 14) {
                        if let icon = StrataAppIcon.image { icon.resizable().frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(update.found?.title ?? "Omni").font(.headline)
                            Text("You have " + StrataVersion.display).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 4)
                    if let page = update.found?.page { Button("What’s new") { UIApplication.shared.open(page) } }
                }
                Section {
                    ForEach(editions, id: \.self) { item in
                        choice(item.title, note: size(item) + (item == installed ? " · Installed now" : ""), on: edition == item) { edition = item }
                    }
                } header: { Text("Version") } footer: { if installed == .full, edition == .plain { Text("This removes the built-in SideStore. You need another way to refresh Omni.") } }
                Section(way == nil ? "How do you install Omni?" : "Install with") {
                    ForEach(StrataInstaller.choices(bundled: installed == .full), id: \.self) { item in choice(item.title, note: nil, on: way == item) { way = item; failure = nil } }
                }
                if way == .bariStore {
                    Section("In BariStore") {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Choose Omni’s own App ID").font(.body.weight(.semibold))
                            Text("It then installs over this one. Otherwise a second, empty Omni appears").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else if way != .file {
                    Section("When asked about app extensions") {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(way == .altStore ? "Keep App Extensions" : "Keep, " + extensions.answer).font(.body.weight(.semibold))
                            Text(extensions.note).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Button { start() } label: {
                        HStack { Spacer(); if working { ProgressView() } else { Text(way == .file ? "Download" : "Install").font(.headline) }; Spacer() }
                    }.disabled(way == nil || working || update.found == nil)
                    if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
                } footer: { Text(way == .file ? "Install it over your Omni. Don’t delete Omni first." : (StrataVPN.automatic || StrataVPN.connected ? "Omni takes care of the VPN." : "Switch the VPN on first: Settings › Refresh.") + " Your games stay.") }
            }
            .navigationTitle("Update").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Later") { update.later(3); close() } } }
        }.navigationViewStyle(.stack)
    }
    private var editions: [StrataRelease.Edition] { StrataRelease.Edition.allCases.filter { update.found?.files[$0] != nil } }
    private func size(_ item: StrataRelease.Edition) -> String { ByteCountFormatter.string(fromByteCount: update.found?.files[item]?.bytes ?? 0, countStyle: .file) }
    private func choice(_ title: String, note: String?, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).foregroundStyle(.primary)
                    if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 8)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.blue : Color.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func start() {
        guard let way, !working else { return }
        working = true; failure = nil
        Task {
            failure = await update.install(edition, with: way)
            working = false
            if failure == nil { close() }
        }
    }
}

/// In Settings › About.
struct StrataUpdateSection: View {
    @ObservedObject private var update = StrataUpdate.shared
    @AppStorage(StrataUpdate.onKey, store: LCUtils.appGroupUserDefault) private var on = true
    @AppStorage(StrataUpdate.betaKey, store: LCUtils.appGroupUserDefault) private var beta = false
    @State private var checked = false
    /// The page it is on shows the update.
    @Binding var showing: Bool
    var body: some View {
        Section("Updates") {
            Toggle("Check daily", isOn: $on)
            StrataNotedToggle(title: "Beta updates", note: beta ? "On: releases and betas" : "Off: releases only", isOn: Binding(get: { beta }, set: { beta = $0; checked = false; update.startOver() }))
                .disabled(update.busy)
            if let found = update.found {
                Button("Update to " + found.title) { showing = true }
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
