import SwiftUI
import UIKit

/// This device's name in the main folder. Each device keeps its own settings and layouts there.
enum StrataDevice {
    /// Kept by the app itself and not backed up, so two devices never share it. Since iOS 16 the system only
    /// tells "iPhone" or "iPad", hence the letters.
    static var folder: String {
        let key = "StrataDeviceFolder"
        if let known = UserDefaults.standard.string(forKey: key) { return known }
        let kind = ProcessInfo.processInfo.isiOSAppOnMac ? "Mac" : UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        let name = kind + " " + String(UUID().uuidString.prefix(4))
        UserDefaults.standard.set(name, forKey: key)
        return name
    }
}

/// Keeps Omni's settings, pictures, music and controller layouts in the main folder, next to the game saves.
@MainActor final class StrataBackup: ObservableObject {
    static let shared = StrataBackup()
    static let onKey = "StrataBackupOn"
    private static let seenKey = "StrataBackupSeen", listKey = "StrataBackupList"
    @Published private(set) var busy: String?
    @Published private(set) var date: Date?
    /// From the last run of Omni, until this one has looked.
    private lazy var before: Date? = defaults.data(forKey: Self.listKey).flatMap { try? JSONDecoder().decode(StrataBackupStore.Manifest.self, from: $0) }?.date
    var last: Date? { date ?? before }
    /// A backup from elsewhere that waits for a choice.
    @Published private(set) var other: StrataBackupStore.Manifest?
    @Published private(set) var problem: String?
    /// Files that didn't arrive, once asked to restore.
    @Published var missing: Int?
    @Published var finished = false
    /// Where the restore now asked for comes from, for "Restore without them".
    private(set) var source: URL?
    private let queue = DispatchQueue(label: "omni.backup", qos: .utility)
    private var started = false
    private var defaults: UserDefaults { LCUtils.appGroupUserDefault }
    var on: Bool { defaults.object(forKey: Self.onKey) as? Bool ?? true }

