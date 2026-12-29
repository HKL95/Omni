import SwiftUI

/// Which game each of Omni's files belongs to, and what a game that is no longer here is called.
@MainActor enum StrataGameFiles {
    private static let namesKey = "StrataGameNames"
    private static var defaults: UserDefaults { LCUtils.appGroupUserDefault }
    private static var installed: [LCAppModel] { DataManager.shared.model.apps + StrataPhoneApps.shared.models }
    /// Hidden apps are never named in the folder.
    private static var hidden: Set<String> { Set(DataManager.shared.model.hiddenApps.map(liveBoardAppKey)) }

    /// Every file of a game by its name in the backup.
    static func owners() -> [String: String] {
        var result: [String: String] = [:]
        for (id, file) in defaults.dictionary(forKey: "LiveBoardConsoleArtwork") as? [String: String] ?? [:] {
            if let key = LiveBoardArtworkFiles.owner(id) { result["Game Pictures/" + file] = key }
        }
        for (key, file) in defaults.dictionary(forKey: "StrataGamePreviews") as? [String: String] ?? [:] { result["Game Music/Games/" + file] = key }
        for (key, file) in defaults.dictionary(forKey: "StrataAppIcons") as? [String: String] ?? [:] { result["Game Icons/" + file] = key }
        for (file, key) in StrataOriginals.owners { result["Original Pictures/" + file] = key }
        for key in Set(installed.map(liveBoardAppKey)).union(remembered.keys).union(result.values) { for file in StrataPads.files(key) { result["Controllers/" + file] = key } }
        let hidden = hidden
        return result.filter { !hidden.contains($0.value) && $0.value != StrataGameSounds.home }
    }
    /// The folder name of every game here, and of those that are gone but still have files.
    static func folders() -> [String: String] {
        let hidden = hidden
        let keys = Set(owners().values).union(installed.map(liveBoardAppKey)).filter { !hidden.contains($0) && !$0.isEmpty }
        let all = names(keys)
        return Dictionary(uniqueKeysWithValues: keys.compactMap { key in all[key].map { (key, $0) } })
    }
    private static var remembered: [String: String] { defaults.dictionary(forKey: namesKey) as? [String: String] ?? [:] }
    /// Remembers the names of the games that are here, for when they are gone. Two games never share one name.
    static func names(_ keys: Set<String>) -> [String: String] {
        var all = remembered
        let hidden = hidden
        for app in installed {
            let name = StrataSaveGame.clean(app.displayName)
            if !name.isEmpty { all[liveBoardAppKey(app)] = name }
        }
        for key in hidden { all[key] = nil }
        if all != remembered { defaults.set(all, forKey: namesKey) }
        for key in keys where all[key] == nil { all[key] = StrataSaveGame.clean(bundle(key)) }
        var taken: [String: Set<String>] = [:]
        for key in keys { taken[(all[key] ?? "").lowercased(), default: []].insert(bundle(key)) }
        for key in keys { if let name = all[key], (taken[name.lowercased()]?.count ?? 0) > 1 { all[key] = name + " - " + StrataSaveGame.clean(bundle(key)) } }
        return all
    }
    /// "shared:com.maker.game.app" is com.maker.game.
    static func bundle(_ key: String) -> String {
        let path = key.firstIndex(of: ":").map { String(key[key.index(after: $0)...]) } ?? key
        return path.hasSuffix(".app") ? String(path.dropLast(4)) : path
    }
    /// Moving a game between Omni's folders changes the start of its key, not the game.
    static func isHere(_ key: String) -> Bool {
        guard key.hasPrefix("shared:") || key.hasPrefix("local:") else { return true }
        let model = DataManager.shared.model
        return (model.apps + model.hiddenApps).contains { bundle(liveBoardAppKey($0)) == bundle(key) }
    }
    static func forget(_ key: String) {
        guard !isHere(key) else { return }
        let artwork = LiveBoardArtworkStore()
        for kind in [LiveBoardArtworkStore.Kind.cover, .portrait, .background, .tall] { artwork.remove(for: key, kind: kind) }
        StrataGameSounds.shared.forget(key); LiveBoardAppCustomization.shared.resetIcon(key)
        StrataOriginals.forget(key); StrataPads.forget(key)
        var names = remembered; names[key] = nil; defaults.set(names, forKey: namesKey)
    }
}

