import Foundation

var failed = false
func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: " + what); failed = true } }
let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent("save-share-" + UUID().uuidString)
defer { try? fm.removeItem(at: root) }
func write(_ path: String, _ text: String) {
    let url = root.appendingPathComponent(path)
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! text.write(to: url, atomically: true, encoding: .utf8)
}
func read(_ path: String) -> String? { try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) }

write("a/Documents/save/slot1", "theirs")
write("a/Documents/romfs.img", "huge")
write("b/Documents/save/slot1", "mine")
write("b/Documents/save/slot2", "mine too")
do {
    let out = root.appendingPathComponent("out")
    try StrataSaveShare.write(root.appendingPathComponent("a"), bundle: "org.game", name: "Game", to: out)
    check(read("out/files/Documents/romfs.img") == nil, "no game data")
    guard let (manifest, folder) = StrataSaveShare.read(out) else { check(false, "read"); exit(1) }
    check(manifest.bundle == "org.game", "bundle")
    try StrataSaveShare.apply(folder, manifest, to: root.appendingPathComponent("b"), safety: root.appendingPathComponent("safe"))
    check(read("b/Documents/save/slot1") == "theirs", "replaced")
    check(read("b/Documents/save/slot2") == "mine too", "others stay")
    check(read("safe/Documents/save/slot1") == "mine", "kept")
    var bad = manifest; bad.roots = ["../x"]
    check((try? StrataSaveShare.apply(folder, bad, to: root.appendingPathComponent("b"), safety: root.appendingPathComponent("safe2"))) == nil, "path escape")

    write("c/Documents/games/0100ABC/save/s", "shell")
    write("c/Documents/games/0100ABC/romfs.img", "huge")
    let shell = try StrataSaveShare.roots(root.appendingPathComponent("c"))
    check(shell == ["Documents/games/0100ABC/save"], "multi-game roots: \(shell)")
} catch { check(false, "\(error)") }
if failed { exit(1) }
print("PASS: save sharing.")
