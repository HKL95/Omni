import Foundation

func check(_ ok: Bool, _ what: String, line: Int = #line) { if !ok { print("FAIL line \(line): \(what)"); exit(1) } }
typealias Storage = StrataGameStorage
let fm = FileManager.default
let work = fm.temporaryDirectory.appendingPathComponent("omni-storage-" + UUID().uuidString)
defer { try? fm.removeItem(at: work) }
func write(_ path: String, _ size: Int) throws {
    let url = work.appendingPathComponent(path)
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(repeating: 7, count: size).write(to: url)
}
func there(_ path: String) -> Bool { fm.fileExists(atPath: work.appendingPathComponent(path).path) }

for (path, kind, again) in [
    ("Documents/romfs.img", Storage.Kind.romfs, false), ("Documents/RomFS.img", .romfs, false),
    ("Documents/shader_cache/a.bin", .shaders, true), ("Library/Caches/com.apple.metal/1/functions.data", .shaders, true),
    ("Documents/shaders/basic.glsl", .shaders, false), ("Documents/romfs/shadercache/a.bin", .shaders, false),
    ("Documents/pipeline_cache.bin", .pipelines, true), ("Documents/vulkan/config.ini", .pipelines, false),
    ("Documents/Save/shader_cache/x", .saves, false), ("Documents/Save/0/game.sav", .saves, false),
    ("Documents/Saved.txt", .other, false), ("Library/Caches/web/x", .caches, false), ("tmp/x", .caches, false), ("Documents/data.pak", .other, false)
] { check(Storage.kind(path) == kind && Storage.rebuildable(path) == again, "\(path) \(Storage.kind(path)) \(Storage.rebuildable(path))") }

for (path, size) in [("Documents/romfs.img", 900_000), ("Documents/shader_cache/deep/a.bin", 40_000), ("Documents/shader_cache/b.bin", 20_000), ("Documents/shaders/own.glsl", 8_000),
                     ("Documents/Save/shader_cache/x", 5_000), ("Documents/z.pak", 300_000), ("Library/Preferences/p.plist", 100), ("tmp/t", 100)] { try write(path, size) }
let outside = fm.temporaryDirectory.appendingPathComponent("omni-outside-" + UUID().uuidString); defer { try? fm.removeItem(at: outside) }
try fm.createDirectory(at: outside.appendingPathComponent("shader_cache"), withIntermediateDirectories: true); try Data([1]).write(to: outside.appendingPathComponent("shader_cache/keep"))
try fm.createSymbolicLink(at: work.appendingPathComponent("Documents/link_shader_cache"), withDestinationURL: outside)
let report = try Storage.measure(work)
check(report.files == 8 && report.unreadable == 0, "files \(report.files)")
check(report.largest.count == 5 && report.largest.map(\.path).prefix(3) == ["Documents/romfs.img", "Documents/z.pak", "Documents/shader_cache/deep/a.bin"], "largest \(report.largest)")
check(report.sizes[.romfs]! >= 900_000 && report.romfs.count == 1 && report.rebuildable >= 60_000 && report.rebuildable < report.sizes[.shaders]!, "sizes \(report.sizes)")

// The shared scan gives the same totals per game.
let home = work.appendingPathComponent("Omni"), game = home.appendingPathComponent("Data/Application/G1")
try write("Omni/Data/Application/G1/Documents/romfs.img", 500_000); try write("Omni/Data/Application/G1/Documents/shader_cache/pipeline/a", 30_000); try write("Omni/Data/Application/G1/Documents/pso/b", 10_000)
try write("Omni/Applications/g.app/romfs.img", 70_000); try write("Omni/Other/shader_cache/a", 90_000)
let scan = try StrataStorageIndex.walk([home.standardizedFileURL.path], progress: StrataStorageProgress())
let mine = try Storage.measure(game), part = scan.parts[game.standardizedFileURL.path]!
check(part[.romfs] == mine.sizes[.romfs] && part[.shaders] == mine.sizes[.shaders] && part[.pipelines] == mine.sizes[.pipelines], "scan \(part) \(mine.sizes)")
check(scan.parts.count == 2 && scan.parts[home.appendingPathComponent("Applications/g.app").standardizedFileURL.path]?[.romfs] ?? 0 >= 70_000, "app bundle, nothing outside games")
check(scan.totals[game.standardizedFileURL.path] == mine.total, "totals")

// Clearing takes the caches only.
check(try Storage.clearShaders(work.appendingPathComponent("Documents").deletingLastPathComponent()) >= 60_000, "freed")
check(!there("Documents/shader_cache/deep/a.bin") && !there("Documents/shader_cache/b.bin") && there("Documents/shaders/own.glsl") && there("Documents/Save/shader_cache/x") && there("Documents/romfs.img"), "only caches")
check(fm.fileExists(atPath: outside.appendingPathComponent("shader_cache/keep").path), "links are not followed")
check(try Storage.deleteRomfs(game) >= 500_000 && !there("Omni/Data/Application/G1/Documents/romfs.img") && there("Documents/romfs.img"), "only this game's romfs")
print("PASS: game storage.")
