import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// How game music plays in the launcher.
enum StrataMusic {
    static let automaticKey = "StrataMusicAutomatic", volumeKey = "StrataMusicVolume", lengthKey = "StrataMusicLength", delayKey = "StrataMusicDelay", homeKey = "StrataMusicHome"
    private static var store: UserDefaults { LCUtils.appGroupUserDefault }
    static var automatic: Bool { store.object(forKey: automaticKey) as? Bool ?? true }
    static var volume: Float { Float(store.object(forKey: volumeKey) as? Double ?? 0.5) }
    /// 0 plays the whole track and repeats it.
    static var length: Int { store.object(forKey: lengthKey) as? Int ?? 30 }
    static var delay: Double { store.object(forKey: delayKey) as? Double ?? 0.7 }
}

/// The music of each game: the user's own file, a track the user picked from the game, or the one that looks like its theme.
/// Everything comes from files already on this iPhone.
@MainActor final class StrataGameSounds: ObservableObject {
    static let shared = StrataGameSounds()
    static let enabledKey = "StrataGamePreviewSounds"
    private static let mapKey = "StrataGamePreviews", choiceKey = "StrataMusicChoices"
    private static let off = "off", auto = "auto"
    enum Choice: Equatable { case automatic, off, file, track(String) }
    private struct Found: Codable { var stamp: String; var tracks: [String] }
    @Published private(set) var revision = 0
    private var waiting: Task<Void, Never>?
    private var pressing: Task<Void, Never>?
    private var playing: String?
    private var found: [String: Found] = [:]
    private var searches: [String: Task<[String], Never>] = [:]
    private var map: [String: String] {
        get { LCUtils.appGroupUserDefault.dictionary(forKey: Self.mapKey) as? [String: String] ?? [:] }
        set { LCUtils.appGroupUserDefault.set(newValue, forKey: Self.mapKey) }
    }
    private var choices: [String: String] {
        get { LCUtils.appGroupUserDefault.dictionary(forKey: Self.choiceKey) as? [String: String] ?? [:] }
        set { LCUtils.appGroupUserDefault.set(newValue, forKey: Self.choiceKey) }
    }
    private var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Sounds/Games", isDirectory: true)
    }
    private var record: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("StrataGameMusic.json")
    }
    private init() {
        if let data = try? Data(contentsOf: record), let saved = try? JSONDecoder().decode([String: Found].self, from: data) { found = saved }
    }

    // MARK: The user's own file
    func url(_ key: String) -> URL? {
        guard let name = map[key] else { return nil }
        let url = folder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    func set(_ source: URL, for key: String) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let size = (try source.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
        guard size <= 50 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
        // Refuse a file that can't be played, instead of staying silent later.
        _ = try AVAudioPlayer(contentsOf: source)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = LiveBoardArtworkFiles.filename(key: key, ext: source.pathExtension.isEmpty ? "m4a" : source.pathExtension)
        try FileManager.default.copyItem(at: source, to: folder.appendingPathComponent(name))
        remove(key)
        map[key] = name; choices[key] = nil; revision += 1
    }
    func remove(_ key: String) {
        if let old = map[key] { try? FileManager.default.removeItem(at: folder.appendingPathComponent(old)) }
        map[key] = nil; revision += 1
    }

    // MARK: What plays
    func choice(_ key: String) -> Choice {
        let saved = choices[key]
        if saved == Self.off { return .off }
        if saved == Self.auto { return .automatic }
        if let saved { return .track(saved) }
        return url(key) == nil ? .automatic : .file
    }
    /// The user's own file stays stored, so it can be chosen again.
    func choose(_ choice: Choice, for key: String) {
        switch choice {
        case .automatic: choices[key] = Self.auto
        case .file: choices[key] = nil
        case .off: choices[key] = Self.off
        case .track(let track): choices[key] = track
        }
        revision += 1
    }
    func detail(_ key: String) -> String {
        switch choice(key) {
        case .off: return "Off"
        case .file: return "Your file"
        case .track(let track): return Self.name(track)
        case .automatic: return StrataMusic.automatic ? "Automatic" : "None"
        }
    }
    static func name(_ track: String) -> String {
        URL(fileURLWithPath: track).deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " ")
    }
    func resolve(_ key: String) async -> URL? {
        switch choice(key) {
        case .off: return nil
        case .file: return url(key)
        case .track(let track): return location(track, key: key)
        case .automatic:
            guard StrataMusic.automatic else { return nil }
            return await tracks(key).first.flatMap { location($0, key: key) }
        }
    }

    // MARK: The game's own tracks
    private func app(_ key: String) -> LCAppModel? {
        let model = DataManager.shared.model
        return (model.apps + model.hiddenApps).first { liveBoardAppKey($0) == key }
    }
    /// "b" is the app itself, "d" its documents; both can move when an app is updated.
    private func roots(_ key: String) -> [String: URL] {
        guard let app = app(key), !(app.appInfo is StrataPhoneAppInfo), !(app.appInfo is BuiltInSideStoreAppInfo) else { return [:] }
        var result: [String: URL] = [:]
        if let path = app.appInfo.bundlePath() { result["b"] = URL(fileURLWithPath: path, isDirectory: true) }
        if !app.uiIsShared, let data = app.uiSelectedContainer?.folderName ?? app.uiDefaultDataFolder {
            result["d"] = LCPath.dataPath.appendingPathComponent(data, isDirectory: true).appendingPathComponent("Documents", isDirectory: true)
        }
        return result
    }
    func location(_ track: String, key: String) -> URL? {
        guard let root = roots(key)[String(track.prefix(1))] else { return nil }
        let url = root.appendingPathComponent(String(track.dropFirst(2)))
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    /// Playable tracks inside the game, the likeliest theme first. Looked up once, then remembered until the game is updated.
    func tracks(_ key: String, again: Bool = false) async -> [String] {
        let roots = roots(key)
        guard let bundle = roots["b"] else { return [] }
        let date = (try? bundle.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let stamp = "1:\(date?.timeIntervalSince1970 ?? 0)"
        if !again, let known = found[key], known.stamp == stamp { return known.tracks }
        if let running = searches[key] { return await running.value }
        let search = Task.detached(priority: .utility) { Self.search(roots) }
        searches[key] = search
        let result = await search.value
        searches[key] = nil
        found[key] = Found(stamp: stamp, tracks: result)
        if let data = try? JSONEncoder().encode(found) { try? data.write(to: record, options: .atomic) }
        return result
    }
    nonisolated private static func search(_ roots: [String: URL]) -> [String] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
        var files: [(path: String, bytes: Int64)] = []
        for (mark, root) in roots {
            let base = root.standardizedFileURL.path
            guard let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { continue }
            var seen = 0
            for case let file as URL in walk {
                seen += 1
                if seen > 80_000 { break }
                guard StrataTrackScore.types.contains(file.pathExtension.lowercased()), let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
                let path = file.standardizedFileURL.path
                guard path.hasPrefix(base + "/") else { continue }
                files.append((path: mark + "/" + String(path.dropFirst(base.count + 1)), bytes: Int64(values.fileSize ?? 0)))
            }
        }
        var result: [String] = []
        for track in StrataTrackScore.best(files, limit: 60) {
            guard result.count < 25, let root = roots[String(track.prefix(1))] else { break }
            // Only what iOS can really play, and long enough to be music.
            guard let player = try? AVAudioPlayer(contentsOf: root.appendingPathComponent(String(track.dropFirst(2)))), player.duration >= 12 else { continue }
            result.append(track)
        }
        return result
    }

    // MARK: Playing
    /// Waits until the selection settles, so quick browsing stays quiet.
    func highlight(_ key: String?, after delay: Double? = nil) {
        if let key, key == playing { return }
        stop()
        guard LCUtils.appGroupUserDefault.object(forKey: Self.enabledKey) as? Bool ?? true, let key else { return }
        waiting = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64((delay ?? StrataMusic.delay) * 1_000_000_000))
            // Music from another app goes first.
            guard !Task.isCancelled, !LiveBoardOrientation.opening, !AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint else { return }
            guard let url = await resolve(key), !Task.isCancelled else { return }
            playing = key
            play(url)
        }
    }
    func play(_ url: URL) {
        let length = StrataMusic.length
        StrataAudio.shared.playPreview(url, volume: StrataMusic.volume, seconds: length == 0 ? nil : Double(length))
    }
    func stop() { waiting?.cancel(); waiting = nil; playing = nil; StrataAudio.shared.stopPreview() }
    /// iOS Home has no selected game: holding an icon plays its music.
    func press(_ key: String, down: Bool) {
        pressing?.cancel(); pressing = nil
        guard down, key != playing else { return }
        // What plays now goes on until the finger has really stayed.
        pressing = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            highlight(key, after: 0)
        }
    }
}

