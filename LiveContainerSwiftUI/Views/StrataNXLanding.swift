import SwiftUI

/// NX2Apple games' landing screen: the presets the person sets for each game, and writing them into the game's
/// Documents/env.txt before it starts. Nothing is written for a game until its presets are changed, so a game that
/// is never opened here starts exactly as before.
enum StrataNXLanding {
    static let key = "StrataNXLandingPresets"

    struct Preset: Codable, Equatable {
        /// On: the landing screen stays and Omni's env.txt is removed. Off: the preset's settings are written and the screen is skipped.
        var show = true
        var values: [String: String] = [:]
    }

    /// An NX2Apple game in Omni, with the rows of its landing screen.
    struct Found: Identifiable {
        let id: String
        let name: String
        let rows: [StrataNXLandingLogic.Row]
    }

    static func presets() -> [String: Preset] {
        guard let data = LCUtils.appGroupUserDefault.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Preset].self, from: data)) ?? [:]
    }
    static func save(_ all: [String: Preset]) {
        LCUtils.appGroupUserDefault.set(try? JSONEncoder().encode(all), forKey: key)
    }

    /// The game, when it is an NX2Apple game that has its landing screen.
    static func find(_ app: LCAppModel) -> Found? {
        let path: String? = app.appInfo.bundlePath()
        guard let path, let info = NSDictionary(contentsOfFile: path + "/Info.plist") as? [String: Any],
              let bundleID = info["CFBundleIdentifier"] as? String else { return nil }
        // The manifest can name the file; without one, the usual names are tried.
        let manifest = FileManager.default.contents(atPath: path + "/game.manifest.json").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let named = (manifest?["launcher"] as? String).flatMap { $0.contains("..") || $0.hasPrefix("/") ? nil : $0 }
        let launcher = [named, "dm/launcher.json", "launcher.json"].compactMap { $0 }.lazy
            .compactMap { FileManager.default.contents(atPath: path + "/" + $0) }.first
        guard StrataNXLandingLogic.isNX(info: info, hasLauncher: launcher != nil), let launcher else { return nil }
        let rows = StrataNXLandingLogic.rows(launcher)
        guard !rows.isEmpty else { return nil }
        return Found(id: bundleID, name: app.appInfo.displayName(), rows: rows)
    }

    /// Before the game starts: writes its env.txt, or takes it away when its landing screen stays. Returns a message when that failed.
    static func prepare(app: LCAppModel, documents: URL) -> String? {
        guard let found = find(app), let preset = presets()[found.id] else { return nil }
        let file = documents.appendingPathComponent("env.txt"), fm = FileManager.default
        // The mods line is Omni's too, and is put back after this.
        let written = try? String(contentsOf: file, encoding: .utf8), old = written.flatMap { StrataModLogic.env($0, overlay: nil) }
        do {
            if preset.show {
                if old != nil { try keep(file, bundle: found.id) }
                return nil
            }
            try fm.createDirectory(at: documents, withIntermediateDirectories: true)
            let text = StrataNXLandingLogic.envText(StrataNXLandingLogic.clean(found.rows, preset.values))
            if old == text { return nil }
            if old != nil { try keep(file, bundle: found.id) }
            try text.write(to: file, atomically: true, encoding: .utf8)
            return nil
        } catch {
            return "The landing settings of \(found.name) couldn’t be written: \(error.localizedDescription)"
        }
    }

    /// The old file goes to Omni's own folder first, so nothing a person wrote is lost.
    private static func keep(_ file: URL, bundle: String) throws {
        let safe = String(bundle.map { $0.isLetter || $0.isNumber || $0 == "." ? $0 : "_" })
        let folder = LCPath.docPath.appendingPathComponent("NXLanding/Backups/" + safe, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appendingPathComponent("env-\(Int(Date().timeIntervalSince1970 * 1000)).txt")
        try FileManager.default.copyItem(at: file, to: copy)
        try FileManager.default.removeItem(at: file)
    }
}

/// Settings › NX2Apple Games: the games made by NX2Apple, each with its landing screen presets.
struct StrataNXLandingList: View {
    let apps: [LCAppModel]
    @State private var games: [StrataNXLanding.Found] = []
    @State private var showsAll = true
    var body: some View {
        Form {
            // The first layer: one switch for every game. Each game below can still have its own settings.
            if !games.isEmpty {
                Section {
                    Toggle("Landing screen for every game", isOn: Binding(get: { showsAll }, set: { setAll($0) }))
                } footer: {
                    Text("Off skips the landing screen for all of these games. Each game below keeps its own settings.")
                }
            }
            Section {
                if games.isEmpty { Text("No NX2Apple games are installed.").foregroundStyle(.secondary) }
                ForEach(games) { game in
                    NavigationLink { StrataNXGameLanding(game: game) } label: { Text(game.name) }
                }
            } footer: {
                Text("Choose the settings each game starts with, and whether its landing screen still shows. Omni writes them into the game’s own folder before it starts.")
            }
        }
        .navigationTitle("NX2Apple Games").navigationBarTitleDisplayMode(.inline)
        .task {
            games = apps.compactMap { StrataNXLanding.find($0) }
            let all = StrataNXLanding.presets()
            showsAll = games.allSatisfy { all[$0.id]?.show ?? true }
        }
    }

