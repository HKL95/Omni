import Foundation

/// Games made by NX2Apple (nxnative) show a landing screen before each start. Its rows come from `dm/launcher.json` in
/// the game, and a line `DM_LAUNCHER=0` in the game's `Documents/env.txt` turns that screen off. This file is pure
/// (no app types), so Tests/nx-landing-tests compiles it alone.
enum StrataNXLandingLogic {
    static let switchOff = "DM_LAUNCHER"

    /// One row of the landing screen, as the game lists it.
    struct Row: Equatable {
        enum Kind: String { case choice, range, toggle }
        let env: String
        let kind: Kind
        let label: String
        let section: String
        let def: String
        /// choice: [value, label] pairs
        let options: [[String]]
        let min: Double
        let max: Double
        let step: Double
        let on: String
        let off: String
    }

    /// An NX2Apple game names an nxnative title, or its bundle ID starts with org.nxnative., and ships the landing screen.
    static func isNX(info: [String: Any], hasLauncher: Bool) -> Bool {
        guard hasLauncher else { return false }
        if let tid = info["DMTitleID"] as? String, tid.count == 16, tid.allSatisfy({ $0.isHexDigit }) { return true }
        return ((info["CFBundleIdentifier"] as? String) ?? "").hasPrefix("org.nxnative.")
    }

