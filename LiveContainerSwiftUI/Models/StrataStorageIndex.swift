import Foundation

/// Thread-safe running count of filesystem items visited, for on-screen progress.
final class StrataStorageProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func set(_ count: Int) { lock.lock(); value = count; lock.unlock() }
    var scanned: Int { lock.lock(); defer { lock.unlock() }; return value }
}

/// One filesystem walk supplies all per-app and category subtree totals.
/// The walk is shared by every caller (Home tools tile, Storage screen) regardless of their app-list key,
/// is reused for a few minutes, and keeps totals for directories only, so memory stays proportional to
/// the number of folders rather than the number of files.
actor StrataStorageIndex {
    static let shared = StrataStorageIndex()
    nonisolated let progress = StrataStorageProgress()
    private var roots: [String] = []
    private(set) var skippedEntries = 0
    typealias Parts = [StrataGameStorage.Kind: Int64]
    /// parts: what romfs.img, shaders and pipelines take inside each game folder and each app.
    typealias Walk = (totals: [String: Int64], parts: [String: Parts], skipped: Int)
    private var totals: [String: Int64] = [:]
    private var parts: [String: Parts] = [:]
    private var preparedAt: Date?
    private var running: (roots: [String], task: Task<Walk, Error>)?

    func prepare(_ urls: [URL], maxAge: TimeInterval = 300) async throws {
        let scanRoots = Self.collapse(urls)
        if let preparedAt, roots == scanRoots, Date().timeIntervalSince(preparedAt) < maxAge { return }
        let task: Task<Walk, Error>
        if let running, running.roots == scanRoots { task = running.task }
        else {
            running?.task.cancel()
            let progress = progress
            task = Task.detached(priority: .utility) { try Self.walk(scanRoots, progress: progress) }
            running = (scanRoots, task)
        }
        // Awaiting a Task's value does not cancel it when this caller goes away: the walk keeps going for the next caller.
        let values = try await task.value
        if running?.task == task { running = nil }
        roots = scanRoots; totals = values.totals; parts = values.parts; skippedEntries = values.skipped; preparedAt = Date()
        try Task.checkCancellation()
    }

    /// After something was deleted, the next caller scans again.
    func forget() { preparedAt = nil }
    func parts(_ url: URL) -> Parts { parts[url.standardizedFileURL.path] ?? [:] }
    func size(_ url: URL) -> Int64? {
        let path = url.standardizedFileURL.path
        guard roots.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) else { return nil }
        return totals[path] ?? 0
    }

    private static func collapse(_ urls: [URL]) -> [String] {
        let paths = Array(Set(urls.map { $0.standardizedFileURL.path })).sorted { $0.count < $1.count }
        var selected: [String] = []
        for path in paths where !selected.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { selected.append(path) }
        return selected.sorted()
    }

    /// Depth-first walk using the enumerator's level: a stack of open directories accumulates sizes and
    /// each directory's total is recorded when the walk leaves it. Symlinks are never followed.
    nonisolated static func walk(_ roots: [String], progress: StrataStorageProgress) throws -> Walk {
        let manager = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        let keySet = Set(keys)
        var totals: [String: Int64] = [:]
        var parts: [String: Parts] = [:]
        var skipped = 0
        var count = 0
        func stronger(_ kind: StrataGameStorage.Kind?, _ name: String) -> StrataGameStorage.Kind? {
            let own = StrataGameStorage.kind(name: name)
            return own == .romfs || own == .shaders || kind == nil ? own ?? kind : kind
        }
        for root in roots {
            try Task.checkCancellation()
            var stack: [(path: String, bytes: Int64, game: String?, kind: StrataGameStorage.Kind?)] = [(root, 0, nil, nil)]
            func close(to depth: Int) {
                while stack.count > max(depth, 0) {
                    let finished = stack.removeLast()
                    totals[finished.path, default: 0] += finished.bytes
                    if !stack.isEmpty { stack[stack.count - 1].bytes += finished.bytes }
                }
            }
            guard let iterator = manager.enumerator(at: URL(fileURLWithPath: root, isDirectory: true), includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in skipped += 1; return true }) else { continue }
            while let url = iterator.nextObject() as? URL {
                count += 1
                if count & 2047 == 0 { try Task.checkCancellation(); progress.set(count) }
                // An item at level L sits directly inside the L-th open directory.
                close(to: iterator.level)
                guard !stack.isEmpty else { break }
                guard let resource = try? url.resourceValues(forKeys: keySet) else { skipped += 1; continue }
                if resource.isSymbolicLink == true { continue }
                if resource.isDirectory == true {
                    let parent = stack[stack.count - 1], name = url.lastPathComponent, path = parent.path + "/" + name
                    if parent.game == nil {
                        let holder = parent.path.hasSuffix("/Data/Application") || parent.path.hasSuffix("/Applications")
                        stack.append((path, 0, holder ? path : nil, nil))
                    } else { stack.append((path, 0, parent.game, stronger(parent.kind, name))) }
                } else if resource.isRegularFile == true {
                    let size = Int64(resource.totalFileAllocatedSize ?? resource.fileAllocatedSize ?? resource.fileSize ?? 0), folder = stack[stack.count - 1]
                    stack[stack.count - 1].bytes += size
                    if let game = folder.game, let kind = stronger(folder.kind, url.lastPathComponent) { parts[game, default: [:]][kind, default: 0] += size }
                }
            }
            close(to: 0)
        }
        progress.set(count)
        return (totals, parts, skipped)
    }
}
