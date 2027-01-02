import CryptoKit
import SwiftUI

/// Fetching, with every redirect held to the same rules.
enum StrataModFetch {
    private final class Guard: NSObject, URLSessionTaskDelegate {
        let onlyGameBanana: Bool
        /// Where a redirect that was turned down wanted to go.
        private(set) var refused: String?
        init(_ only: Bool) { onlyGameBanana = only }
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            let url = request.url
            let fine = onlyGameBanana ? url.map(StrataModWebLogic.allowed) ?? false : url?.scheme == "https"
            if !fine { refused = url?.host }
            completionHandler(fine ? request : nil)
        }
    }
    static func data(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 25)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, reply) = try await URLSession.shared.data(for: request, delegate: Guard(true))
        let status = (reply as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw StrataModError("GameBanana didn’t answer (error \(status)). Try again later.") }
        guard data.count < 5_000_000 else { throw StrataModError("GameBanana’s answer was too large to read.") }
        return data
    }
    static var sources: [StrataModSource] {
        get { StrataModSource.decode(LCUtils.appGroupUserDefault.string(forKey: "StrataModSources") ?? "") }
        set { LCUtils.appGroupUserDefault.set(StrataModSource.encode(newValue), forKey: "StrataModSources") }
    }
    /// A person's own address: https only, whatever it redirects to.
    static func open(_ url: URL) async throws -> (Data, Int) {
        var request = URLRequest(url: url, timeoutInterval: 25)
        request.setValue("Omni", forHTTPHeaderField: "User-Agent")
        let (data, reply) = try await URLSession.shared.data(for: request, delegate: Guard(false))
        return (data, (reply as? HTTPURLResponse)?.statusCode ?? 0)
    }
    /// Adds this version's cheats from every source that is on, all switched off. Says how it went.
    static func findCheats(for target: StrataModTarget) async throws -> String {
        guard !target.buildID.isEmpty, let folder = target.cheats else { throw StrataModError("Omni can’t tell which version of the game this is.") }
        let on = sources.filter { $0.on && ($0.kind == .cheatDatabase || $0.kind == .cheats) }
        guard !on.isEmpty else { return "No cheat source is switched on. See Sources." }
        var added = 0, reached = false
        for source in on {
            guard let url = StrataModSource.cheatAddress(source.address, title: target.titleID), let (data, status) = try? await open(url) else { continue }
            if status == 200 || status == 404 { reached = true }
            guard status == 200 else { continue }
            let have = (try? String(contentsOf: folder.appendingPathComponent(target.buildID + ".txt"), encoding: .utf8)) ?? ""
            let found = StrataModWebLogic.cheatText(data, build: target.buildID, have: have)
            if found.count > 0 { try StrataMods.addCheats(found.text, to: target); added += found.count }
        }
        guard reached else { throw StrataModError("No cheat source answered. Try again later.") }
        return added == 0 ? "No new cheats for this version of the game." : "Added \(added) cheat\(added == 1 ? "" : "s"), all off. Back up your save before using them."
    }
    /// Downloads into a folder of its own. `md5` empty: nothing to compare with.
    /// `progress` hears the bytes that arrived and how many there are in all, or 0 when that isn't known.
    static func file(_ url: URL, named name: String, md5: String, fromGameBanana: Bool, progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }) async throws -> URL {
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.setValue("Omni/" + StrataVersion.marketing + " (iOS)", forHTTPHeaderField: "User-Agent")
        let watch = Guard(fromGameBanana)
        let (temporary, reply) = try await download(request, watch, progress)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let status = (reply as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            if let host = watch.refused { throw StrataModError("The download was passed on to \(host), which Omni doesn’t trust, so it stopped.") }
            throw StrataModError("The download didn’t work: \(url.host ?? "the server") answered \(status).")
        }
        let size = (try? temporary.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size > 0, Int64(size) <= StrataModWebLogic.mostBytes else { throw StrataModError("The file is empty or too large.") }
        if md5.count == 32 {
            var hash = Insecure.MD5()
            let handle = try FileHandle(forReadingFrom: temporary)
            defer { try? handle.close() }
            while case let piece = handle.readData(ofLength: 1_000_000), !piece.isEmpty { hash.update(data: piece) }
            guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == md5 else { throw StrataModError("The download doesn’t match GameBanana’s checksum, so it was thrown away.") }
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("web-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let place = folder.appendingPathComponent(StrataModWebLogic.safeFile(name))
        try FileManager.default.moveItem(at: temporary, to: place)
        return place
    }
}

extension StrataModFetch {
    /// A download that says how far it is.
    fileprivate static func download(_ request: URLRequest, _ delegate: URLSessionTaskDelegate, _ progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> (URL, URLResponse) {
        var watching: NSKeyValueObservation?
        defer { watching?.invalidate() }
        // Cancelling stops the download and iOS throws away what had arrived.
        let running = StrataRunningDownload()
        return try await withTaskCancellationHandler { try await withCheckedThrowingContinuation { continuation in
            let task = URLSession.shared.downloadTask(with: request) { file, reply, error in
                guard let file, let reply else { continuation.resume(throwing: error ?? URLError(.unknown)); return }
                // The file is gone once this returns, so it is moved first.
                let kept = FileManager.default.temporaryDirectory.appendingPathComponent("web-part-" + UUID().uuidString)
                do { try FileManager.default.moveItem(at: file, to: kept); continuation.resume(returning: (kept, reply)) }
                catch { continuation.resume(throwing: error) }
            }
            task.delegate = delegate
            watching = task.progress.observe(\.fractionCompleted) { [weak task] _, _ in
                if let task { progress(task.countOfBytesReceived, max(0, task.countOfBytesExpectedToReceive)) }
            }
            running.start(task)
        } } onCancel: { running.cancel() }
    }
}
/// The one download under way, so that it can be stopped from outside.
private final class StrataRunningDownload: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionTask?
    private var stopped = false
    func start(_ next: URLSessionTask) {
        lock.lock(); defer { lock.unlock() }
        task = next
        next.resume()
        if stopped { next.cancel() }
    }
    func cancel() {
        lock.lock(); defer { lock.unlock() }
        stopped = true
        task?.cancel()
    }
}

/// Finding mods for one game on GameBanana, or from a pasted link.
struct StrataModWebView: View {
    let game: String
    var title = ""
    var nx = false
    /// The downloaded file, to be looked through before anything changes.
    let downloaded: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var games: [StrataModWebLogic.Game] = []
    @State private var chosen: StrataModWebLogic.Game?
    @State private var mods: [StrataModWebLogic.Mod] = []
    @State private var search = ""
    @State private var link = ""
    /// The mod being looked at, before anything is downloaded.
    @State private var preview: Preview?
    private struct Preview: Identifiable { let id = UUID(); let details: StrataModWebLogic.Details }
    @State private var busy = false
    /// While a file downloads: the bytes that arrived, and how many there are in all.
    @State private var arrived: (got: Int64, of: Int64)?
    @State private var working: Task<Void, Never>?
    @State private var note: String?
    @State private var unchecked: URL?
    @State private var uncheckedFile: StrataModSource.Offer?
    /// What the person's own sources offer, by source.
    @State private var own: [(source: StrataModSource, offers: [StrataModSource.Offer])] = []
    private var bananaOn: Bool { StrataModFetch.sources.contains { $0.kind == .gameBanana && $0.on } }

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack {
                        TextField("Paste a mod link", text: $link).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go).onSubmit(open)
                        Button("Get", action: open).disabled(link.isEmpty || busy)
                    }
                    if !nx { Text("Omni didn’t recognise this as an NX2Apple game. If it is one, say so on its Mods page first.").font(.footnote).foregroundStyle(.secondary) }
                    if let arrived { downloadBar(arrived) }
                    else if busy { HStack(spacing: 10) { ProgressView(); Text("Working…").foregroundStyle(.secondary) } }
                    if let note { Label(note, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange) }
                }
                ForEach(own, id: \.source.id) { entry in
                    Section(entry.source.name) {
                        ForEach(entry.offers) { offer in
                            Button { uncheckedFile = offer } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(offer.name).foregroundStyle(.primary).lineLimit(2)
                                    if !offer.note.isEmpty { Text(offer.note).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                }
                            }.disabled(busy)
                        }
                    }
                }
                Section {
                    NavigationLink { StrataModSourcesPage() } label: { Label("Sources", systemImage: "list.bullet.rectangle") }
                }
                if !games.isEmpty {
                    Section("Game on GameBanana") {
                        Picker("Game", selection: Binding(get: { chosen?.id ?? 0 }, set: { id in chosen = games.first { $0.id == id }; load() })) {
                            ForEach(games) { Text($0.name).tag($0.id) }
                        }.pickerStyle(.menu)
                        HStack {
                            TextField("Search its mods", text: $search).submitLabel(.search).onSubmit(load)
                            Button(action: load) { Image(systemName: "magnifyingglass") }
                        }
                    }
                }
                Section {
                    ForEach(mods) { mod in
                        Button { choose(mod.id) } label: {
                            HStack(spacing: 12) {
                                Color(.tertiarySystemFill).frame(width: 88, height: 50)
                                    .overlay { if let url = mod.picture { AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { ProgressView() } } }
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mod.name).foregroundStyle(.primary).lineLimit(2)
                                    Text("\(mod.author) · ♥ \(mod.likes)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.disabled(busy)
                    }
                } footer: {
                    Text("Only files GameBanana’s virus scan passed are offered, and they are checked again after download. A scan can’t promise a mod is harmless or that it works on iPhone.")
                }
            }
            .navigationTitle("Get mods").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { working?.cancel(); dismiss() } } }
            .sheet(item: $preview) { shown in
                StrataModPreviewPage(details: shown.details, close: { preview = nil }) { file in preview = nil; fetch(file.url, file.name, file.md5, true, size: file.size) }
            }
            .alert("This file isn’t virus-checked", isPresented: Binding(get: { unchecked != nil }, set: { if !$0 { unchecked = nil } })) {
                Button("Download") { if let url = unchecked { fetch(url, url.lastPathComponent, "", false) }; unchecked = nil }
                Button("Cancel", role: .cancel) { unchecked = nil }
            } message: { Text("It is not from GameBanana. Only download from people you trust: \(unchecked?.host ?? "")") }
            .alert("This file isn’t virus-checked", isPresented: Binding(get: { uncheckedFile != nil }, set: { if !$0 { uncheckedFile = nil } })) {
                Button("Download") { if let offer = uncheckedFile { fetch(offer.url, offer.url.lastPathComponent, offer.md5, false) }; uncheckedFile = nil }
                Button("Cancel", role: .cancel) { uncheckedFile = nil }
            } message: { Text("It comes from a source you added: \(uncheckedFile?.url.host ?? ""). Only download from people you trust.") }
        }
        .navigationViewStyle(.stack)
        // Swiping the window away stops a download too.
        .onDisappear { if arrived != nil { working?.cancel() } }
        .task { await findGame() }
        .task { await loadOwn() }
    }

    private func downloadBar(_ state: (got: Int64, of: Int64)) -> some View {
        func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        let share = state.of > 0 ? min(1, Double(state.got) / Double(state.of)) : nil
        return VStack(alignment: .leading, spacing: 4) {
            if let share { ProgressView(value: share) } else { ProgressView().progressViewStyle(.linear) }
            HStack {
                Text(share.map { "Downloading… \(Int($0 * 100)) % · \(size(state.got)) of \(size(state.of))" } ?? "Downloading… \(size(state.got))")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .destructive) { working?.cancel() }.font(.subheadline.weight(.semibold)).buttonStyle(.borderless)
            }
        }
    }
    private func run(_ work: @escaping () async throws -> Void) {
        busy = true; note = nil
        working = Task {
            do { try await work() }
            catch { note = Task.isCancelled ? "Download cancelled. Nothing was kept." : error.localizedDescription }
            busy = false
            arrived = nil
        }
    }
    private func loadOwn() async {
        var result: [(source: StrataModSource, offers: [StrataModSource.Offer])] = []
        for source in StrataModFetch.sources where source.on && (source.kind == .list || source.kind == .github) {
            guard let url = URL(string: source.address), let (data, status) = try? await StrataModFetch.open(url), status == 200 else { continue }
            let offers = source.kind == .list ? StrataModSource.offers(list: data, game: game, title: title) : StrataModSource.offers(releases: data)
            if !offers.isEmpty { result.append((source: source, offers: Array(offers.prefix(30)))) }
        }
        own = result
    }
    private func findGame() async {
        guard bananaOn else { games = []; mods = []; chosen = nil; return }
        guard games.isEmpty, let url = StrataModWebLogic.gameSearch(StrataModWebLogic.searchName(game)) else { return }
        do {
            games = StrataModWebLogic.games(try await StrataModFetch.data(url))
            if games.isEmpty { note = "GameBanana has no game by this name. Paste a mod link instead." }
            // GameBanana lists each console's version apart; an NX2Apple game is the Switch one.
            else { chosen = (nx ? games.first { $0.name.localizedCaseInsensitiveContains("switch") } : nil) ?? games.first; load() }
        } catch { note = error.localizedDescription }
    }
    private func load() {
        guard let chosen, let url = StrataModWebLogic.mods(game: chosen.id, search: search, page: 1) else { return }
        run {
            mods = StrataModWebLogic.mods(try await StrataModFetch.data(url))
            if mods.isEmpty { note = "No mods found." }
        }
    }
    private func choose(_ id: Int) {
        guard let url = StrataModWebLogic.files(mod: id) else { return }
        run {
            let data: Data
            do { data = try await StrataModFetch.data(url) }
            catch {
                // Without the pictures and text, the files can still be had.
                guard let short = StrataModWebLogic.filesOnly(mod: id) else { throw error }
                data = try await StrataModFetch.data(short)
            }
            let details = StrataModWebLogic.details(data)
            preview = Preview(details: details)
        }
    }
    private func open() {
        switch StrataModWebLogic.link(link) {
        case .mod(let id): choose(id)
        case .direct(let url): unchecked = url
        case .refused: note = "Use a GameBanana mod page, or an https link to a .zip, .7z, .rar or cheat .txt."
        }
    }
    private func fetch(_ url: URL, _ name: String, _ md5: String, _ checked: Bool, size: Int64 = 0) {
        arrived = (0, size)
        run {
            let file = try await StrataModFetch.file(url, named: name, md5: md5, fromGameBanana: checked) { got, of in
                Task { @MainActor in if arrived != nil { arrived = (got, of > 0 ? of : size) } }
            }
            dismiss()
            downloaded(file)
        }
    }
}

