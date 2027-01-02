import SwiftUI
import UIKit

/// Backs up and restores game saves through a folder the person chose, usually in iCloud Drive.
@MainActor final class StrataSaves: ObservableObject {
    static let shared = StrataSaves()
    static let autoKey = "StrataSavesAuto", latestKey = "StrataSavesLatestOnly"
    private static let folderKey = "StrataSavesFolder"
    struct Row: Identifiable {
        let game: StrataSaveGame
        let app: LCAppModel
        /// Set when the app has more than one data folder.
        let detail: String?
        var report: StrataSaveStore.Report?
        var problem: String?
        var id: String { game.id }
        var state: StrataSaveStore.State { report?.state ?? (problem == nil ? .none : .waiting) }
    }
    @Published private(set) var rows: [Row] = []
    @Published private(set) var busy: String?
    @Published private(set) var folder: String?
    @Published var note: String?
    /// Saves in the folder that belong to no game here.
    @Published private(set) var others: [StrataSaveStore.Shelf] = []
    private let queue = DispatchQueue(label: "omni.saves", qos: .userInitiated)
    private var store: StrataSaveStore?
    private var root: URL?
    private var started = false
    /// The page was opened while something else was running.
    private var wanted = false

    private var defaults: UserDefaults { LCUtils.appGroupUserDefault }
    private var latestOnly: Bool { defaults.bool(forKey: Self.latestKey) }
    private var automatic: Bool { defaults.object(forKey: Self.autoKey) as? Bool ?? true }

    // MARK: The folder

    private func open() throws -> StrataSaveStore {
        if let store { return store }
        guard let data = defaults.data(forKey: Self.folderKey) else { throw StrataSaveError("Choose a folder first.") }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else { throw StrataSaveError("Omni can’t open the folder any more. Choose it again.") }
        return try use(url)
    }
    private func use(_ url: URL) throws -> StrataSaveStore {
        _ = url.startAccessingSecurityScopedResource()
        guard let group = LCSharedUtils.appGroupPath() else { throw StrataSaveError("Omni’s shared folder is unavailable.") }
        let state = group.appendingPathComponent("Library/StrataSaves", isDirectory: true)
        guard url.lastPathComponent != "Saves" else { throw StrataSaveError("Choose the folder that holds Saves, not Saves itself.") }
        let store = try StrataSaveStore(root: url.appendingPathComponent("Games", isDirectory: true), state: state, device: StrataDevice.folder, old: url.appendingPathComponent("Saves", isDirectory: true))
        root?.stopAccessingSecurityScopedResource()
        root = url; self.store = store; folder = url.lastPathComponent
        return store
    }
    func choose(_ url: URL) {
        guard busy == nil else { return }
        let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = LCUtils.bookmark(for: url) else { note = "Omni can’t keep access to this folder. Choose another one."; return }
        let before = root?.standardizedFileURL.path ?? (try? open()).flatMap { _ in root?.standardizedFileURL.path }
        do {
            _ = try use(url); defaults.set(data, forKey: Self.folderKey); refresh()
            if before != url.standardizedFileURL.path { StrataBackup.shared.forget() }
            StrataBackup.shared.run()
        } catch { note = error.localizedDescription }
    }
    /// Holds Games and Omni UI.
    func mainFolder() throws -> URL {
        _ = try open()
        guard let root else { throw StrataSaveError("Choose a folder first.") }
        return root
    }
    var ready: Bool { defaults.data(forKey: Self.folderKey) != nil }

    // MARK: Games