    /// The rows of `dm/launcher.json`. A row without its name, label or kind is left out.
    static func rows(_ data: Data) -> [Row] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let settings = root["settings"] as? [[String: Any]] else { return [] }
        return settings.compactMap { item in
            guard let env = item["env"] as? String, isKey(env), let label = item["label"] as? String,
                  let kind = (item["kind"] as? String).flatMap(Row.Kind.init(rawValue:)) else { return nil }
            let options: [[String]] = ((item["options"] as? [[Any]]) ?? []).compactMap { pair in
                guard pair.count >= 2, let value = text(pair[0]), let name = text(pair[1]) else { return nil }
                return [value, name]
            }
            return Row(env: env, kind: kind, label: label, section: (item["section"] as? String) ?? "Game",
                       // A slider's default is written as its saved values are: Apple reads 1.0 as 1.
                       def: kind == .range ? number(item["default"]).map { String(format: "%g", $0) } ?? "" : text(item["default"]) ?? "", options: options,
                       min: number(item["min"]) ?? 0, max: number(item["max"]) ?? 1, step: number(item["step"]) ?? 0.05,
                       on: text(item["on"]) ?? "1", off: text(item["off"]) ?? "0")
        }
    }

    /// The values the rows can take: anything not valid becomes the row's own default.
    static func clean(_ rows: [Row], _ chosen: [String: String]) -> [String: String] {
        var values: [String: String] = [:]
        for row in rows {
            let value = chosen[row.env] ?? row.def
            switch row.kind {
            case .choice:
                values[row.env] = row.options.contains { $0[0] == value } ? value : row.def
            case .range:
                if let number = Double(value), number.isFinite {
                    let held = min(row.max, max(row.min, number))
                    values[row.env] = String(format: "%g", held)
                } else {
                    values[row.env] = row.def
                }
            case .toggle:
                values[row.env] = (value == row.on || value == row.off) ? value : row.def
            }
        }
        return values
    }

    // MARK: Profiles

    /// One tap for heat or picture. A profile only touches the rows a game lists, and only with values that row takes,
    /// so it fits every game. Language, controls and everything else stay as the person set them.
    enum Profile: String, CaseIterable, Identifiable {
        case cool, balanced, sharp
        var id: String { rawValue }
    }
    static let profileKeys = ["DM_FPS_TARGET", "DM_FRAMEGEN", "DM_DYNAMIC_RESOLUTION", "DM_RENDER_SCALE", "DM_OPMODE", "DM_PRESENT_UPSCALE", "DM_UPSCALER", "DM_HDR"]

    /// A value the row offers, as it would be saved; nil when the game doesn't take it.
    private static func offered(_ row: Row, _ value: String) -> String? {
        switch row.kind {
        case .choice: return row.options.contains { $0[0] == value } ? value : nil
        case .toggle: return value == "1" ? row.on : row.off
        case .range: return Double(value).map { String(format: "%g", min(row.max, max(row.min, $0))) }
        }
    }

    /// What a profile sets for these rows. A key it leaves out goes back to the game's tested default.
    static func wants(_ profile: Profile, _ rows: [Row]) -> [String: String] {
        let byName = Dictionary(rows.map { ($0.env, $0) }, uniquingKeysWith: { first, _ in first })
        var values: [String: String] = [:]
        func set(_ env: String, _ value: String) {
            if let row = byName[env], let value = offered(row, value) { values[env] = value }
        }
        // Against the game's own tested size: Cool and Balanced never raise it, Sharp never lowers it.
        let tested = byName["DM_RENDER_SCALE"].flatMap { Double($0.def) } ?? 1
        switch profile {
        case .cool:
            set("DM_FPS_TARGET", "30"); set("DM_FRAMEGEN", "0"); set("DM_RENDER_SCALE", String(min(0.7, tested)))
            set("DM_OPMODE", "0"); set("DM_PRESENT_UPSCALE", "off"); set("DM_HDR", "0")
        case .balanced:
            // 30 drawn and 60 shown is less work than a true 60, where the game can do it.
            if byName["DM_FRAMEGEN"] != nil, byName["DM_FPS_TARGET"].flatMap({ offered($0, "30") }) != nil { set("DM_FPS_TARGET", "30"); set("DM_FRAMEGEN", "1") }
            set("DM_RENDER_SCALE", String(min(0.85, tested))); set("DM_OPMODE", "0"); set("DM_PRESENT_UPSCALE", "off"); set("DM_HDR", "0")
        case .sharp:
            set("DM_DYNAMIC_RESOLUTION", "0"); set("DM_OPMODE", "1"); set("DM_PRESENT_UPSCALE", "metalfx")
            // Most games stop at 100 %; the few that go higher are held at 150 %.
            set("DM_RENDER_SCALE", String(max(1.5, tested)))
        }
        return values
    }

    static func apply(_ profile: Profile, _ rows: [Row], to chosen: [String: String]) -> [String: String] {
        var values = chosen.filter { !profileKeys.contains($0.key) }
        for (key, value) in wants(profile, rows) { values[key] = value }
        return values
    }

    /// Only profiles that differ from each other for this game are worth showing.
    static func profiles(_ rows: [Row]) -> [Profile] {
        let results = Profile.allCases.map { clean(rows, apply($0, rows, to: [:])) }
        return Set(results.map { $0.sorted { $0.key < $1.key }.map { $0.key + $0.value }.joined() }).count > 1 ? Profile.allCases : []
    }
    static func matches(_ profile: Profile, _ rows: [Row], _ chosen: [String: String]) -> Bool {
        clean(rows, chosen) == clean(rows, apply(profile, rows, to: chosen))
    }

    /// What the game will run with under a profile, in a few words per setting.
    static func summary(_ profile: Profile, _ rows: [Row]) -> [String] {
        let values = clean(rows, apply(profile, rows, to: [:]))
        return profileKeys.compactMap { key in
            guard let row = rows.first(where: { $0.env == key }), let value = values[key] else { return nil }
            switch row.kind {
            case .choice:
                if key == "DM_HDR" && value == "0" { return nil }
                return row.options.first { $0[0] == value }.map { key == "DM_PRESENT_UPSCALE" || key == "DM_UPSCALER" ? $0[1] + " upscaling" : $0[1] }
            case .toggle: return value == row.on ? row.label : nil
            case .range: return Double(value).map { "\(Int(($0 * 100).rounded()))% \(row.label.lowercased())" }
            }
        }
    }

    /// The text of Documents/env.txt: one line per setting, sorted, and the screen switched off last.
    static func envText(_ values: [String: String]) -> String {
        var lines = values.keys.sorted().compactMap { key -> String? in
            guard key != switchOff, isKey(key), let value = values[key], !value.contains("\n"), !value.contains("\r") else { return nil }
            return key + "=" + value
        }
        lines.append(switchOff + "=0")
        return lines.joined(separator: "\n") + "\n"
    }

    /// An SF Symbol for a setting, from the words in its name (DM_FPS_TARGET is a frame rate, DM_LANG a language).
    /// The first word that matches decides; a setting with none gets a switch or a slider, by its kind.
    static func symbol(env: String, kind: Row.Kind) -> String {
        let words = Set(env.uppercased().split(separator: "_").map(String.init))
        let known: [(Set<String>, String)] = [
            (["FPS", "FRAME", "FRAMERATE", "HZ"], "speedometer"),
            (["GEN", "FRAMEGEN", "INTERPOLATION"], "square.3.layers.3d"),
            (["SCALE", "RES", "RESOLUTION", "SIZE", "UPSCALE"], "viewfinder"),
            (["LANG", "LANGUAGE", "REGION", "LOCALE"], "globe"),
            (["AUDIO", "SOUND", "VOL", "VOLUME", "MUSIC", "SFX"], "speaker.wave.2"),
            (["PAD", "PADS", "KEY", "KEYS", "KEYMAP", "CONTROL", "CONTROLS", "CONTROLLER", "BUTTON", "STICK", "DEADZONE", "MAP"], "gamecontroller"),
            (["RUMBLE", "VIBRATE", "VIBRATION", "HAPTIC"], "iphone.radiowaves.left.and.right"),
            (["SAVE", "SAVES", "SYNC", "CLOUD"], "externaldrive"),
            (["HDR", "COLOR", "COLOUR", "GAMMA", "BRIGHT", "BRIGHTNESS", "CONTRAST", "SATURATION"], "sun.max"),
            (["SUB", "SUBTITLE", "SUBTITLES", "CAPTION", "CAPTIONS", "TEXT"], "captions.bubble"),
            (["FULL", "FULLSCREEN", "WINDOW", "DISPLAY", "SCREEN", "STRETCH", "ASPECT", "MODE"], "rectangle.inset.filled"),
            (["CHEAT", "CHEATS"], "wand.and.stars"),
            (["AMIIBO"], "cube"),
            (["MOD", "MODS", "ROMFS", "OVERLAY"], "shippingbox"),
            (["HUD", "OVERLAY", "STATS", "DEBUG_HUD"], "chart.bar"),
            (["LOG", "TRACE", "DEBUG", "VERBOSE"], "ladybug"),
            (["AA", "ANTIALIAS", "ANTIALIASING", "FILTER", "SHADOW", "SHADOWS", "EFFECTS", "QUALITY"], "sparkles"),
        ]
        if let match = known.first(where: { !$0.0.isDisjoint(with: words) }) { return match.1 }
        switch kind {
        case .toggle: return "switch.2"
        case .range: return "slider.horizontal.3"
        case .choice: return "list.bullet"
        }
    }

    /// Variable names of the game's own kind only, so nothing else in the file can be set by mistake.
    static func isKey(_ name: String) -> Bool {
        name.hasPrefix("DM_") && name.count <= 64 && name.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber || $0 == "_") }
    }

    private static func text(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }
    private static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }
}
