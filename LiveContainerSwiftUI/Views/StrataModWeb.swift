import CryptoKit
import SwiftUI

/// Fetching, with every redirect held to the same rules.
enum StrataModFetch {
    private final class Guard: NSObject, URLSessionTaskDelegate {
        let onlyGameBanana: Bool
        init(_ only: Bool) { onlyGameBanana = only }
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            let url = request.url
            let fine = onlyGameBanana ? url.map(StrataModWebLogic.allowed) ?? false : url?.scheme == "https"
            completionHandler(fine ? request : nil)
        }
    }
    static func data(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 25)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, reply) = try await URLSession.shared.data(for: request, delegate: Guard(true))
        guard (reply as? HTTPURLResponse)?.statusCode == 200, data.count < 5_000_000 else { throw StrataModError("GameBanana didn’t answer. Try again later.") }
        return data
    }
    /// Adds this version's cheats from the database, all switched off. Says how it went.
    static func findCheats(for target: StrataModTarget) async throws -> String {
        guard !target.buildID.isEmpty, let url = StrataModWebLogic.cheats(title: target.titleID), let folder = target.cheats else { throw StrataModError("Omni can’t tell which version of the game this is.") }
        let (data, reply) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 25))
        let status = (reply as? HTTPURLResponse)?.statusCode
        if status == 404 { return "The cheat database has nothing for this game." }
        guard status == 200 else { throw StrataModError("The cheat database didn’t answer. Try again later.") }
        let have = (try? String(contentsOf: folder.appendingPathComponent(target.buildID + ".txt"), encoding: .utf8)) ?? ""
        let found = StrataModWebLogic.cheatText(data, build: target.buildID, have: have)
        guard found.count > 0 else { return have.isEmpty ? "No cheats for this version of the game." : "No new cheats for this version." }
        try StrataMods.addCheats(found.text, to: target)
        return "Added \(found.count) cheat\(found.count == 1 ? "" : "s"), all off. Back up your save before using them."
    }
    /// Downloads into a folder of its own. `md5` empty: nothing to compare with.
    static func file(_ url: URL, named name: String, md5: String, fromGameBanana: Bool) async throws -> URL {
        let (temporary, reply) = try await URLSession.shared.download(for: URLRequest(url: url, timeoutInterval: 60), delegate: Guard(fromGameBanana))
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard (reply as? HTTPURLResponse)?.statusCode == 200 else { throw StrataModError("The download didn’t work.") }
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

/// Finding mods for one game on GameBanana, or from a pasted link.
struct StrataModWebView: View {
    let game: String
    /// The downloaded file, to be looked through before anything changes.
    let downloaded: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var games: [StrataModWebLogic.Game] = []
    @State private var chosen: StrataModWebLogic.Game?
    @State private var mods: [StrataModWebLogic.Mod] = []
    @State private var search = ""
    @State private var link = ""
    @State private var files: [StrataModWebLogic.File] = []
    @State private var picking = false
    @State private var busy = false
    @State private var note: String?
    @State private var unchecked: URL?

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack {
                        TextField("Paste a mod link", text: $link).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go).onSubmit(open)
                        Button("Get", action: open).disabled(link.isEmpty || busy)
                    }
                    if busy { HStack(spacing: 10) { ProgressView(); Text("Working…").foregroundStyle(.secondary) } }
                    if let note { Label(note, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange) }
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
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .confirmationDialog("Which file?", isPresented: $picking, titleVisibility: .visible) {
                ForEach(files.prefix(8)) { file in
                    Button("\(file.note.isEmpty ? file.name : file.note) · \(ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file))") { fetch(file.url, file.name, file.md5, true) }
                }
            }
            .alert("This file isn’t virus-checked", isPresented: Binding(get: { unchecked != nil }, set: { if !$0 { unchecked = nil } })) {
                Button("Download") { if let url = unchecked { fetch(url, url.lastPathComponent, "", false) }; unchecked = nil }
                Button("Cancel", role: .cancel) { unchecked = nil }
            } message: { Text("It is not from GameBanana. Only download from people you trust: \(unchecked?.host ?? "")") }
        }
        .navigationViewStyle(.stack)
        .task { await findGame() }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        busy = true; note = nil
        Task {
            do { try await work() } catch { note = error.localizedDescription }
            busy = false
        }
    }
    private func findGame() async {
        guard games.isEmpty, let url = StrataModWebLogic.gameSearch(StrataModWebLogic.searchName(game)) else { return }
        do {
            games = StrataModWebLogic.games(try await StrataModFetch.data(url))
            if games.isEmpty { note = "GameBanana has no game by this name. Paste a mod link instead." }
            else { chosen = games.first; load() }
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
            files = StrataModWebLogic.cleanFiles(try await StrataModFetch.data(url))
            if files.isEmpty { note = "This mod has no file that passed the virus scan." }
            else { picking = true }
        }
    }
    private func open() {
        switch StrataModWebLogic.link(link) {
        case .mod(let id): choose(id)
        case .direct(let url): unchecked = url
        case .refused: note = "Use a GameBanana mod page, or an https link to a .zip, .7z, .rar or cheat .txt."
        }
    }
    private func fetch(_ url: URL, _ name: String, _ md5: String, _ checked: Bool) {
        run {
            let file = try await StrataModFetch.file(url, named: name, md5: md5, fromGameBanana: checked)
            dismiss()
            downloaded(file)
        }
    }
}