    private func current() -> [Row] {
        let model = DataManager.shared.model
        let apps = model.isHiddenAppUnlocked ? model.apps + model.hiddenApps : model.apps
        var found: [(LCAppModel, LCContainer)] = []
        for app in apps where !(app.appInfo is StrataPhoneAppInfo) && !(app.appInfo is BuiltInSideStoreAppInfo) && !(app.appInfo is StrataSettingsAppInfo) {
            // Data kept on another drive is left alone.
            for container in app.uiContainers where container.storageBookMark == nil { found.append((app, container)) }
        }
        let games = found.map { app, container -> StrataSaveGame in
            let own = StrataSaveGame.clean(app.appInfo.displayName())
            return StrataSaveGame(bundle: container.appIdentifier ?? app.bundleIdentifier, name: own.isEmpty ? StrataSaveGame.safe(container.name) : own, rawName: container.name, folder: container.folderName, url: container.containerURL)
        }
        let named = StrataSaveGame.named(games)
        return found.indices.map { index in
            Row(game: named[index], app: found[index].0, detail: found[index].0.uiContainers.count > 1 ? found[index].1.name : nil)
        }
    }
    /// The game holds a lock on its data while it is open, also when it waits in the background.
    private nonisolated static func locked<T>(_ game: StrataSaveGame, _ work: () throws -> T) throws -> T {
        guard let group = LCSharedUtils.appGroupPath() else { throw StrataSaveError("Omni’s shared folder is unavailable.") }
        let lease: StrataGuestDataLease
        do { lease = try StrataGuestDataLease(container: game.folder, groupRoot: group) } catch { throw StrataSaveError("Close " + game.name + " first.") }
        defer { lease.release() }
        return try work()
    }
    private func running(_ row: Row) -> Bool {
        if LCSharedUtils.getContainerUsingLCScheme(withFolderName: row.game.folder) != nil { return true }
        if #available(iOS 16.0, *) { return MultitaskManager.isUsing(container: row.game.folder) }
        return false
    }

    /// Runs one job at a time off the main thread, and asks iOS for time to finish when Omni is left.
    private func perform<T>(_ title: String?, _ work: @escaping (StrataSaveStore) throws -> T, done: @escaping (Result<T, Error>) -> Void) {
        let store: StrataSaveStore
        do { store = try open() } catch { if title != nil { note = error.localizedDescription }; done(.failure(error)); return }
        busy = title ?? "Backing up…"
        let time = UIApplication.shared.beginBackgroundTask(withName: "Game saves")
        queue.async {
            let result = Result { try work(store) }
            DispatchQueue.main.async {
                self.busy = nil
                done(result)
                if self.wanted { self.refresh() }
                if time != .invalid { UIApplication.shared.endBackgroundTask(time) }
            }
        }
    }
    func refresh() {
        guard ready else { return }
        guard busy == nil else { wanted = true; return }
        wanted = false
        let rows = current(), games = rows.map { $0.game }, latestOnly = latestOnly
        // Also those that aren't listed: hidden games, and data on another drive.
        var bundles = Set(games.map(\.bundle))
        for app in DataManager.shared.model.apps + DataManager.shared.model.hiddenApps {
            bundles.insert(app.bundleIdentifier)
            for container in app.uiContainers { if let own = container.appIdentifier { bundles.insert(own) } }
        }
        let here = bundles
        perform("Checking…", { store -> ([String: Result<StrataSaveStore.Report, Error>], [StrataSaveStore.Shelf]) in
            let shelves = try store.shelves()
            var all: [String: Result<StrataSaveStore.Report, Error>] = [:]
            for game in games {
                all[game.id] = Result {
                    let report = try store.report(game, shelves: shelves, games: games)
                    guard latestOnly, Self.clean(game, report, store) else { return report }
                    return try store.report(game, shelves: try store.shelves(), games: games)
                }
            }
            let known = Set(all.values.compactMap { try? $0.get() }.flatMap { $0.backups.map(\.id) })
            // While one game can't be read, its saves could look like nobody's.
            let sure = !all.values.contains { (try? $0.get()) == nil }
            let others = shelves.filter { shelf in sure && !shelf.backups.isEmpty && !shelf.backups.contains { known.contains($0.id) || here.contains($0.manifest.bundle) } }
            return (all, others)
        }) { result in
            switch result {
            case .failure(let error): self.note = error.localizedDescription
            case .success(let (reports, others)):
                self.others = others
                var next = rows
                for index in next.indices {
                    switch reports[next[index].id] {
                    case .success(let report): next[index].report = report
                    case .failure(let error): next[index].problem = error.localizedDescription
                    case nil: break
                    }
                }
                self.rows = next
            }
        }
    }

