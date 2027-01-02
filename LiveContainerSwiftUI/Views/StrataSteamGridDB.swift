// The SteamGridDB client and key form are from Strata 5.0.3 (AGPL-3.0, https://github.com/huzaifahshahid71-ops/Strata);
// filling Omni's own picture slots is Omni's.
import SwiftUI

/// Game artwork from steamgriddb.com. Every user needs their own free API key; it is kept in this iPhone's Keychain.
struct StrataSteamGridDB {
    struct Game: Decodable, Identifiable, Hashable { let id: Int; let name: String; let release_date: Double? }
    struct Art: Decodable, Identifiable {
        struct Author: Decodable { let name: String? }
        let id: Int; let url: URL; let thumb: URL; let width: Double?; let height: Double?; let author: Author?
    }
    enum Shape {
        case icon, background, tall
        var endpoint: String { self == .background ? "heroes" : self == .icon ? "icons" : "grids" }
        var dimensions: String? { self == .tall ? "600x900,660x930,342x482" : nil }
        func fits(_ art: Art) -> Bool {
            guard let w = art.width, let h = art.height, w > 0, h > 0 else { return true }
            switch self { case .icon: return abs(w / h - 1) < 0.08; case .background: return w / h > 1.3; case .tall: return w / h < 0.85 }
        }
    }
    private struct Reply<T: Decodable>: Decodable { let success: Bool?; let data: T?; let errors: [String]? }
    private static let account = "steamgriddb"
    static var key: String? {
        get { StrataRefreshKeychain.read(account)?["key"].flatMap { String(data: $0, encoding: .utf8) } }
        set {
            let value = newValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if value.isEmpty { StrataRefreshKeychain.remove(account) } else { StrataRefreshKeychain.write(account, ["key": Data(value.utf8)]) }
        }
    }
    private static func request<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> (T?, Int) {
        guard let key else { throw "Add your SteamGridDB key first." }
        var parts = URLComponents(string: "https://www.steamgriddb.com/api/v2/" + path)!
        if !query.isEmpty { parts.queryItems = query }
        var request = URLRequest(url: parts.url!, timeoutInterval: 20)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let reply = try? JSONDecoder().decode(Reply<T>.self, from: data)
        switch status {
        case 200..<300:
            guard let reply else { throw "SteamGridDB sent an answer Omni can’t read. Try again later." }
            return (reply.data, status)
        case 400, 404: return (nil, status)
        case 401, 403: throw "SteamGridDB didn’t accept the key. Make a new one and enter it again."
        case 429: throw "SteamGridDB is limiting requests. Wait a few minutes, then try again."
        default: throw reply?.errors?.first ?? "SteamGridDB isn’t answering (error \(status)). Try again later."
        }
    }
    static func games(_ name: String) async throws -> [Game] {
        let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var allowed = CharacterSet.urlPathAllowed; allowed.remove(charactersIn: "/?#;")
        guard !text.isEmpty, let path = text.addingPercentEncoding(withAllowedCharacters: allowed) else { return [] }
        let (list, _): ([Game]?, Int) = try await request("search/autocomplete/" + path)
        return list ?? []
    }
    static func art(_ game: Int, shape: Shape, page: Int = 0) async throws -> [Art] {
        var query = [URLQueryItem(name: "types", value: "static"), URLQueryItem(name: "nsfw", value: "false"), URLQueryItem(name: "humor", value: "false")]
        if page > 0 { query.append(URLQueryItem(name: "page", value: String(page))) }
        let path = "\(shape.endpoint)/game/\(game)"
        if let dimensions = shape.dimensions {
            let (list, status): ([Art]?, Int) = try await request(path, query: query + [URLQueryItem(name: "dimensions", value: dimensions)])
            if status != 400 { return (list ?? []).filter(shape.fits) }
        }
        let (list, _): ([Art]?, Int) = try await request(path, query: query)
        return (list ?? []).filter(shape.fits)
    }
    /// Downloads one image. Addresses outside SteamGridDB are refused, and the key is never sent along.
    static func image(_ url: URL) async throws -> UIImage {
        guard url.scheme == "https", let host = url.host?.lowercased(), host == "steamgriddb.com" || host.hasSuffix(".steamgriddb.com") else { throw "SteamGridDB sent an unexpected image address." }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 40))
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 40_000_000, let image = UIImage(data: data) else { throw "The image couldn’t be downloaded." }
        return image
    }

    // MARK: Matching names
    static func plain(_ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
        return String(folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }).split(separator: " ").joined(separator: " ")
    }
    /// The game to use without asking, only when the names agree.
    static func sureMatch(_ name: String, in games: [Game]) -> Game? {
        let wanted = plain(name); guard wanted.count > 1 else { return nil }
        if let same = games.first(where: { plain($0.name) == wanted }) { return same }
        return games.first { game in
            let other = plain(game.name), short = wanted.count < other.count ? wanted : other, long = wanted.count < other.count ? other : wanted
            return short.count >= 5 && (long + " ").hasPrefix(short + " ")
        }
    }
}

