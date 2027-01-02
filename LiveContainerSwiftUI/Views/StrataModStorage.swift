import SwiftUI

/// The room mods take: each game's mods with the originals kept for them, and downloads that were never added.
struct StrataModStorageSection: View {
    let apps: [LCAppModel]
    private struct Row: Identifiable, Sendable {
        var id: String { target.id }
        var target: StrataModTarget
        var mods: Int64
        var originals: Int64
        var count: Int
    }
    @State private var rows: [Row] = []
    @State private var leftovers: Int64 = 0
    @State private var counting = true
    @State private var removing: StrataModTarget?
    @State private var problem: String?

    private static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    var body: some View {
        Section {
            ForEach(rows) { row in
                NavigationLink { StrataModsPage(target: row.target) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack { Text(row.target.name).lineLimit(1); Spacer(); Text(Self.size(row.mods + row.originals)).foregroundStyle(.secondary) }
                        Text("\(row.count) mod\(row.count == 1 ? "" : "s")" + (row.originals > 0 ? " · originals kept: " + Self.size(row.originals) : "")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .swipeActions { Button(role: .destructive) { removing = row.target } label: { Label("Delete all", systemImage: "trash") } }
            }
            if counting { HStack(spacing: 10) { ProgressView(); Text("Counting…").foregroundStyle(.secondary) } }
            else if rows.isEmpty { Text("No mods added.").foregroundStyle(.secondary) }
            if leftovers > 0 {
                Button(role: .destructive) { StrataMods.cleanUp(); Task { await count() } } label: {
                    HStack { Text("Delete unused downloads"); Spacer(); Text(Self.size(leftovers)) }
                }
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(.orange) }
        } header: {
            Text(rows.isEmpty ? "Mods" : "Mods · " + Self.size(rows.reduce(0) { $0 + $1.mods + $1.originals }))
        } footer: {
            // On the footer: a section would hand these to each of its rows.
            Text("Swipe a game to delete all its mods. Files a mod replaced are put back first.")
                .task { await count() }
                .confirmationDialog("Delete all mods of this game?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                    Button("Delete all", role: .destructive) { deleteAll() }
                }
        }
    }
    private func deleteAll() {
        guard let target = removing else { return }
        removing = nil; problem = nil
        for mod in StrataMods.list(target) { do { try StrataMods.remove(mod, from: target) } catch { problem = error.localizedDescription } }
        Task { await count() }
    }
    private func count() async {
        counting = true
        let targets = StrataMods.targets(apps)
        let found = await Task.detached(priority: .utility) { () -> ([Row], Int64) in
            func bytes(_ folder: URL) -> Int64 {
                guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return 0 }
                var total: Int64 = 0
                while let file = all.nextObject() as? URL {
                    let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                    if values?.isRegularFile == true { total += Int64(values?.fileSize ?? 0) }
                }
                return total
            }
            var rows: [Row] = []
            for target in targets {
                let count = StrataMods.list(target).count
                guard count > 0 else { continue }
                var mods: Int64 = 0, originals: Int64 = 0
                if target.nx, let folder = target.mods { mods = bytes(folder) }
                else {
                    let store = StrataMods.store(target)
                    for name in (try? FileManager.default.contentsOfDirectory(atPath: store.path)) ?? [] {
                        mods += bytes(store.appendingPathComponent(name + "/files"))
                        originals += bytes(store.appendingPathComponent(name + "/originals"))
                    }
                }
                rows.append(Row(target: target, mods: mods, originals: originals, count: count))
            }
            let temporary = FileManager.default.temporaryDirectory
            let unused = ((try? FileManager.default.contentsOfDirectory(atPath: temporary.path)) ?? [])
                .filter { $0.hasPrefix("mod-") || $0.hasPrefix("web-") }
                .reduce(Int64(0)) { $0 + bytes(temporary.appendingPathComponent($1)) + (Int64((try? temporary.appendingPathComponent($1).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)) }
            return (rows.sorted { $0.mods + $0.originals > $1.mods + $1.originals }, unused)
        }.value
        rows = found.0; leftovers = found.1; counting = false
    }
}
