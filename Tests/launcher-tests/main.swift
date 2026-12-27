import Foundation

// Sorting: known values first, unknown last, ties keep the user's own order.
typealias Facts = StrataLauncherSort.Facts
let day = Date(timeIntervalSince1970: 86_400)
let facts: [String: Facts] = [
    "a": Facts(name: "Zelda", opened: day, added: nil, size: 10, favorite: false),
    "b": Facts(name: "mario 10", opened: nil, added: day, size: nil, favorite: true),
    "c": Facts(name: "Mario 9", opened: day.addingTimeInterval(9), added: day.addingTimeInterval(5), size: 30, favorite: false),
]
let keys = ["a", "b", "c"]
func order(_ sort: StrataLauncherSort) -> [String] { sort.sorted(keys) { facts[$0]! } }
precondition(order(.custom) == keys)
precondition(order(.recent) == ["c", "a", "b"])
precondition(order(.name) == ["c", "b", "a"])
precondition(order(.favorites) == ["b", "a", "c"])
precondition(order(.largest) == ["c", "a", "b"])
precondition(order(.smallest) == ["a", "c", "b"])
for sort in StrataLauncherSort.allCases { precondition(Set(order(sort)) == Set(keys)) }

// Music: the theme wins over effects and voices, and only sound files of a sensible size count.
let files: [(path: String, bytes: Int64)] = [
    (path: "b/sounds/click_menu.wav", bytes: 70_000), (path: "b/voice/title_voice.mp3", bytes: 900_000),
    (path: "b/Music/MainTheme.m4a", bytes: 3_000_000), (path: "b/Music/level1.mp3", bytes: 3_000_000),
    (path: "b/tiny_theme.caf", bytes: 900), (path: "b/theme.png", bytes: 3_000_000),
]
let best = StrataTrackScore.best(files, limit: 3)
precondition(best.first == "b/Music/MainTheme.m4a" && best.count == 3)
precondition(!best.contains("b/theme.png") && !best.contains("b/tiny_theme.caf"))
let link = StrataLaunchLink(URL(string: "omni://launch?bundleId=com.example.game&jit=true")!)
precondition(link == StrataLaunchLink(bundle: "com.example.game", jit: true) && StrataLaunchLink(URL(string: link!.text)!) == link)
precondition(StrataLaunchLink(URL(string: StrataLaunchLink(bundle: "My Game.app").text)!)?.bundle == "My Game.app")
for bad in ["omni://launch", "omni://launch?bundleId=", "omni://install?bundleId=a", "livecontainer://launch?bundleId=a"] { precondition(StrataLaunchLink(URL(string: bad)!) == nil) }
print("PASS: sorting and theme choice.")
