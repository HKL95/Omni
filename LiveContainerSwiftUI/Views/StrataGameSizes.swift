import SwiftUI

/// How big each game is: the app with everything it keeps. Measured in the background, then remembered.
@MainActor final class StrataGameSizes: ObservableObject {
    static let shared = StrataGameSizes()
    private static let key = "StrataGameTotalSizes"
    private struct Job { let key: String; let folders: [URL] }
    @Published private(set) var sizes: [String: Int64]
    private var measured: [String: Date] = [:]
    /// The last one asked for goes first: it is the game on screen.
    private var waiting: [Job] = []
    private var working = false
    private init() {
        let saved = LCUtils.appGroupUserDefault.dictionary(forKey: Self.key) ?? [:]
        sizes = saved.compactMapValues { ($0 as? NSNumber)?.int64Value }
    }
    func measure(_ apps: [LCAppModel]) {
        for app in apps {
            let key = liveBoardAppKey(app)
            // Saves and downloads grow, so a size is good for ten minutes.
            if let last = measured[key], Date().timeIntervalSince(last) < 600 { continue }
            guard !(app.appInfo is StrataPhoneAppInfo), !(app.appInfo is BuiltInSideStoreAppInfo), let path = app.appInfo.bundlePath() else { continue }
            waiting.removeAll { $0.key == key }
            waiting.append(Job(key: key, folders: [URL(fileURLWithPath: path)] + app.uiContainers.map { $0.containerURL }))
        }
        guard !working, !waiting.isEmpty else { return }
        working = true
        Task {
            while let job = waiting.popLast() {
                let size = await Task.detached(priority: .utility) { job.folders.reduce(Int64(0)) { $0 + Self.size($1) } }.value
                measured[job.key] = Date()
                if sizes[job.key] != size { sizes[job.key] = size }
            }
            working = false
            LCUtils.appGroupUserDefault.set(sizes.mapValues { NSNumber(value: $0) }, forKey: Self.key)
        }
    }
    nonisolated private static func size(_ folder: URL) -> Int64 {
        // Data on another drive needs leave to be read.
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in files {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
        }
        return total
    }
}

/// Chooses the order games are shown in.
struct StrataSortPicker: View {
    @AppStorage(StrataLauncherSort.key, store: LCUtils.appGroupUserDefault) private var sort = StrataLauncherSort.custom
    var body: some View {
        StrataPicker("Sort games by", selection: $sort, options: StrataLauncherSort.allCases) { $0.title }
            .accessibilityIdentifier("customize.sort")
    }
}

extension StrataLauncherSort {
    static var current: Self { Self(rawValue: LCUtils.appGroupUserDefault.string(forKey: key) ?? "") ?? .custom }
    @MainActor func apply(_ apps: [LCAppModel], favorites: String, sizes: [String: Int64]) -> [LCAppModel] {
        guard self != .custom else { return apps }
        let starred = Set((try? JSONDecoder().decode([String].self, from: Data(favorites.utf8))) ?? [])
        let hours = self == .played ? StrataPlaytime.shared.log.totals : [:]
        let journal = self == .rated ? StrataJournal.all() : [:]
        return sorted(apps) { app in
            let key = liveBoardAppKey(app)
            return Facts(name: LiveBoardAppCustomization.shared.name(app), opened: app.appInfo.lastLaunched as Date?, added: app.appInfo.installationDate as Date?, size: sizes[key], played: hours[key], favorite: starred.contains(key), stars: journal[key].flatMap { $0.stars > 0 ? $0.stars : nil })
        }
    }
}