// MARK: Settings

struct StrataMusicSettings: View {
    @AppStorage(StrataGameSounds.enabledKey, store: LCUtils.appGroupUserDefault) private var enabled = true
    @AppStorage(StrataMusic.automaticKey, store: LCUtils.appGroupUserDefault) private var automatic = true
    @AppStorage(StrataMusic.volumeKey, store: LCUtils.appGroupUserDefault) private var volume = 0.5
    @AppStorage(StrataMusic.lengthKey, store: LCUtils.appGroupUserDefault) private var length = 30
    @AppStorage(StrataMusic.delayKey, store: LCUtils.appGroupUserDefault) private var delay = 0.7
    @AppStorage(StrataMusic.homeKey, store: LCUtils.appGroupUserDefault) private var home = true
    var body: some View {
        Form {
            Section { Toggle("Game music", isOn: $enabled) }
            if enabled {
                Section {
                    StrataNotedToggle(title: "Find it automatically", note: "From the game’s own files", isOn: $automatic)
                    StrataNotedToggle(title: "On iOS Home", note: "Last played game, or hold an icon", isOn: $home)
                }
                Section {
                    StrataPicker("Play for", selection: $length, options: [15, 30, 60, 120, 0]) { $0 == 0 ? "Whole track, repeat" : $0 < 60 ? "\($0) seconds" : "\($0 / 60) min" }
                    StrataPicker("Start after", selection: $delay, options: [0.3, 0.7, 1.5, 3]) { $0 < 1 ? String(format: "%.1f s", $0) : String(format: "%g s", $0) }
                    HStack(spacing: 12) { Image(systemName: "speaker.fill").foregroundStyle(.secondary); Slider(value: $volume, in: 0.05...1); Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary) }
                }
            }
        }.navigationTitle("Game music").navigationBarTitleDisplayMode(.inline)
    }
}

