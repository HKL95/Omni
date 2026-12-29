import Foundation

let language = StrataLanguage(table: [
    "Backed up": "已备份", "%lld games": "%lld 个游戏", "%@ games": "%@ 个游戏", "Settings": "设置", "Just now": "刚刚",
    "Removed %@ from %@": "已从资料库移除 %@（%@）", "Open %@": "打开 %@", "%lld%% done": "已完成 %lld%%",
    "Free space: %@. %@ needed.": "可用空间：%@。需要 %@。", "No games": "没有游戏", "lc.own %@": "不用",
    "%lld h": "%lld 小时", "%lld h ago": "%lld 小时前", "%@ on": "%@ 开",
])
func check(_ text: String, _ expected: String, line: Int = #line) {
    let got = language.translate(text)
    precondition(got == expected, "line \(line): \(text) became \(got)")
}
check("Settings", "设置")
check("3 games", "3 个游戏")
check("Backed up · 3 games", "已备份 · 3 个游戏")
check("Backed up · Hades", "已备份 · Hades")
check("Backed up\nJust now", "已备份\n刚刚")
check("Backed up\nJust now · 12 games", "已备份\n刚刚 · 12 个游戏")
check("3 h ago", "3 小时前")
check("Backed up · 3 h", "已备份 · 3 小时")
check("40% done", "已完成 40%")
check("Free space: 3 GB. 5 GB needed.", "可用空间：3 GB。需要 5 GB。")
check("Open Settings", "打开 设置")
check("Removed Hades from Tools", "已从资料库移除 Hades（Tools）")
// Names and anything unknown stay exactly as they are.
for text in ["Hades", "Carry on", "Mode 7 h", "Papers, Please", "Settings, please", "设置", "12:30", "", "lc.own thing", "games", " games"] { check(text, text) }
precondition(StrataLanguage.translate("Settings") == "Settings", "English stays English")
precondition(StrataLanguage.match("ab", ["ab", "b"]) == nil)

// The real texts: every one has both kinds of Chinese, with the same blanks in the same number.
let file = URL(fileURLWithPath: "Resources/Localizable.xcstrings")
let root = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
let strings = root["strings"] as! [String: [String: Any]]
func blanks(_ text: String) -> Int { text.replacingOccurrences(of: "%%", with: "").components(separatedBy: "%").count }
for name in ["zh-Hans", "zh-Hant"] {
    var table: [String: String] = [:]
    for (key, entry) in strings {
        let all = entry["localizations"] as? [String: [String: Any]] ?? [:]
        if all[name]?["variations"] != nil { continue }
        guard let unit = all[name]?["stringUnit"] as? [String: Any], let value = unit["value"] as? String, !value.isEmpty else { preconditionFailure("\(name) lacks \(key)") }
        if !key.hasPrefix("lc."), key.contains("%@") || key.contains("%lld") { precondition(blanks(key) == blanks(value), "\(name): \(key)") }
        table[key] = value
    }
    let real = StrataLanguage(table: table), start = Date()
    precondition(real.translate("Categories & visibility") != "Categories & visibility")
    for index in 0..<200 { _ = real.translate("Some unknown text number \(index)") }
    precondition(Date().timeIntervalSince(start) < 4, "Unknown texts take too long")
}
// The other languages: a rare technical message may stay English, but what is there keeps its blanks.
for name in ["ja", "ko", "ms", "ar", "de", "es", "fr"] {
    var count = 0
    for (key, entry) in strings where !key.hasPrefix("lc.") {
        let all = entry["localizations"] as? [String: [String: Any]] ?? [:]
        guard let unit = all[name]?["stringUnit"] as? [String: Any], let value = unit["value"] as? String else { continue }
        precondition(!value.isEmpty && blanks(key) == blanks(value), "\(name): \(key)")
        count += 1
    }
    precondition(count > 1400, "\(name) has only \(count) texts")
}
print("Texts are complete.")
