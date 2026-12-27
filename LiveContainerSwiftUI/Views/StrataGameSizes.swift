import SwiftUI

/// How big each installed app is. Measured in the background only when a size order is chosen, then remembered.
@MainActor final class StrataGameSizes: ObservableObject {
    static let shared = StrataGameSizes()
    private static let key = "StrataGameSizes"
    @Published private(set) var sizes: [String: Int64]
    private var measured: Set<String> = []
    private var working = false
    private init() {
        let saved = LCUtils.appGroupUserDefault.dictionary(forKey: Self.key) ?? [:]
        sizes = saved.compactMapValues { ($0 as? NSNumber)?.int64Value }
    }
    func measure(_ apps: [LCAppModel]) {
        guard !working else { return }
        let waiting: [(String, String)] = apps.compactMap { app in
            let key = liveBoardAppKey(app)
            guard !measured.contains(key), !(app.appInfo is StrataPhoneAppInfo), !(app.appInfo is BuiltInSideStoreAppInfo), let path = app.appInfo.bundlePath() else { return nil }
            return (key, path)
        }
        guard !waiting.isEmpty else { return }
        working = true
        Task {
            let found = await Task.detached(priority: .utility) { waiting.map { ($0.0, Self.size($0.1)) } }.value
            var next = sizes
            for (key, size) in found { next[key] = size; measured.insert(key) }
            working = false
            if next != sizes {
                sizes = next
                LCUtils.appGroupUserDefault.set(next.mapValues { NSNumber(value: $0) }, forKey: Self.key)
            }
        }
    }
    nonisolated private static func size(_ path: String) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let files = FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: Array(keys)) else { return 0 }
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
        return sorted(apps) { app in
            let key = liveBoardAppKey(app)
            return Facts(name: LiveBoardAppCustomization.shared.name(app), opened: app.appInfo.lastLaunched as Date?, added: app.appInfo.installationDate as Date?, size: sizes[key], played: hours[key], favorite: starred.contains(key))
        }
    }
}