    /// True when older backups were deleted. A newest backup that can't be checked keeps them all.
    private nonisolated static func clean(_ game: StrataSaveGame, _ report: StrataSaveStore.Report, _ store: StrataSaveStore) -> Bool {
        do { return try store.keepLatest(game, report) > 0 } catch { NSLog("[Omni] keeping older backups: %@", error.localizedDescription); return false }
    }

    /// What a game's backups take in iCloud, once they have been read.
    func cloudBytes(folder: String) -> Int64? {
        guard let report = rows.first(where: { $0.game.folder == folder })?.report else { return nil }
        return report.backups.reduce(0) { $0 + ($1.manifest.bytes ?? 0) }
    }

    // MARK: Actions

    private nonisolated static func backUp(_ game: StrataSaveGame, _ games: [StrataSaveGame], _ store: StrataSaveStore, kind: String, latest: StrataSaveStore.Backup?) throws {
        // The game is locked only for the copy, not for the upload.
        let snapshot = try locked(game) { () -> StrataSaveStore.Snapshot in
            try store.recover(game)
            return try store.snapshot(game, include: StrataSaveStore.include(latest))
        }
        defer { store.discard(snapshot) }
        try store.store(snapshot, of: game, kind: kind, shelves: try store.shelves(), games: games)
    }
    private nonisolated static func restore(_ backup: StrataSaveStore.Backup, _ game: StrataSaveGame, _ games: [StrataSaveGame], _ store: StrataSaveStore) throws {
        let fetched = try store.fetch(backup, for: game)
        defer { store.discard(fetched) }
        try locked(game) {
            try store.recover(game)
            // The save being replaced goes to iCloud first. If that fails, nothing is replaced.
            let safety = try store.snapshot(game, include: fetched.include)
            defer { store.discard(safety) }
            if !safety.files.isEmpty, safety.hashes != fetched.hashes { try store.store(safety, of: game, kind: "pre-restore", shelves: try store.shelves(), games: games) }
            try store.replace(game, with: fetched, from: backup)
        }
    }
    func backUp(_ row: Row) {
        guard busy == nil else { return }
        guard !running(row) else { note = "Close " + row.game.name + " first."; return }
        let games = current().map { $0.game }, game = row.game
        perform("Backing up…", { store in
            // The same save twice would only look newer to other devices and to the script.
            let report = try store.report(game, shelves: try store.shelves(), games: games)
            guard report.state != .same else { return }
            try Self.backUp(game, games, store, kind: "manual", latest: report.latest)
        }) { self.finish($0) }
    }
    func restore(_ backup: StrataSaveStore.Backup, _ row: Row) {
        guard busy == nil else { return }
        guard !running(row) else { note = "Close " + row.game.name + " first."; return }
        let games = current().map { $0.game }, game = row.game
        perform("Restoring…", { try Self.restore(backup, game, games, $0) }) { self.finish($0) }
    }
    func delete(_ backup: StrataSaveStore.Backup) {
        guard busy == nil else { return }
        perform("Deleting…", { try $0.delete(backup) }) { self.finish($0) }
    }
    /// Every save of games that aren't here.
    func delete(_ shelves: [StrataSaveStore.Shelf]) {
        guard busy == nil, !shelves.isEmpty else { return }
        perform("Deleting…", { store in for shelf in shelves { try store.delete(shelf) } }) { self.finish($0) }
    }
    private func finish(_ result: Result<Void, Error>) {
        if case .failure(let error) = result { note = error.localizedDescription }
        refresh()
    }
    var waitingUp: [Row] { rows.filter { $0.state == .newer || $0.state == .first } }
    var waitingDown: [Row] { rows.filter { $0.state == .older } }
    /// Only the clear cases. Games that need a choice are never touched here.
    func syncAll() {
        guard busy == nil else { return }
        let up = waitingUp.filter { !running($0) }, down = waitingDown.filter { !running($0) }
        let open = waitingUp.count + waitingDown.count - up.count - down.count
        let games = current().map { $0.game }
        let ups = up.map { ($0.game, $0.report?.latest) }, downs = down.compactMap { row in row.report?.latest.map { (row.game, $0) } }
        perform("Syncing…", { store -> [String] in
            var problems: [String] = []
            for (game, latest) in ups { do { try Self.backUp(game, games, store, kind: "sync", latest: latest) } catch { problems.append(game.name + ": " + error.localizedDescription) } }
            for (game, backup) in downs {
                do {
                    // Played since the list was made: ask again instead of replacing it.
                    let state = try store.report(game, shelves: try store.shelves(), games: games).state
                    guard state == .older else { continue }
                    try Self.restore(backup, game, games, store)
                } catch { problems.append(game.name + ": " + error.localizedDescription) }
            }
            return problems
        }) { result in
            var problems = (try? result.get()) ?? []
            if case .failure(let error) = result { problems = [error.localizedDescription] }
            if open > 0 { problems.append(open == 1 ? "1 open game was skipped." : "\(open) open games were skipped.") }
            if !problems.isEmpty { self.note = problems.joined(separator: "\n") }
            self.refresh()
        }
    }