/// A mod's pictures and description. Nothing is downloaded until a file is chosen here.
struct StrataModPreviewPage: View {
    let details: StrataModWebLogic.Details
    let close: () -> Void
    let download: (StrataModWebLogic.File) -> Void

    var body: some View {
        NavigationView {
            List {
                if !details.pictures.isEmpty {
                    Section {
                        TabView {
                            ForEach(details.pictures, id: \.self) { url in
                                AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                            }
                        }
                        .tabViewStyle(.page).frame(height: 240).background(Color.black).listRowInsets(EdgeInsets())
                    } footer: { if details.pictures.count > 1 { Text("Swipe for \(details.pictures.count) pictures from the creator.") } }
                }
                Section {
                    Text(details.name).font(.headline)
                    Text([details.author, details.version.isEmpty ? "" : "v" + details.version, "♥ \(details.likes)", "↓ \(details.downloads)"].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    if !details.summary.isEmpty { Text(details.summary).font(.subheadline) }
                }
                if !details.text.isEmpty { Section("Description") { Text(details.text).font(.footnote).textSelection(.enabled) } }
                Section {
                    ForEach(details.files) { file in
                        Button { download(file) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.note.isEmpty ? file.name : file.note).foregroundStyle(.primary).lineLimit(2)
                                    Text(ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Label("Download", systemImage: "arrow.down.circle.fill").font(.subheadline.weight(.semibold))
                            }
                        }
                    }
                    if details.files.isEmpty { Text("This mod has no file that passed the virus scan.").foregroundStyle(.secondary) }
                } header: { Text("Files") } footer: { Text("Omni shows you what is inside before anything is added to the game.") }
            }
            .navigationTitle("Preview").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Back", action: close) } }
        }
        .navigationViewStyle(.stack)
    }
}