    private static var library: URL? { LCSharedUtils.appGroupPath()?.appendingPathComponent("Library", isDirectory: true) }
    private static var stage: URL { FileManager.default.temporaryDirectory.appendingPathComponent("OmniRestore", isDirectory: true) }
    /// The other devices with a backup in this folder; "Earlier backup" is one from before each device had its own.
    var others: [(name: String, folder: URL)] {
        guard let main = try? StrataSaves.shared.mainFolder() else { return [] }
        let devices = main.appendingPathComponent("Devices", isDirectory: true)
        var found = ((try? FileManager.default.contentsOfDirectory(atPath: devices.path)) ?? []).filter { !$0.hasPrefix(".") && $0 != StrataDevice.folder }.sorted()
            .map { (name: $0, folder: devices.appendingPathComponent($0, isDirectory: true)) }
        if FileManager.default.fileExists(atPath: main.appendingPathComponent("Omni UI").path) { found.append((name: "Earlier backup", folder: main)) }
        return found
    }
    private func store(from other: URL? = nil) throws -> StrataBackupStore {
        let main = try StrataSaves.shared.mainFolder()
        let root = other ?? main.appendingPathComponent("Devices/" + StrataDevice.folder, isDirectory: true)
        if other == nil { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        guard let library = Self.library else { throw StrataSaveError("Omni’s shared folder is unavailable.") }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0], support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let owners = StrataGameFiles.owners(), names = StrataGameFiles.names(Set(owners.values))
        return StrataBackupStore(root: root, parts: [
            "Settings": library.appendingPathComponent("StrataBackup/Settings"),
            StrataBackupDetails.part: details(library),
            "Wallpapers": documents.appendingPathComponent("Artwork/Wallpapers"),
            "Game Pictures": documents.appendingPathComponent("Artwork"),
            "Game Music": documents.appendingPathComponent("Sounds"),
            "Game Icons": support.appendingPathComponent("Strata/Icons"),
            "Original Pictures": support.appendingPathComponent("Strata/Originals"),
            "Widget Photos": support.appendingPathComponent("Strata/Widgets"),
            "Controllers": library.appendingPathComponent("StrataPads"),
            "Playtime": library.appendingPathComponent("StrataPlaytime"),
        ], owner: { path in owners[path].flatMap { names[$0] } })
    }
    private func details(_ library: URL) -> URL { library.appendingPathComponent("StrataBackup/Games") }
    private static var foundMusic: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Sounds/Found Music.json") }
    private static var settings: URL? { library?.appendingPathComponent("StrataBackup/" + StrataBackupStore.settings) }

    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in Task { @MainActor in StrataBackup.shared.run() } }
        run()
    }
    func turn(_ on: Bool) {
        defaults.set(on, forKey: Self.onKey); objectWillChange.send()
        problem = nil; if on { run() } else { other = nil }
    }
    /// `full` checks every file in the folder. `replacing` overwrites a backup from elsewhere, after asking.
    func run(full: Bool = false, replacing: Bool = false) {
        guard on, StrataSaves.shared.ready, busy == nil, !finished, let settings = Self.settings else { return }
        let store: StrataBackupStore
        do {
            store = try self.store()
            try StrataBackupSettings.save(defaults, to: settings, games: StrataGameFiles.folders(), found: Self.foundMusic, details: Self.library.map(details))
        } catch { problem = error.localizedDescription; return }
        let seen = defaults.string(forKey: Self.seenKey), known = defaults.data(forKey: Self.listKey).flatMap { try? JSONDecoder().decode(StrataBackupStore.Manifest.self, from: $0) }
        let device = StrataDevice.folder
        busy = "Backing up…"
        let time = UIApplication.shared.beginBackgroundTask(withName: "Omni backup")
        queue.async {
            let result = Result { () -> (StrataBackupStore.Manifest?, StrataBackupStore.Manifest?) in
                switch try store.state(seen: seen) {
                case .none: return (try store.backUp(over: nil, device: device, full: full), nil)
                case .mine(let last): return (try store.backUp(over: last, device: device, full: full), nil)
                case .other(let found):
                    guard replacing else { return (nil, found) }
                    return (try store.backUp(over: found, device: device, full: true), nil)
                }
            }
            DispatchQueue.main.async {
                self.busy = nil
                switch result {
                case .success(let (made, found)):
                    self.problem = nil; self.other = found
                    if let made { self.remember(made) } else { self.date = nil }
                case .failure(let error): self.problem = error.localizedDescription; self.date = known?.date
                }
                if time != .invalid { UIApplication.shared.endBackgroundTask(time) }
            }
        }
    }
    private func remember(_ made: StrataBackupStore.Manifest) {
        date = made.date; defaults.set(made.id, forKey: Self.seenKey)
        if let data = try? JSONEncoder().encode(made) { defaults.set(data, forKey: Self.listKey) }
    }
    /// The files of the last backup, with their sizes.
    var files: [String: StrataBackupStore.Entry] { defaults.data(forKey: Self.listKey).flatMap { try? JSONDecoder().decode(StrataBackupStore.Manifest.self, from: $0) }?.files ?? [:] }
    /// Another folder is another backup.
    func forget() { defaults.removeObject(forKey: Self.seenKey); defaults.removeObject(forKey: Self.listKey); other = nil; date = nil; before = nil; problem = nil }

    /// Everything is fetched first. `anyway` goes on without files that didn't arrive.
    /// `from` another device's folder; nil: this device's own.
    func restore(anyway: Bool = false, from other: URL? = nil) {
        guard busy == nil, let settings = Self.settings else { return }
        let store: StrataBackupStore
        do { store = try self.store(from: other) } catch { problem = error.localizedDescription; return }
        source = other
        busy = "Restoring…"; missing = nil
        let stage = Self.stage, time = UIApplication.shared.beginBackgroundTask(withName: "Omni restore")
        queue.async {
            let result = Result { () -> (Int, StrataBackupStore.Manifest) in
                guard let found = try store.manifest() else { throw StrataSaveError("There is no backup in this folder.") }
                let gone = try store.fetch(found, to: stage)
                guard !gone.contains(StrataBackupStore.settings) else { throw StrataSaveError("The backup is still downloading from iCloud. Try again soon.") }
                if !gone.isEmpty, !anyway { return (gone.count, found) }
                try store.apply(found, from: stage)
                return (0, found)
            }
            DispatchQueue.main.async {
                self.busy = nil
                switch result {
                case .success(let (gone, found)):
                    if gone > 0 { self.missing = gone } else {
                        do {
                            let lists = found.files.keys.filter { $0.hasPrefix(StrataBackupDetails.part + "/") }.sorted().compactMap(store.local)
                            try StrataBackupSettings.load(settings, into: self.defaults, details: lists, found: Self.foundMusic)
                            self.other = nil; self.problem = nil
                            // What came from another device isn't this device's backup.
                            if self.source == nil { self.remember(found) }
                            self.finished = true
                        } catch { self.problem = error.localizedDescription }
                    }
                case .failure(let error): self.problem = error.localizedDescription
                }
                if time != .invalid { UIApplication.shared.endBackgroundTask(time) }
            }
        }
    }
    /// Omni reads its settings while it starts.
    func close() { defaults.synchronize(); exit(0) }
}