    // MARK: After playing

    /// Called once Omni is on screen; from then on it looks after every game that closes.
    func start() {
        guard !started else { return }
        started = true
        // A restore that was cut off is undone before anything else, whether or not backups are on.
        let games = current().map { $0.game }
        queue.async {
            for game in games where FileManager.default.fileExists(atPath: game.url.appendingPathComponent(".omni-restore").path) {
                guard let group = LCSharedUtils.appGroupPath(), let store = try? StrataSaveStore(root: group, state: group.appendingPathComponent("Library/StrataSaves"), device: "") else { continue }
                do { try Self.locked(game) { try store.recover(game) } } catch { NSLog("[Omni] saves: %@", error.localizedDescription) }
            }
        }
        if ready { perform(nil, { $0.tidy(games) }) { _ in self.afterPlaying() } }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in Task { @MainActor in StrataSaves.shared.afterPlaying(); StrataSaves.shared.pullNewer() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { Task { @MainActor in self.pullNewer() } }
    }
    /// The game needs a moment to let go of its data.
    func gameClosed() {
        for wait in [2.0, 8.0] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { Task { @MainActor in self.afterPlaying() } } }
    }
    /// Backs up saves that changed since the last sync. Never restores, and only for games backed up here before.
    func afterPlaying() {
        guard started, automatic, ready, busy == nil else { return }
        let games = current().map { $0.game }, latestOnly = latestOnly
        perform(nil, { store -> Int in
            var count = 0
            // Looks only at this device first, so nothing is downloaded when nothing changed.
            for game in games where (try? store.changed(game)) == true {
                do {
                    let report = try store.report(game, shelves: try store.shelves(), games: games)
                    guard report.state == .newer else { continue }
                    try Self.backUp(game, games, store, kind: "auto", latest: report.latest); count += 1
                    let after = try store.report(game, shelves: try store.shelves(), games: games)
                    if latestOnly { _ = Self.clean(game, after, store) } else { store.prune(after.backups) }
                } catch { NSLog("[Omni] save backup: %@", error.localizedDescription) }
            }
            return count
        }) { result in if let count = try? result.get(), count > 0, !self.rows.isEmpty { self.refresh() } }
    }
    static let pullKey = "StrataSavesPull"
    /// Brings saves played on another device, where nothing changed here since the last sync, so that no choice is
    /// needed. The save it replaces goes to the backup first, as with any restore.
    func pullNewer() {
        guard started, automatic, ready, busy == nil, defaults.object(forKey: Self.pullKey) as? Bool ?? true else { return }
        let rows = current().filter { !running($0) }, games = current().map { $0.game }, wanted = rows.map { $0.game }
        guard !wanted.isEmpty else { return }
        perform(nil, { store -> [String] in
            var brought: [String] = []
            // Only games synced here before: a first meeting of two saves is the person's choice.
            for game in wanted where store.baseline(game) != nil {
                do {
                    let report = try store.report(game, shelves: try store.shelves(), games: games)
                    guard report.state == .older, let latest = report.latest else { continue }
                    try Self.restore(latest, game, games, store)
                    brought.append(game.name)
                } catch { NSLog("[Omni] newer save: %@", error.localizedDescription) }
            }
            return brought
        }) { result in if let brought = try? result.get(), !brought.isEmpty { NSLog("[Omni] newer saves: %@", brought.joined(separator: ", ")); if !self.rows.isEmpty { self.refresh() } } }
    }
    func show() { if store == nil, ready { _ = try? open() }; refresh() }
}

