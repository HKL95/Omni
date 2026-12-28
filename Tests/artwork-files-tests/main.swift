import Foundation
let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent("StrataArtworkTest-" + UUID().uuidString)
defer { try? fm.removeItem(at: root) }
let legacy = root.appendingPathComponent("Legacy")
try fm.createDirectory(at: legacy, withIntermediateDirectories: true)
let bytes = Data([1, 8, 19, 255])
try bytes.write(to: legacy.appendingPathComponent("old.jpg"))
let files = LiveBoardArtworkFiles(directory: root.appendingPathComponent("Documents/Artwork"), legacyDirectory: legacy)
let input = ["cinematic:cover:local:AngryBirds.app": "old.jpg", "bigPicture:portrait:local:AngryBirds.app": "old.jpg", "cover:local:Legacy.app": "old.jpg", "bigPicture:background:local:Missing.app": "missing.jpg"]
let output = try files.migrate(input)
precondition(output.count == input.count)
precondition(output["cinematic:cover:local:AngryBirds.app"]!.hasPrefix("Cinematic/Covers/"))
precondition(output["bigPicture:portrait:local:AngryBirds.app"]!.hasPrefix("Big Picture/Portraits/"))
precondition(output["cover:local:Legacy.app"]!.hasPrefix("Big Picture/Covers/"))
precondition(output["bigPicture:background:local:Missing.app"] == "missing.jpg")
for (key, file) in output where key != "bigPicture:background:local:Missing.app" {
    let read = try Data(contentsOf: files.existingURL(file)!)
    precondition(read == bytes)
}
precondition(fm.fileExists(atPath: legacy.appendingPathComponent("old.jpg").path))
let repeated = try files.migrate(output)
precondition(repeated == output, "Migration must be idempotent")
precondition(files.visibleURL("../escape.jpg") == nil)
precondition(files.visibleURL("/escape.jpg") == nil)
precondition(files.existingURL("../old.jpg") == nil)
precondition(LiveBoardArtworkFiles.folder(mode: "ios", kind: "cover") == nil)
print("PASS: artwork migration preserves bytes and mode assignments, legacy fallback, missing files, recovery copies, repeat migration and path containment.")

let perMode = ["switchboard:cover:local:A.app": "s.jpg", "cinematic:cover:local:A.app": "c.jpg", "cover:local:B.app": "b.jpg"]
precondition(LiveBoardArtworkFiles.assigned(perMode, kind: "cover", key: "local:A.app") == "c.jpg")
precondition(LiveBoardArtworkFiles.assigned(perMode, kind: "cover", key: "local:B.app") == "b.jpg")
precondition(LiveBoardArtworkFiles.assigned(perMode, kind: "portrait", key: "local:A.app") == nil)
var sharedMap = perMode; sharedMap[LiveBoardArtworkFiles.sharedID(kind: "cover", key: "local:A.app")] = "new.jpg"
precondition(LiveBoardArtworkFiles.assigned(sharedMap, kind: "cover", key: "local:A.app") == "new.jpg")
print("PASS: one picture per game serves every interface, with earlier per-interface pictures as fallback.")
precondition(LiveBoardArtworkFiles.folder(mode: "shared", kind: "backgroundPortrait") == "All Interfaces/Portrait Backgrounds")
precondition(LiveBoardArtworkFiles.folder(mode: "shared", kind: "background") == "All Interfaces/Backgrounds")

let icons = LiveBoardArtworkFiles.oldIcons(["shared:portrait:local:A.app": "p.jpg", "cinematic:cover:local:A.app": "c.jpg", "portrait:local:B.app": "b.jpg", "shared:background:local:C.app": "x.jpg"])
precondition(icons == ["local:A.app": "cover", "local:B.app": "portrait"])
print("PASS: earlier landscape and portrait icons become one icon, the landscape one first.")

// Several pictures of one game
let first = LiveBoardArtworkFiles.moreID(kind: "background", key: "shared:com.a.app"), otherGame = LiveBoardArtworkFiles.moreID(kind: "background", key: "local:shared:com.a.app"), upright = LiveBoardArtworkFiles.moreID(kind: "backgroundPortrait", key: "shared:com.a.app")
precondition(LiveBoardArtworkFiles.more([first: "1", otherGame: "2", upright: "3", "shared:background:shared:com.a.app": "4"], kind: "background", key: "shared:com.a.app").map { $0.file } == ["1"])
precondition(LiveBoardArtworkFiles.owner(first) == "shared:com.a.app" && LiveBoardArtworkFiles.owner("shared:cover:local:x") == "local:x" && LiveBoardArtworkFiles.owner("cover:local:x") == "local:x")
print("PASS: more pictures.")