    /// Sets every listed game at once. Each game keeps its own values; only whether its landing screen shows changes.
    private func setAll(_ on: Bool) {
        var all = StrataNXLanding.presets()
        for game in games {
            var preset = all[game.id] ?? StrataNXLanding.Preset()
            preset.show = on
            all[game.id] = preset
        }
        StrataNXLanding.save(all)
        showsAll = on
    }
}

/// One game's presets. The rows are the game's own, so the choices match its landing screen.
struct StrataNXGameLanding: View {
    let game: StrataNXLanding.Found
    @State private var preset: StrataNXLanding.Preset

    init(game: StrataNXLanding.Found) {
        self.game = game
        _preset = State(initialValue: StrataNXLanding.presets()[game.id] ?? StrataNXLanding.Preset())
    }

    private var sections: [String] {
        var seen: [String] = []
        for row in game.rows where !seen.contains(row.section) { seen.append(row.section) }
        return seen
    }
    private func current(_ row: StrataNXLandingLogic.Row) -> String {
        StrataNXLandingLogic.clean([row], preset.values)[row.env] ?? row.def
    }
    private func set(_ env: String, _ value: String) { preset.values[env] = value }

    /// Three cards: one tap each, showing what this game gets.
    @ViewBuilder private var profiles: some View {
        let all = StrataNXLandingLogic.profiles(game.rows)
        if !all.isEmpty {
            Section {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(all) { card($0) }
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)).listRowBackground(Color.clear)
            } header: { Text("One tap") } footer: {
                Text("Only settings this game has. Picking one skips the landing screen. Sharp runs warmer; if a game closes in it, use Balanced.")
            }
        }
    }
    private func card(_ profile: StrataNXLandingLogic.Profile) -> some View {
        let on = !preset.show && StrataNXLandingLogic.matches(profile, game.rows, preset.values)
        let look: (String, String, Color) = profile == .cool ? ("Cool", "snowflake", .blue) : profile == .balanced ? ("Balanced", "circle.lefthalf.filled", .green) : ("Sharp", "sparkles", .orange)
        return Button {
            preset.values = StrataNXLandingLogic.apply(profile, game.rows, to: preset.values)
            preset.show = false
        } label: {
            VStack(spacing: 6) {
                Image(systemName: look.1).font(.title2)
                Text(look.0).font(.subheadline.weight(.bold))
                ForEach(StrataNXLandingLogic.summary(profile, game.rows), id: \.self) { Text($0).font(.caption2).multilineTextAlignment(.center).opacity(0.85) }
            }
            .foregroundStyle(on ? Color.white : Color.primary)
            .padding(.vertical, 12).padding(.horizontal, 6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(on ? look.2 : Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    var body: some View {
        Form {
            profiles
            Section {
                Toggle("Show the landing screen", isOn: Binding(get: { preset.show }, set: { preset.show = $0 }))
            } footer: {
                Text(preset.show ? "The game opens its landing screen, as it does on its own." : "The game starts at once with the settings below.")
            }
            ForEach(sections, id: \.self) { section in
                Section {
                    ForEach(game.rows.filter { $0.section == section }, id: \.env) { row in control(row) }
                } header: { Text(section) }
            }
            Section {
                Button("Use the game’s own defaults", role: .destructive) { preset.values = [:] }
            }
        }
        .navigationTitle(game.name).navigationBarTitleDisplayMode(.inline)
        .onChange(of: preset) { value in
            var all = StrataNXLanding.presets()
            all[game.id] = value
            StrataNXLanding.save(all)
        }
    }

    @ViewBuilder private func control(_ row: StrataNXLandingLogic.Row) -> some View {
        let value = current(row)
        let symbol = StrataNXLandingLogic.symbol(env: row.env, kind: row.kind)
        switch row.kind {
        case .choice:
            Picker(selection: Binding(get: { value }, set: { set(row.env, $0) })) {
                ForEach(row.options, id: \.self) { option in Text(option[1]).tag(option[0]) }
            } label: { Label(row.label, systemImage: symbol) }
        case .range:
            VStack(alignment: .leading, spacing: 6) {
                HStack { Label(row.label, systemImage: symbol); Spacer(); Text(value).foregroundStyle(.secondary) }
                Slider(value: Binding(get: { Double(value) ?? row.min }, set: { set(row.env, String(format: "%g", $0)) }),
                       in: row.min...row.max, step: row.step)
            }
        case .toggle:
            Toggle(isOn: Binding(get: { value == row.on }, set: { set(row.env, $0 ? row.on : row.off) })) { Label(row.label, systemImage: symbol) }
        }
    }
}

/// The NX2Apple page of a game's sheet, opened from its menu.
struct StrataNXGameSheetPage: View {
    let app: LCAppModel
    var body: some View {
        if let game = StrataNXLanding.find(app) {
            StrataNXGameLanding(game: game)
        } else {
            Text("This game isn’t an NX2Apple game.").foregroundStyle(.secondary)
        }
    }
}