/// What each game takes in the backup, and a way to remove the games that are gone.
struct StrataBackupGames: View {
    struct Row: Identifiable {
        let id: String
        let name: String
        var app: LCAppModel?
        /// More than one after a game moved between Omni's folders.
        var keys: [String] = []
        var pictures: Int64 = 0, music: Int64 = 0, controller: Int64 = 0, saves: Int64 = 0
        var shelves: [StrataSaveStore.Shelf] = []
        var total: Int64 { pictures + music + controller + saves }
    }
    @ObservedObject private var backup = StrataBackup.shared
    @ObservedObject private var saves = StrataSaves.shared
    @State private var gone: [Row] = []
    @State private var here: [Row] = []
    @State private var chosen: Set<String> = []
    @State private var asking = false
    private var picked: [Row] { gone.filter { chosen.contains($0.id) } }
    private var busy: Bool { backup.busy != nil || saves.busy != nil }
    var body: some View {
        List {
            if !gone.isEmpty {
                Section("Not installed") {
                    ForEach(gone) { row in
                        Button { if chosen.remove(row.id) == nil { chosen.insert(row.id) } } label: {
                            HStack(spacing: 12) {
                                Image(systemName: chosen.contains(row.id) ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(chosen.contains(row.id) ? Color.accentColor : .secondary)
                                line(row)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.strataPlain).accessibilityAddTraits(chosen.contains(row.id) ? .isSelected : [])
                    }
                    Button(role: .destructive) { asking = true } label: {
                        Text(picked.isEmpty ? "Choose games to remove" : "Remove \(picked.count) · " + size(picked.reduce(0) { $0 + $1.total }))
                    }.disabled(picked.isEmpty || busy)
                    .alert(picked.count == 1 ? "Remove \(picked[0].name)?" : "Remove \(picked.count) games?", isPresented: $asking) {
                        Button("Remove everything", role: .destructive) { remove(withSaves: true) }
                        if picked.contains(where: { !$0.shelves.isEmpty }) { Button("Keep the saves") { remove(withSaves: false) } }
                        Button("Cancel", role: .cancel) {}
                    } message: { Text("Pictures, music and controller are deleted from this iPhone and the folder. Saves are deleted for all your devices.") }
                }
            }
            if !here.isEmpty { Section("Installed") { ForEach(here) { line($0) } } }
            if gone.isEmpty && here.isEmpty { Section { Text(busy ? "Checking…" : "Nothing yet").foregroundStyle(.secondary) } }
        }
        .navigationTitle("Games in the backup").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { if busy { ProgressView() } } }
        .onAppear(perform: load)
        .onChange(of: busy) { if !$0 { load() } }
    }
    private func line(_ row: Row) -> some View {
        HStack(spacing: 12) {
            if let app = row.app { LiveBoardIconImage(app: app, dark: false).frame(width: 40, height: 40).strataIcon(radius: 9, size: 40) }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: row.name).foregroundStyle(.primary).lineLimit(1)
                HStack(spacing: 10) {
                    part("photo", row.pictures, "Pictures"); part("music.note", row.music, "Music")
                    part("gamecontroller", row.controller, "Controller"); part("doc.on.doc", row.saves, "Saves")
                }
            }
            Spacer(minLength: 4)
            Text(size(row.total)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder private func part(_ symbol: String, _ bytes: Int64, _ title: String) -> some View {
        if bytes > 0 { HStack(spacing: 3) { Image(systemName: symbol); Text(size(bytes)) }.font(.caption2).foregroundStyle(.secondary).lineLimit(1).accessibilityElement(children: .ignore).accessibilityLabel((title + " " + size(bytes)).ui) }
    }
    private func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    private func load() {
        let owners = StrataGameFiles.owners(), names = StrataGameFiles.names(Set(owners.values)), files = backup.files
        var rows: [String: Row] = [:]
        var apps: [String: LCAppModel] = [:]
        for app in DataManager.shared.model.apps + StrataPhoneApps.shared.models { apps[StrataGameFiles.bundle(liveBoardAppKey(app))] = app }
        for (path, entry) in files {
            guard let key = owners[path] else { continue }
            let id = StrataGameFiles.bundle(key)
            let title = apps[id].map { LiveBoardAppCustomization.shared.name($0) } ?? names[key] ?? id
            var row = rows[id] ?? Row(id: id, name: title, app: apps[id])
            if !row.keys.contains(key) { row.keys.append(key) }
            if path.hasPrefix("Game Music/") { row.music += entry.size } else if path.hasPrefix("Controllers/") { row.controller += entry.size } else { row.pictures += entry.size }
            rows[id] = row
        }
        for save in saves.rows {
            guard let bytes = save.report.map({ $0.backups.reduce(Int64(0)) { $0 + ($1.manifest.bytes ?? 0) } }), bytes > 0 else { continue }
            let id = StrataGameFiles.bundle(liveBoardAppKey(save.app))
            var row = rows[id] ?? Row(id: id, name: LiveBoardAppCustomization.shared.name(save.app), app: save.app)
            row.saves += bytes; rows[id] = row
        }
        for shelf in saves.others {
            let folder = shelf.name, bundles = Set(shelf.backups.map(\.manifest.bundle))
            // Its pictures, if any, are listed under the same game.
            let match = rows.values.first { $0.app == nil && ($0.name == folder || bundles.contains($0.id)) }
            var row = match ?? Row(id: "saves:" + folder, name: folder)
            row.saves += shelf.backups.reduce(0) { $0 + ($1.manifest.bytes ?? 0) }; row.shelves.append(shelf); rows[row.id] = row
        }
        let sorted = rows.values.sorted { $0.total == $1.total ? $0.name < $1.name : $0.total > $1.total }
        gone = sorted.filter { row in row.app == nil && row.keys.allSatisfy { !StrataGameFiles.isHere($0) } }
        here = sorted.filter { $0.app != nil }
        chosen.formIntersection(gone.map(\.id))
    }
    private func remove(withSaves: Bool) {
        let rows = picked
        for key in rows.flatMap(\.keys) { StrataGameFiles.forget(key) }
        chosen = []
        backup.run()
        if withSaves { saves.delete(rows.flatMap(\.shelves)) }
        load()
    }
}
