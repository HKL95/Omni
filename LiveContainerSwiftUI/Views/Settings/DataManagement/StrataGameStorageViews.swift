import SwiftUI

extension StrataGameStorage.Kind {
    var title: String {
        switch self {
        case .romfs: return "romfs.img"
        case .shaders: return "Shaders"
        case .pipelines: return "Pipelines"
        case .saves: return "Save"
        case .caches: return "Caches"
        case .other: return "Other files"
        }
    }
    var color: Color {
        switch self {
        case .romfs: return .blue
        case .shaders: return .purple
        case .pipelines: return .pink
        case .saves: return .green
        case .caches: return .orange
        case .other: return .gray
        }
    }
}

enum StrataPartsText {
    /// "romfs.img 5 GB · Shaders 300 MB"; nil when a game has neither.
    static func line(_ parts: StrataStorageIndex.Parts) -> String? {
        let romfs = parts[.romfs] ?? 0, shaders = (parts[.shaders] ?? 0) + (parts[.pipelines] ?? 0)
        var words: [String] = []
        if romfs > 0 { words.append("romfs.img " + formatStorageSize(romfs)) }
        if shaders >= 1_000_000 { words.append("Shaders " + formatStorageSize(shaders)) }
        return words.isEmpty ? nil : words.joined(separator: " · ")
    }
}

/// All games together, on the Storage page.
struct StrataGamePartsSection: View {
    let breakdown: LCStorageBreakdown
    var body: some View {
        let romfs = breakdown.size([.romfs]), shaders = breakdown.size([.shaders, .pipelines])
        if romfs + shaders > 0 {
            Section("In your games") {
                if romfs > 0 { StrataSizeRow(title: "romfs.img", size: romfs, color: StrataGameStorage.Kind.romfs.color) }
                if shaders > 0 { StrataSizeRow(title: "Shaders and pipelines", size: shaders, color: StrataGameStorage.Kind.shaders.color) }
            }
        }
    }
}

struct StrataSizeRow: View {
    let title: String
    let size: Int64
    var color: Color?
    var body: some View {
        HStack(spacing: 8) {
            if let color { Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true) }
            Text(title).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 12)
            Text(formatStorageSize(size)).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
        }
    }
}

/// One game's space by kind, its largest files, and what can be freed.
struct StrataGameStorageSections: View {
    let appItem: LCAppStorageItem
    @ObservedObject private var saves = StrataSaves.shared
    @State private var data: [String: StrataGameStorage.Report] = [:]
    @State private var bundle: StrataGameStorage.Report?
    @State private var loading = true
    @State private var busy = false
    @State private var asking: Action?
    @State private var note: String?
    private enum Action: Identifiable { case shaders, romfs; var id: Self { self } }
    /// Data on another drive is measured but never changed.
    private var own: [LCAppStorageContainerItem] { appItem.containerDetails.filter { !$0.isExternalContainer } }
    private var builtIn: Bool { appItem.appModel.appInfo is BuiltInSideStoreAppInfo }

