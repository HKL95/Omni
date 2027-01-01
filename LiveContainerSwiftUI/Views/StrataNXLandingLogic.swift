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