/// Shown in Backup & Saves.
struct StrataBackupSection: View {
    @ObservedObject private var backup = StrataBackup.shared
    @AppStorage(StrataBackup.onKey, store: LCUtils.appGroupUserDefault) private var on = true
    @State private var asking: Ask?
    @State private var from: URL?
    private enum Ask: String, Identifiable { case restore, replace; var id: String { rawValue } }
    private var note: String {
        if let busy = backup.busy { return busy }
        if let problem = backup.problem { return problem }
        if backup.other != nil { return "Waiting for your choice" }
        if let date = backup.date { return "Backed up " + date.omni(date: .abbreviated, time: .shortened) }
        return "Settings, pictures, music, controllers, playtime"
    }
    var body: some View {
        Section {
            StrataNotedToggle(title: "Back up Omni itself", note: note, isOn: Binding(get: { on }, set: { backup.turn($0) }))
            // On this one row: a section would hand them to each of its rows.
            .alert(asking == .replace ? "Replace this backup?" : "Restore this backup?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { ask in
                if ask == .restore { Button("Restore") { backup.restore(from: from); from = nil } } else { Button("Replace", role: .destructive) { backup.run(full: true, replacing: true) } }
                Button("Cancel", role: .cancel) { from = nil }
            } message: { ask in Text(ask == .restore ? "Omni’s settings and pictures on this iPhone are replaced. Games and saves are not touched." : "The other iPhone’s settings and pictures are removed from the folder. Game saves stay.") }
            .background(
                Color.clear.alert("\(backup.missing ?? 0) files didn’t arrive", isPresented: Binding(get: { backup.missing != nil }, set: { if !$0 { backup.missing = nil } })) {
                    Button("Restore without them") { backup.restore(anyway: true, from: backup.source) }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("They may still be downloading from iCloud.") }
            )
            .background(
                Color.clear.alert("Restored", isPresented: $backup.finished) { Button("Close Omni") { backup.close() } } message: { Text("Open Omni again to see it.") }
            )
            if on {
                if let other = backup.other {
                    Text("Found a backup from \(other.device), \(other.date.omni(date: .abbreviated, time: .shortened))").font(.subheadline)
                    Button("Restore it here") { asking = .restore }
                    Button("Replace it with this iPhone’s") { asking = .replace }
                } else {
                    Button("Back up now") { backup.run(full: true) }
                    if backup.date != nil { Button("Restore") { asking = .restore } }
                    let others = backup.others
                    if !others.isEmpty {
                        Menu("Copy settings from another device") {
                            ForEach(others, id: \.folder) { other in Button(other.name) { from = other.folder; asking = .restore } }
                        }
                    }
                    Text("This device: \(StrataDevice.folder). Game saves are shared by all devices.").font(.footnote).foregroundStyle(.secondary)
                }
                NavigationLink("Games in the backup") { StrataBackupGames() }
            }
        }
        .disabled(backup.busy != nil)
    }
}