    var body: some View {
        Section("Inside") {
            if loading { HStack { ProgressView(); Text("Measuring…").foregroundStyle(.secondary) }.task { await measure() } } else { kinds }
        }
        if !loading {
            let largest = largest
            if !largest.isEmpty { Section("Largest files") { ForEach(largest, id: \.path) { item in file(item) } } }
            actions
        }
    }
    private func size(_ kind: StrataGameStorage.Kind) -> Int64 { data.values.reduce(0) { $0 + ($1.sizes[kind] ?? 0) } }
    @ViewBuilder private var kinds: some View {
        if let inApp = bundle?.sizes[.romfs], inApp > 0 { StrataSizeRow(title: "romfs.img in the app", size: inApp, color: StrataGameStorage.Kind.romfs.color) }
        ForEach(StrataGameStorage.Kind.allCases, id: \.self) { kind in
            if size(kind) > 0 { StrataSizeRow(title: kind.title, size: size(kind), color: kind.color) }
        }
        let cloud = own.compactMap { saves.cloudBytes(folder: $0.folder) }.reduce(0, +)
        if cloud > 0 { StrataSizeRow(title: "Save backups in iCloud", size: cloud) }
        if data.values.contains(where: { $0.unreadable > 0 }) { Text("Some files couldn’t be read").font(.caption).foregroundStyle(.secondary) }
    }
    private var largest: [StrataGameStorage.Item] {
        var all = data.values.flatMap { $0.largest }
        if let bundle { all += bundle.largest.map { StrataGameStorage.Item(path: "App/" + $0.path, size: $0.size, kind: $0.kind) } }
        return Array(all.sorted { $0.size > $1.size }.prefix(5))
    }
    private func file(_ item: StrataGameStorage.Item) -> some View {
        let url = URL(fileURLWithPath: "/" + item.path)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text(String(url.deletingLastPathComponent().path.dropFirst())).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: 12)
            Text(formatStorageSize(item.size)).foregroundStyle(.secondary)
        }
    }

    // MARK: Freeing space
    @ViewBuilder private var actions: some View {
        let shaders = own.reduce(Int64(0)) { $0 + (data[$1.folder]?.rebuildable ?? 0) }
        let romfs = own.reduce(Int64(0)) { $0 + (data[$1.folder]?.sizes[.romfs] ?? 0) }
        if !builtIn, shaders + romfs > 0 || note != nil {
            Section {
                if shaders > 0 { Button("Clear shader cache · " + formatStorageSize(shaders)) { asking = .shaders }.disabled(busy) }
                if romfs > 0 { Button("Delete romfs.img · " + formatStorageSize(romfs), role: .destructive) { asking = .romfs }.disabled(busy) }
                if busy { ProgressView() }
                if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
            }
            .alert(asking == .romfs ? "Delete romfs.img?" : "Clear shader cache?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { action in
                Button(action == .romfs ? "Delete" : "Clear", role: .destructive) { run(action) }
                Button("Cancel", role: .cancel) {}
            } message: { action in
                Text(action == .romfs ? "The game won’t work until you add the file again. Saves stay." : "The game makes it again, so it can stutter the first time you play. Saves stay.")
            }
        }
    }
    private func run(_ action: Action) {
        guard !busy, !appItem.appModel.isAppRunning else { note = "Close the game first."; return }
        guard let group = LCSharedUtils.appGroupPath() else { note = "Omni’s shared folder is unavailable."; return }
        let folders = own
        if folders.contains(where: { LCSharedUtils.getContainerUsingLCScheme(withFolderName: $0.folder) != nil }) { note = "Close the game first."; return }
        busy = true; note = nil
        Task {
            do {
                let freed = try await Task.detached(priority: .userInitiated) { () -> Int64 in
                    var total: Int64 = 0
                    for folder in folders {
                        // Held while deleting, so the game can't start in between.
                        let lease: StrataGuestDataLease
                        do { lease = try StrataGuestDataLease(container: folder.folder, groupRoot: group) } catch { throw StrataSaveError("Close the game first.") }
                        defer { lease.release() }
                        total += action == .romfs ? try StrataGameStorage.deleteRomfs(folder.url) : try StrataGameStorage.clearShaders(folder.url)
                    }
                    return total
                }.value
                note = "Freed " + formatStorageSize(freed)
            } catch { note = error.localizedDescription }
            LCStorageManagementModel.filesChanged()
            await measure()
            busy = false
        }
    }
    private func measure() async {
        let folders = appItem.containerDetails, app = builtIn ? nil : appItem.appModel.appInfo.bundlePath().map { URL(fileURLWithPath: $0, isDirectory: true) }
        let result = await Task.detached(priority: .userInitiated) { () -> ([String: StrataGameStorage.Report], StrataGameStorage.Report?) in
            var data: [String: StrataGameStorage.Report] = [:]
            for folder in folders {
                let scoped = folder.isExternalContainer && folder.url.startAccessingSecurityScopedResource()
                data[folder.folder] = try? StrataGameStorage.measure(folder.url)
                if scoped { folder.url.stopAccessingSecurityScopedResource() }
            }
            return (data, app.flatMap { try? StrataGameStorage.measure($0) })
        }.value
        data = result.0; bundle = result.1; loading = false
    }
}
