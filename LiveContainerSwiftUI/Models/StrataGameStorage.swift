import Foundation

/// What takes the space inside a game: its packed data, its shaders, its save and the rest.
enum StrataGameStorage {
    enum Kind: String, CaseIterable, Sendable { case romfs, shaders, pipelines, saves, caches, other }
    struct Item: Equatable, Sendable { var path: String; var size: Int64; var kind: Kind }
    struct Report: Equatable, Sendable {
        var sizes: [Kind: Int64] = [:]
        var largest: [Item] = []
        var romfs: [Item] = []
        /// Shader files the game makes again by itself.
        var rebuildable: Int64 = 0
        var files = 0
        var unreadable = 0
        var total: Int64 { sizes.values.reduce(0, +) }
    }
    static let romfsName = "romfs.img"
    private static let shaderWords = ["shader", "spirv", "glsl", "gpu_cache", "gpucache", "com.apple.metal"]
    private static let pipelineWords = ["pipeline", "vulkan", "pso"]

    /// What one file or folder name says by itself.
    static func kind(name: String) -> Kind? {
        let name = name.lowercased()
        if name == romfsName { return .romfs }
        if shaderWords.contains(where: { name.contains($0) }) { return .shaders }
        if pipelineWords.contains(where: { name.contains($0) }) { return .pipelines }
        return nil
    }
    static func kind(_ path: String) -> Kind {
        let parts = path.split(separator: "/").map { $0.lowercased() }
        if parts.last == romfsName { return .romfs }
        // A save wins over a name that only looks like a shader.
        if StrataSaveFiles.standard.contains(where: { parts.joined(separator: "/").hasPrefix($0 + "/") }) { return .saves }
        let kinds = parts.compactMap { kind(name: $0) }
        if kinds.contains(.shaders) { return .shaders }
        if kinds.contains(.pipelines) { return .pipelines }
        if parts.first == "tmp" || (parts.count > 2 && parts[0] == "library" && parts[1] == "caches") { return .caches }
        return .other
    }
    /// Only a shader file kept in something called a cache. Shaders that came with the game stay.
    static func rebuildable(_ path: String) -> Bool {
        guard [.shaders, .pipelines].contains(kind(path)) else { return false }
        let parts = path.split(separator: "/").map { $0.lowercased() }
        if parts.contains(where: { $0 == "romfs" || $0.hasSuffix(".app") || $0 == "mods" }) { return false }
        if parts.first == "tmp" || (parts.count > 2 && parts[0] == "library" && parts[1] == "caches") { return true }
        return parts.contains { $0.contains("cache") }
    }

    /// Walks a folder without following links.
    static func measure(_ root: URL) throws -> Report {
        var report = Report()
        try walk(root, failed: { report.unreadable += 1 }) { path, _, size in
            let item = Item(path: path, size: size, kind: kind(path))
            report.files += 1
            report.sizes[item.kind, default: 0] += size
            if item.kind == .romfs { report.romfs.append(item) }
            if rebuildable(path) { report.rebuildable += size }
            if report.largest.count < 5 || size > report.largest[report.largest.count - 1].size {
                report.largest = Array((report.largest + [item]).sorted { $0.size > $1.size }.prefix(5))
            }
        }
        return report
    }
    /// Deletes the shader files that are made again. Returns the bytes freed.
    static func clearShaders(_ root: URL) throws -> Int64 {
        var found: [(url: URL, size: Int64)] = []
        try walk(root, failed: {}) { path, url, size in if rebuildable(path) { found.append((url, size)) } }
        return try remove(found)
    }
    /// Deletes the packed game data in a game's documents. The game needs it again to run.
    static func deleteRomfs(_ root: URL) throws -> Int64 {
        var found: [(url: URL, size: Int64)] = []
        try walk(root, failed: {}) { path, url, size in if kind(path) == .romfs { found.append((url, size)) } }
        return try remove(found)
    }
    private static func remove(_ files: [(url: URL, size: Int64)]) throws -> Int64 {
        var freed: Int64 = 0
        for file in files { try FileManager.default.removeItem(at: file.url); freed += file.size }
        return freed
    }
    private static func walk(_ root: URL, failed: @escaping () -> Void, _ visit: (String, URL, Int64) -> Void) throws {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in failed(); return true }) else { return }
        var folders: [String] = [], count = 0
        while let url = files.nextObject() as? URL {
            count += 1
            if count & 1023 == 0 { try Task.checkCancellation() }
            // An item at level L sits inside L - 1 open folders.
            folders.removeLast(max(0, folders.count - (files.level - 1)))
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { failed(); continue }
            if values.isSymbolicLink == true { continue }
            if values.isDirectory == true { folders.append(url.lastPathComponent); continue }
            guard values.isRegularFile == true else { continue }
            visit((folders + [url.lastPathComponent]).joined(separator: "/"), url, Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0))
        }
    }
}