struct StrataSavesView: View {
    @ObservedObject private var saves = StrataSaves.shared
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    @AppStorage(StrataSaves.autoKey, store: LCUtils.appGroupUserDefault) private var automatic = true
    @AppStorage(StrataSaves.latestKey, store: LCUtils.appGroupUserDefault) private var latestOnly = false
    @AppStorage(StrataSaves.pullKey, store: LCUtils.appGroupUserDefault) private var pulls = true
    @State private var limiting = false
    @State private var choosing = false
    @State private var confirming = false

    var body: some View {
        List {
            if saves.ready { content } else {
                Section { Button("Choose main folder") { choosing = true } } footer: { Text("In iCloud Drive. It gets a folder for each game, and Omni UI for Omni itself.") }
            }
        }
        .navigationTitle("Backup & Saves").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { if saves.busy != nil { ProgressView() } } }
        .onAppear { saves.show() }
        .refreshable { saves.refresh() }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            switch result { case .success(let url): saves.choose(url); case .failure(let error): saves.note = error.localizedDescription }
        }
        .alert("Sync now?", isPresented: $confirming) {
            Button("Sync") { saves.syncAll() }
            Button("Cancel", role: .cancel) {}
        } message: { Text(plan) }
        .alert("Keep only the latest?", isPresented: $limiting) {
            Button("Delete older backups", role: .destructive) { latestOnly = true; saves.refresh() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Older backups are deleted from iCloud on all your devices, once the latest is checked and uploaded. The save replaced by a restore stays for a day.") }
        .strataSavesNote(saves)
    }
    private var plan: String {
        var parts: [String] = []
        let up = saves.waitingUp.count, down = saves.waitingDown.count
        if up > 0 { parts.append("Back up: \(up)") }
        if down > 0 { parts.append("Get from iCloud: \(down)") }
        return parts.joined(separator: "\n")
    }
    @ViewBuilder private var content: some View {
        let rows = saves.rows
        let ask = rows.filter { [.both, .choose, .missing, .waiting].contains($0.state) }
        let go = saves.waitingUp + saves.waitingDown
        let same = rows.filter { $0.state == .same }, none = rows.filter { $0.state == .none }
        Section {
            Button { choosing = true } label: {
                HStack { Text("Main folder").foregroundStyle(.primary); Spacer(); Text(saves.folder ?? "Choose").foregroundStyle(.secondary) }.contentShape(Rectangle())
            }.buttonStyle(.strataPlain).disabled(saves.busy != nil)
        }
        StrataBackupSection()
        Section {
            Toggle("Back up saves after playing", isOn: $automatic)
            if automatic { Toggle("Get newer saves from my other devices", isOn: $pulls) }
            Toggle("Keep only the latest save", isOn: Binding(get: { latestOnly }, set: { on in if on { limiting = true } else { latestOnly = false } }))
        } footer: { Text("Automatic after a game’s first backup.") }
        if !go.isEmpty { Section { Button("Sync now") { confirming = true }.disabled(saves.busy != nil) } }
        section("Choose a save", ask); section("To sync", go); section("Up to date", same); section("No save yet", none)
        if rows.isEmpty { Section { Text(saves.busy ?? "No games").foregroundStyle(.secondary) } }
    }
    @ViewBuilder private func section(_ title: String, _ rows: [StrataSaves.Row]) -> some View {
        if !rows.isEmpty { Section(title.ui) { ForEach(rows) { row in link(row) } } }
    }
    private func link(_ row: StrataSaves.Row) -> some View {
        NavigationLink { StrataSaveDetail(id: row.id) } label: {
            HStack(spacing: 12) {
                LiveBoardIconImage(app: row.app, dark: false).frame(width: 40, height: 40).strataIcon(radius: 9, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: names.name(row.app) + (row.detail.map { " · " + $0 } ?? "")).lineLimit(1)
                    Text(StrataSaveDetail.title(row.state)).font(.caption).foregroundStyle(StrataSaveDetail.tint(row.state))
                }
            }
        }
    }
}