/// Where to get the key, and a field for it.
struct StrataSteamGridDBKeyForm: View {
    let saved: () -> Void
    @State private var text = ""
    private func save() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        StrataSteamGridDB.key = text; text = ""; saved()
    }
    var body: some View {
        Section {
            Link(destination: URL(string: "https://www.steamgriddb.com/profile/preferences/api")!) { Label("Get a free key", systemImage: "safari") }
            SecureField("Paste the key", text: $text).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done).onSubmit(save).accessibilityIdentifier("sgdb.key")
            Button("Save Key", action: save).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("sgdb.save")
        } header: { Text("Connect SteamGridDB") } footer: {
            Text("Sign in on steamgriddb.com, open Preferences › API and generate a key. It stays in this device’s Keychain. Omni sends the names you search for to SteamGridDB.")
        }
    }
}

/// Settings › Game Artwork: finds an icon and both backgrounds for every game that has none, in one go.
/// A picture you chose is never replaced.
struct StrataArtworkFillPage: View {
    let apps: [LCAppModel]
    @State private var hasKey = StrataSteamGridDB.key != nil
    @State private var rows: [Row] = []
    @State private var running = false
    @State private var error: String?
    @State private var task: Task<Void, Never>?
    private struct Row: Identifiable { let id: String; let app: LCAppModel; var status = ""; var ok: Bool? }
    private static let slots: [(StrataArtSlot, StrataSteamGridDB.Shape)] = [(.icon, .icon), (.background, .background), (.tall, .tall)]

    var body: some View {
        Form {
            if !hasKey { StrataSteamGridDBKeyForm { hasKey = StrataSteamGridDB.key != nil } }
            else {
                Section {
                    if running {
                        ProgressView(value: Double(rows.filter { $0.ok != nil }.count), total: Double(max(1, rows.count)))
                        Button("Stop", role: .cancel) { task?.cancel() }
                    } else {
                        Button(action: start) { Label("Get missing artwork", systemImage: "wand.and.stars").font(.headline) }.disabled(rows.isEmpty)
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                } footer: { Text("Icons and backgrounds from SteamGridDB’s community. Only games with a matching name are filled; pictures you chose stay.") }
                Section("Games") {
                    ForEach(rows) { row in
                        HStack(spacing: 12) {
                            LiveBoardIconImage(app: row.app, dark: false).frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(LiveBoardAppCustomization.shared.name(row.app)).lineLimit(1)
                                if !row.status.isEmpty { Text(row.status).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if let ok = row.ok { Image(systemName: ok ? "checkmark.circle.fill" : "questionmark.circle").foregroundStyle(ok ? .green : .orange) }
                        }
                    }
                }
                Section { Button("Remove key", role: .destructive) { StrataSteamGridDB.key = nil; hasKey = false }.disabled(running) }
            }
        }
        .navigationTitle("Game Artwork").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard rows.isEmpty else { return }
            rows = apps.filter { StrataPads.supports($0) }.map { Row(id: liveBoardAppKey($0), app: $0) }
        }
        .onDisappear { task?.cancel() }
    }

    private func start() {
        running = true; error = nil
        for index in rows.indices { rows[index].ok = nil; rows[index].status = "" }
        let store = LiveBoardArtworkStore()
        task = Task { @MainActor in
            for index in rows.indices {
                if Task.isCancelled { break }
                do { (rows[index].status, rows[index].ok) = try await fill(rows[index].app, store) }
                catch { if !Task.isCancelled { self.error = error.localizedDescription }; break }
            }
            running = false
            NotificationCenter.default.post(name: LiveBoardArtworkStore.filled, object: nil)
        }
    }
    @MainActor private func fill(_ app: LCAppModel, _ store: LiveBoardArtworkStore) async throws -> (String, Bool) {
        let empty = Self.slots.filter { !$0.0.isSet(app, store) }
        guard !empty.isEmpty else { return ("Already has pictures", true) }
        let name = LiveBoardAppCustomization.shared.name(app)
        guard let game = StrataSteamGridDB.sureMatch(name, in: try await StrataSteamGridDB.games(name)) else { return ("No sure match", false) }
        var added = 0
        for (slot, shape) in empty {
            try Task.checkCancellation()
            guard let art = try await StrataSteamGridDB.art(game.id, shape: shape).first, let image = try? await StrataSteamGridDB.image(art.url) else { continue }
            try slot.save(image, app, store); added += 1
        }
        return added == 0 ? ("“\(game.name)” has no artwork", false) : ("\(game.name): \(added) added", true)
    }
}