/// Sources: switch any on or off, add your own, remove them.
struct StrataModSourcesPage: View {
    @State private var sources = StrataModFetch.sources
    @State private var address = ""
    @State private var problem = false

    var body: some View {
        Form {
            Section("Built in") {
                ForEach(sources.filter(\.builtIn)) { row($0) }
            }
            Section {
                ForEach(sources.filter { !$0.builtIn }) { source in
                    row(source).swipeActions { Button(role: .destructive) { sources.removeAll { $0.id == source.id }; save() } label: { Label("Remove", systemImage: "trash") } }
                }
                HStack {
                    TextField("Add an address", text: $address).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done).onSubmit(add)
                    Button("Add", action: add).disabled(address.isEmpty || sources.filter { !$0.builtIn }.count >= StrataModSource.mostOwn)
                }
                if problem { Text("Omni can’t read that address.").font(.footnote).foregroundStyle(.red) }
            } header: { Text("Yours") } footer: {
                Text("• A GitHub repository: github.com/owner/name\n• A mod list: a https link ending in .json\n• Cheat files: a link with {TITLE_ID} in it\nSwipe to remove. Your sources aren’t virus-scanned.")
            }
        }
        .navigationTitle("Sources").navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ source: StrataModSource) -> some View {
        Toggle(isOn: Binding(get: { source.on }, set: { on in
            if let index = sources.firstIndex(where: { $0.id == source.id }) { sources[index].on = on; save() }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(source.name)
                if !source.builtIn { Text(source.address).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }
        }
    }
    private func add() {
        guard let source = StrataModSource.make(address) else { problem = true; return }
        if !sources.contains(where: { $0.address == source.address }) { sources.append(source); save() }
        address = ""; problem = false
    }
    private func save() { StrataModFetch.sources = sources }
}