private extension View {
    func strataSavesNote(_ saves: StrataSaves) -> some View {
        alert("Game Saves", isPresented: Binding(get: { saves.note != nil }, set: { if !$0 { saves.note = nil } })) { Button("OK") { saves.note = nil } } message: { Text(saves.note ?? "") }
    }
}

struct StrataSaveDetail: View {
    let id: String
    @ObservedObject private var saves = StrataSaves.shared
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    @State private var restoring: StrataSaveStore.Backup?
    @State private var deleting: StrataSaveStore.Backup?

    static func title(_ state: StrataSaveStore.State) -> String {
        switch state {
        case .none: return "No save"
        case .first: return "Not backed up"
        case .same: return "Up to date"
        case .newer: return "Newer here"
        case .older: return "Newer in iCloud"
        case .both: return "Changed here and in iCloud"
        case .choose: return "Two different saves"
        case .missing: return "Backup missing in iCloud"
        case .waiting: return "Couldn’t be read yet"
        }
    }
    static func tint(_ state: StrataSaveStore.State) -> Color {
        switch state {
        case .both, .choose, .missing, .waiting: return .orange
        case .first, .newer, .older: return .blue
        case .same: return .green
        case .none: return .secondary
        }
    }
    var body: some View {
        List {
            if let row = saves.rows.first(where: { $0.id == id }) { content(row) }
        }
        .navigationTitle(saves.rows.first { $0.id == id }.map { names.name($0.app) } ?? "Game Saves").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { if saves.busy != nil { ProgressView() } } }
        .alert("Restore this save?", isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }), presenting: restoring) { backup in
            Button("Restore", role: .destructive) { if let row = saves.rows.first(where: { $0.id == id }) { saves.restore(backup, row) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("The save on this device is replaced. A safety copy goes to iCloud first.") }
        .alert("Delete this backup?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { backup in
            Button("Delete", role: .destructive) { saves.delete(backup) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("It is deleted from iCloud on all your devices.") }
        .strataSavesNote(saves)
    }
    @ViewBuilder private func content(_ row: StrataSaves.Row) -> some View {
        let report = row.report
        Section {
            Text(Self.title(row.state)).foregroundStyle(Self.tint(row.state))
            if let hint = report?.hint, !hint.isEmpty { Text(hint).font(.footnote).foregroundStyle(.secondary) }
            if let problem = row.problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
            if let local = report?.local { side("This device", local.changed, local.files, local.bytes) }
            if let latest = report?.latest { side("iCloud", latest.manifest.played ?? latest.manifest.created, latest.manifest.files, latest.manifest.bytes) }
        }
        Section {
            if report?.local != nil, row.state != .waiting, row.state != .same { Button(report?.latest == nil ? "Back up" : "Back up this device’s save") { saves.backUp(row) } }
            if let latest = report?.latest, row.state != .same { Button("Use iCloud’s save") { restoring = latest } }
        }.disabled(saves.busy != nil)
        if let backups = report?.backups, !backups.isEmpty {
            Section("Backups") {
                ForEach(backups) { backup in
                    Button { restoring = backup } label: { line(backup) }.buttonStyle(.strataPlain).disabled(saves.busy != nil || !backup.manifest.usable)
                        .swipeActions { Button("Delete") { deleting = backup }.tint(.red) }
                }
            }
        }
    }
    private func side(_ title: String, _ date: Date, _ files: Int, _ bytes: Int64?) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                Text(date.omni(date: .abbreviated, time: .shortened))
                Text((files == 1 ? "1 file" : "\(files) files") + (bytes.map { " · " + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "")).font(.caption)
            }.foregroundStyle(.secondary)
        }
    }
    private func line(_ backup: StrataSaveStore.Backup) -> some View {
        let manifest = backup.manifest
        let kind = !manifest.usable ? "Incomplete" : manifest.kind == "pre-restore" ? "Safety copy" : manifest.kind == "auto" ? "Automatic" : "Backup"
        return HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(manifest.created.omni(date: .abbreviated, time: .shortened)).foregroundStyle(.primary)
                Text(kind + (manifest.device.isEmpty ? "" : " · " + manifest.device)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.contentShape(Rectangle())
    }
}