/// A switch with a few words under its name, in the same row.
struct StrataNotedToggle: View {
    let title: String
    let note: String
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 1) { Text(title); Text(note).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

/// A longer explanation kept to one small line; a tap shows the rest.
struct StrataHint: View {
    let text: String
    @State private var open = false
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption).lineLimit(open ? nil : 1).truncationMode(.tail)
            .contentShape(Rectangle()).onTapGesture { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } }
    }
}

/// One game's music.
struct StrataGameMusicView: View {
    let app: LCAppModel
    @ObservedObject private var sounds = StrataGameSounds.shared
    @State private var tracks: [String]?
    @State private var importing = false
    @State private var link = ""
    @State private var loading = false
    @State private var failure: String?
    private var key: String { liveBoardAppKey(app) }
    var body: some View {
        let choice = sounds.choice(key)
        Form {
            Section {
                row("Automatic", detail: automaticDetail, on: choice == .automatic) { pick(.automatic) }
                if sounds.url(key) != nil { row("My file", detail: nil, on: choice == .file) { pick(.file) } }
                row("Off", detail: nil, on: choice == .off) { sounds.choose(.off, for: key); sounds.stop() }
            }
            Section {
                Button { importing = true } label: { Label("Choose from Files", systemImage: "folder") }
                HStack {
                    Image(systemName: "link").foregroundStyle(.secondary)
                    TextField("Link to an audio file", text: $link).keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true).submitLabel(.go).onSubmit(download)
                    if loading { ProgressView() } else if !link.isEmpty { Button("Use", action: download).buttonStyle(.strataPlain).foregroundStyle(.blue) }
                }
                Button { sounds.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                if sounds.url(key) != nil { Button(role: .destructive) { sounds.stop(); sounds.remove(key) } label: { Label("Remove my file", systemImage: "trash") } }
            }
            if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
            Section("In this game") { found(choice) }
        }
        .navigationTitle("Music").navigationBarTitleDisplayMode(.inline)
        .task { tracks = await sounds.tracks(key) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            do { use(try result.get()) } catch { failure = error.localizedDescription }
        }
        .onDisappear { sounds.stop() }
    }
    private var automaticDetail: String? {
        guard let tracks else { return "Looking…" }
        return tracks.first.map(StrataGameSounds.name) ?? "Nothing found"
    }
    @ViewBuilder private func found(_ choice: StrataGameSounds.Choice) -> some View {
        if let tracks {
            ForEach(tracks, id: \.self) { track in
                row(StrataGameSounds.name(track), detail: nil, on: choice == .track(track)) { pick(.track(track)) }
            }
            if tracks.isEmpty { Text("No playable music").foregroundStyle(.secondary) }
            Button("Look again") { self.tracks = nil; Task { self.tracks = await sounds.tracks(key, again: true) } }
        } else { HStack { ProgressView(); Text("Looking…").foregroundStyle(.secondary) } }
    }
    private func row(_ title: String, detail: String?, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).foregroundStyle(.primary).lineLimit(1)
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 8)
                if on { Image(systemName: "checkmark").foregroundStyle(.blue) }
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain)
    }
    /// Chooses it and plays it at once.
    private func pick(_ choice: StrataGameSounds.Choice) {
        sounds.choose(choice, for: key)
        Task { if let url = await sounds.resolve(key) { sounds.play(url) } else { sounds.stop() } }
    }
    private func use(_ file: URL) {
        do {
            try sounds.set(file, for: key); failure = nil
            if let url = sounds.url(key) { sounds.play(url) }
        } catch { failure = "That file can’t be played." }
    }
    private func download() {
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "https" || url.scheme == "http" else { failure = "That isn’t a link."; return }
        loading = true; failure = nil
        Task {
            defer { loading = false }
            do {
                let (file, response) = try await URLSession.shared.download(from: url)
                let name = response.suggestedFilename ?? url.lastPathComponent
                let ext = URL(fileURLWithPath: name).pathExtension
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + (ext.isEmpty ? "mp3" : ext))
                try FileManager.default.moveItem(at: file, to: copy)
                defer { try? FileManager.default.removeItem(at: copy) }
                use(copy)
                if failure == nil { link = "" }
            } catch { failure = error.localizedDescription }
        }
    }
}
