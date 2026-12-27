import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import WebKit
import AVFoundation

/// Opens Game Design for a game.
struct StrataGameSheet: Identifiable {
    enum Page { case design, category }
    let app: LCAppModel
    var page = Page.design
    var id: String { liveBoardAppKey(app) + (page == .design ? "" : ":category") }
}

struct StrataGameSheetView: View {
    let sheet: StrataGameSheet
    let artwork: LiveBoardArtworkStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            Group {
                if sheet.page == .category { StrataCategoryPicker(app: sheet.app) } else { StrataGameDesign(app: sheet.app, artwork: artwork) }
            }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
        .strataControllerPanel()
    }
}

// MARK: Discord and forum links

struct StrataGameLink: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var address: String
    /// Accepts a bare address such as discord.gg/abc.
    static func url(_ text: String) -> URL? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if !value.contains("://") { value = "https://" + value }
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == "discord" { return url }
        guard ["http", "https"].contains(scheme), url.host?.contains(".") == true else { return nil }
        return url
    }
    @MainActor static func all(_ key: String) -> [StrataGameLink] { saved[key] ?? [] }
    @MainActor static func store(_ links: [StrataGameLink], for key: String) {
        var map = saved
        map[key] = links.isEmpty ? nil : links
        if let data = try? JSONEncoder().encode(map) { LCUtils.appGroupUserDefault.set(String(data: data, encoding: .utf8), forKey: "StrataGameLinks") }
    }
    @MainActor private static var saved: [String: [StrataGameLink]] {
        let text = LCUtils.appGroupUserDefault.string(forKey: "StrataGameLinks") ?? "{}"
        return (try? JSONDecoder().decode([String: [StrataGameLink]].self, from: Data(text.utf8))) ?? [:]
    }
}

struct StrataCommunityView: View {
    let app: LCAppModel
    @State private var links: [StrataGameLink] = []
    @State private var title = ""
    @State private var address = ""
    private var key: String { liveBoardAppKey(app) }
    var body: some View {
        Form {
            if !links.isEmpty {
                Section("Tap to open") {
                    ForEach(links) { link in
                        HStack {
                            Button { open(link) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(link.title).foregroundStyle(.primary)
                                    Text(link.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.strataPlain)
                            Button { save(links.filter { $0.id != link.id }) } label: { Image(systemName: "trash").foregroundStyle(.red) }
                                .buttonStyle(.strataPlain).accessibilityLabel("Remove \(link.title)")
                        }
                    }
                }
            }
            Section {
                TextField("Name, e.g. Discord", text: $title)
                TextField("discord.gg/… or a forum address", text: $address)
                    .keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true)
                Button("Add link") { add() }.disabled(StrataGameLink.url(address) == nil)
            } header: { Text("Add a link") } footer: { Text("Discord invites open in the Discord app if it’s installed.") }
        }
        .navigationTitle("Discord & forums")
        .onAppear { links = StrataGameLink.all(key) }
    }
    private func add() {
        guard let url = StrataGameLink.url(address) else { return }
        let host = url.host ?? ""
        let fallback = host.contains("discord") || url.scheme == "discord" ? "Discord" : host
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        save(links + [StrataGameLink(title: name.isEmpty ? fallback : name, address: address.trimmingCharacters(in: .whitespacesAndNewlines))])
        title = ""; address = ""
    }
    private func save(_ next: [StrataGameLink]) { links = next; StrataGameLink.store(next, for: key) }
    private func open(_ link: StrataGameLink) { if let url = StrataGameLink.url(link.address) { UIApplication.shared.open(url) } }
}

// MARK: Preview sound

struct StrataPreviewSoundView: View {
    let app: LCAppModel
    @ObservedObject private var sounds = StrataGameSounds.shared
    @AppStorage(StrataGameSounds.enabledKey, store: LCUtils.appGroupUserDefault) private var enabled = true
    @State private var importing = false
    @State private var failure: String?
    private var key: String { liveBoardAppKey(app) }
    var body: some View {
        let current = sounds.url(key)
        Form {
            Section {
                Button(current == nil ? "Choose a sound…" : "Replace sound…") { importing = true }
                if let current {
                    Button("Play") { StrataAudio.shared.playPreview(current) }
                    Button("Stop") { sounds.stop() }
                    Button("Remove sound", role: .destructive) { sounds.stop(); sounds.remove(key) }
                }
            } footer: { Text("Plays when you stop on this game. Pick any audio file from Files, up to 50 MB; long tracks fade out after 30 seconds.") }
            Section { Toggle("Play game previews", isOn: $enabled) }
            if let failure { Text(failure).foregroundStyle(.red) }
        }
        .navigationTitle("Preview sound")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            do {
                try sounds.set(try result.get(), for: key); failure = nil
                if let url = sounds.url(key) { StrataAudio.shared.playPreview(url) }
            } catch { failure = error.localizedDescription }
        }
        .onDisappear { sounds.stop() }
    }
}

// MARK: Artwork search

/// The shape of pictures to look for.
enum StrataPictureShape: String, CaseIterable, Identifiable {
    case any = "Any shape", landscape = "Landscape", portrait = "Portrait", square = "Square"
    var id: String { rawValue }
    func fits(_ size: CGSize) -> Bool {
        guard size.width > 0, size.height > 0 else { return false }
        let ratio = size.width / size.height
        switch self {
        case .any: return true
        case .landscape: return ratio >= 1.25
        case .portrait: return ratio <= 0.8
        case .square: return ratio > 0.8 && ratio < 1.25
        }
    }
    /// Lower is better: right shape and sharp, right shape, not known yet.
    func rank(_ size: CGSize?) -> Int {
        guard let size else { return 2 }
        return max(size.width, size.height) >= (self == .square ? 500 : 1200) ? 0 : 1
    }
}

/// Searches the web for a game's pictures, GIFs and videos, and saves the chosen one as its artwork.
struct StrataArtworkBrowser: View {
    let app: LCAppModel
    let slot: StrataArtSlot
    let artwork: LiveBoardArtworkStore
    @StateObject private var page = StrataPicturePage()
    @State private var query = ""
    @State private var showingPage = false
    @State private var width: CGFloat = 380
    @State private var chosen: StrataFoundPicture?
    @State private var shape: StrataPictureShape?
    /// Sizes the results' pages didn't give, measured from the files.
    @State private var measured: [String: CGSize] = [:]
    private var wanted: StrataPictureShape { shape ?? slot.shape }
    /// Only the wanted shape, the sharpest first; those of unknown size last.
    private var results: [StrataFoundPicture] {
        guard page.media != .videos else { return page.found }
        let fitting = page.found.compactMap { item -> StrataFoundPicture? in
            var item = item; item.size = item.size ?? measured[item.id]
            if let size = item.size, !wanted.fits(size) { return nil }
            return item
        }
        guard wanted != .any else { return fitting }
        return (0...2).flatMap { rank in fitting.filter { wanted.rank($0.size) == rank } }
    }
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $query).submitLabel(.search).onSubmit(search)
                Menu {
                    ForEach(StrataPicturePage.Engine.allCases, id: \.self) { engine in
                        Button { page.engine = engine; search() } label: {
                            if page.engine == engine { Label(engine.rawValue, systemImage: "checkmark") } else { Text(engine.rawValue) }
                        }
                    }
                } label: { Text(page.engine.rawValue).font(.subheadline) }
            }
            .padding(12).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14)).padding(.top, 8)
            Picker("Kind", selection: $page.media) { ForEach(StrataPicturePage.Media.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            if page.media != .videos {
                Picker("Shape", selection: Binding(get: { wanted }, set: { shape = $0; search() })) { ForEach(StrataPictureShape.allCases) { Text($0 == .any ? "Any" : $0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).accessibilityIdentifier("browser.shape")
            }
            if page.media == .pictures { ideas }
            Picker("View", selection: $showingPage) { Text(results.isEmpty ? "Results" : "Results (\(results.count))").tag(false); Text("Web page").tag(true) }.pickerStyle(.segmented)
            if page.media == .videos, showingPage {
                Text("Open a result and tap the site’s own Download button. Omni catches the file. Videos up to 100 MB; MP4 or MOV.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if let progress = page.downloading { HStack(spacing: 8) { ProgressView(); Text("Downloading \(progress)…").font(.caption).lineLimit(1) } }
            if let problem = page.problem { Text(problem).font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center) }
            ZStack {
                // Stays alive behind the results: it is where they come from.
                StrataPictureWebView(web: page.web).opacity(showingPage ? 1 : 0).allowsHitTesting(showingPage)
                if !showingPage { grid }
            }.padding(.horizontal, -16)
            .background(GeometryReader { geo in Color.clear.onAppear { width = geo.size.width }.onChange(of: geo.size.width) { width = $0 } })
        }
        .padding(.horizontal, 16)
        .navigationTitle("Find online")
        .onAppear {
            guard query.isEmpty else { return }
            query = suggestion
            search()
        }
        .onChange(of: page.media) { media in
            query = suggestion
            // Video files are only on the pages themselves, so start there.
            showingPage = media == .videos
            search()
        }
        .onChange(of: showingPage) { if !$0 { page.collect() } }
        .onChange(of: page.caught) { file in if let file { page.caught = nil; chosen = file } }
        .sheet(item: $chosen) { found in StrataPictureUse(app: app, slot: slot, picture: found, referer: page.web.url, artwork: artwork) }
    }
    private func search() { measured = [:]; page.shape = wanted; page.search(query) }
    /// Other ways to look for the same game.
    private var ideas: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(slot.searches, id: \.title) { idea in
                    let next = LiveBoardAppCustomization.shared.name(app) + " " + idea.words, active = query == next
                    Button { query = next; search() } label: {
                        Text(idea.title).font(.footnote.weight(.semibold)).padding(.horizontal, 12).frame(height: 32)
                            .foregroundStyle(active ? Color.black : .white).background(active ? Color.white : .white.opacity(0.12), in: Capsule()).contentShape(Capsule())
                    }.buttonStyle(.strataPlain)
                }
            }.padding(.horizontal, 16)
        }.padding(.horizontal, -16)
    }
    private var suggestion: String {
        let name = LiveBoardAppCustomization.shared.name(app)
        switch page.media {
        case .pictures: return name + " " + (slot.searches.first?.words ?? "game")
        case .gifs: return name + (slot == .tall ? " game gif vertical" : " game gif")
        case .videos: return name + (slot == .tall ? " phone live wallpaper vertical mp4 download" : " live wallpaper mp4 download")
        }
    }
    private var emptyText: String {
        if page.media != .videos, !page.found.isEmpty { return "None of these pictures is \(wanted.rawValue.lowercased()). Choose Any, or try another search." }
        return page.media == .videos ? "Video files appear here after you open a page that has them. Use Web page to browse." : "Try another search, or open Web page, browse to a picture and come back."
    }
    private var grid: some View {
        ScrollView {
            if results.isEmpty {
                VStack(spacing: 12) {
                    if page.loading { ProgressView(); Text("Searching…") }
                    else if let failure = page.failure { Text(failure) }
                    else { Text("Nothing found here yet."); Text(emptyText).font(.footnote) }
                }.multilineTextAlignment(.center).foregroundStyle(.secondary).padding(40)
            }
            columns.padding(.horizontal, 16)
            if page.media != .videos, !page.found.isEmpty {
                Button { page.more() } label: {
                    HStack(spacing: 8) { if page.loading { ProgressView() }; Text("More results").font(.subheadline.weight(.semibold)) }
                        .frame(maxWidth: .infinity, minHeight: 46).background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
                }.buttonStyle(.strataPlain).disabled(page.loading).padding(.horizontal, 16).padding(.top, 14)
            }
            Text("These belong to their owners. The one you choose is saved only on this iPhone.").font(.caption).foregroundStyle(.secondary).padding(16)
        }
    }
    /// Every picture keeps its own shape, so the rows don't line up on purpose.
    private var columns: some View {
        let count = max(2, Int(width / 190)), items = Array(results.enumerated())
        return HStack(alignment: .top, spacing: 10) {
            ForEach(0..<count, id: \.self) { column in
                LazyVStack(spacing: 14) {
                    ForEach(items.filter { $0.offset % count == column }, id: \.element.id) { entry in
                        StrataResultTile(item: entry.element, referer: page.web.url, found: { measured[entry.element.id] = $0 }) { size in
                            var item = entry.element; item.size = item.size ?? size; chosen = item
                        }
                    }
                }.frame(maxWidth: .infinity)
            }
        }
    }
}

/// One result in its own shape, with the original's size underneath.
private struct StrataResultTile: View {
    let item: StrataFoundPicture
    let referer: URL?
    let found: (CGSize) -> Void
    let choose: (CGSize?) -> Void
    @State private var preview: UIImage?
    @State private var measured: CGSize?
    private var original: CGSize? { item.size ?? measured }
    private var ratio: CGFloat {
        guard let size = original ?? preview?.size, size.height > 0 else { return 1.5 }
        return min(4, max(0.3, size.width / size.height))
    }
    private var caption: String {
        guard let size = original else { return item.badge == "VIDEO" ? "Video" : "Size not given" }
        let shape = size.width > size.height * 1.1 ? "Landscape" : size.height > size.width * 1.1 ? "Portrait" : "Square"
        return StrataPictureProbe.label(size) + " · " + shape
    }
    var body: some View {
        Button { choose(original) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Color.white.opacity(0.06).aspectRatio(ratio, contentMode: .fit)
                    .overlay {
                        if let preview { Image(uiImage: preview).resizable().scaledToFit() }
                        else if item.thumbnail != nil { ProgressView() } else { Image(systemName: "film").font(.title) }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if let badge = item.badge {
                            Text(badge).font(.system(size: 10, weight: .bold)).padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.65), in: Capsule()).padding(7)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(caption).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.strataPlain)
        .task(id: item.id) {
            if preview == nil, let thumbnail = item.thumbnail, let (data, _) = try? await URLSession.shared.data(from: thumbnail) { preview = UIImage(data: data) }
            if original == nil, item.badge != "VIDEO", !Task.isCancelled {
                measured = await StrataPictureProbe.size(item.full, referer: referer)
                if let measured, !Task.isCancelled { found(measured) }
            }
        }
    }
}

@MainActor private final class StrataPicturePage: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    enum Media: String, CaseIterable { case pictures = "Pictures", gifs = "GIFs", videos = "Videos" }
    enum Engine: String, CaseIterable {
        case bing = "Bing", google = "Google", duck = "DuckDuckGo"
        func url(_ query: String, _ media: Media, _ shape: StrataPictureShape) -> URL? {
            var parts: URLComponents?
            switch self {
            case .bing: parts = URLComponents(string: media == .videos ? "https://www.bing.com/search" : "https://www.bing.com/images/search")
            case .google: parts = URLComponents(string: "https://www.google.com/search")
            case .duck: parts = URLComponents(string: "https://duckduckgo.com/")
            }
            var items = [URLQueryItem(name: "q", value: query)]
            // Videos use an ordinary web search: it leads to pages with real files instead of players.
            if media != .videos {
                if self == .google { items.append(URLQueryItem(name: "tbm", value: "isch")) }
                if self == .duck { items += [URLQueryItem(name: "iax", value: "images"), URLQueryItem(name: "ia", value: "images")] }
            }
            if media != .videos {
                var filters: [String] = []
                switch self {
                case .bing:
                    if media == .gifs { filters.append("filterui:photo-animatedgif") }
                    switch shape {
                    case .any: break
                    case .landscape: filters.append("filterui:aspect-wide")
                    case .portrait: filters.append("filterui:aspect-tall")
                    case .square: filters.append("filterui:aspect-square")
                    }
                    if !filters.isEmpty { items.append(URLQueryItem(name: "qft", value: filters.map { " " + $0 }.joined())) }
                case .google:
                    // Google no longer has a dependable shape filter; Strata sorts its results by size instead.
                    if media == .gifs { items.append(URLQueryItem(name: "tbs", value: "itp:animated")) }
                case .duck:
                    if media == .gifs { filters.append("type:gif") }
                    switch shape {
                    case .any: break
                    case .landscape: filters.append("layout:Wide")
                    case .portrait: filters.append("layout:Tall")
                    case .square: filters.append("layout:Square")
                    }
                    if !filters.isEmpty { items.append(URLQueryItem(name: "iaf", value: filters.joined(separator: ","))) }
                }
            }
            parts?.queryItems = items
            return parts?.url
        }
    }
    @Published var engine = Engine.bing
    @Published var media = Media.pictures
    var shape = StrataPictureShape.any
    @Published private(set) var found: [StrataFoundPicture] = []
    @Published private(set) var loading = false
    @Published private(set) var failure: String?
    @Published private(set) var downloading: String?
    @Published private(set) var problem: String?
    /// A file the user downloaded on a page.
    @Published var caught: StrataFoundPicture?
    private var target: URL?
    let web: WKWebView
    override init() {
        let configuration = WKWebViewConfiguration()
        // Desktop result pages list the full-size address of every picture.
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        configuration.allowsInlineMediaPlayback = true
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1024, height: 1400), configuration: configuration)
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
    }
    func search(_ query: String) {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty, let url = engine.url(query, media, shape) else { return }
        found = []; failure = nil; problem = nil; loading = true
        web.load(URLRequest(url: url))
    }
    /// Result pages add more as they are scrolled.
    func more() {
        loading = true
        web.evaluateJavaScript("window.scrollTo(0, document.body.scrollHeight); var b = document.querySelector('a.btn_seemore, .mm_seemore a'); if (b) { b.click(); } 0")
        for delay in [1.0, 2.2, 3.5] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.collect(); if delay > 3 { self?.loading = false } } }
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { loading = true; failure = nil }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        collect()
        // Results often fill in just after the page itself.
        for delay in [1.2, 3.0] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.collect(); if delay > 2 { self?.loading = false } } }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { fail(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fail(error) }
    private func fail(_ error: Error) {
        let error = error as NSError
        loading = false
        // A page that turned into a download, or was replaced by another, hasn't failed.
        guard error.code != NSURLErrorCancelled, !(error.domain == "WebKitErrorDomain" && error.code == 102) else { return }
        failure = error.localizedDescription
    }

    // MARK: Catching downloads
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        decisionHandler(navigationAction.shouldPerformDownload ? .download : .allow)
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        let type = navigationResponse.response.mimeType?.lowercased() ?? ""
        let file = navigationResponse.isForMainFrame && (type.hasPrefix("video/") || type == "image/gif" || !navigationResponse.canShowMIMEType)
        decisionHandler(file ? .download : .allow)
    }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
    /// Links that ask for a new window open here instead.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping @MainActor (URL?) -> Void) {
        loading = false
        var ext = (suggestedFilename as NSString).pathExtension.lowercased()
        let type = response.mimeType?.lowercased() ?? ""
        if type == "video/mp4" { ext = "mp4" } else if type == "video/quicktime" { ext = "mov" } else if type == "image/gif" { ext = "gif" }
        guard LiveBoardArtworkFiles.motionExtensions.contains(ext) || ["jpg", "jpeg", "png", "webp", "heic"].contains(ext) else {
            problem = "“\(suggestedFilename)” isn’t a picture, GIF, MP4 or MOV file."; completionHandler(nil); return
        }
        guard response.expectedContentLength <= 100 * 1024 * 1024 else { problem = "That file is larger than 100 MB. Try a smaller size."; completionHandler(nil); return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
        target = url; downloading = suggestedFilename; problem = nil
        completionHandler(url)
    }
    func downloadDidFinish(_ download: WKDownload) {
        downloading = nil
        if let target { caught = StrataFoundPicture.file(target) }
        target = nil
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if downloading != nil { problem = "The download stopped: \(error.localizedDescription)" }
        downloading = nil; target = nil
    }

    // MARK: Reading results
    func collect() {
        web.evaluateJavaScript(Self.script) { [weak self] value, _ in
            guard let self, let text = value as? String,
                  let list = try? JSONDecoder().decode([[String]].self, from: Data(text.utf8)) else { return }
            let gifs = self.media == .gifs
            var next = list.compactMap { item -> StrataFoundPicture? in
                guard item.count == 5, let full = URL(string: item[0]) else { return nil }
                let video = item[2] == "video"
                let gif = gifs || full.pathExtension.lowercased() == "gif"
                return StrataFoundPicture(id: item[0], full: full, thumbnail: URL(string: item[1]), badge: video ? "VIDEO" : gif ? "GIF" : nil, size: Self.size(item[3], item[4]))
            }
            // While looking for videos, a page's ordinary pictures are only noise.
            if self.media == .videos { next = next.filter { $0.badge == "VIDEO" } }
            if !next.isEmpty { self.loading = false }
            if next != self.found { self.found = next }
        }
    }
    private static func size(_ width: String, _ height: String) -> CGSize? {
        guard let width = Double(width), let height = Double(height), width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }
    private static let script = """
    (function () {
      var out = [], seen = {};
      function add(full, thumb, kind, w, h) { if (full && !seen[full]) { seen[full] = 1; out.push([full, thumb || '', kind, String(w || ''), String(h || '')]); } }
      document.querySelectorAll('video').forEach(function (v) {
        var list = [v.currentSrc, v.src];
        v.querySelectorAll('source').forEach(function (s) { list.push(s.src); });
        list.forEach(function (u) { if (u && u.indexOf('http') === 0 && !/\\.(webm|m3u8)(\\?|$)/i.test(u)) add(u, v.poster, 'video', v.videoWidth, v.videoHeight); });
      });
      document.querySelectorAll('a[href]').forEach(function (a) { if (/^http.*\\.(mp4|mov|m4v)(\\?|$)/i.test(a.href)) add(a.href, '', 'video'); });
      document.querySelectorAll('a.iusc[m]').forEach(function (a) {
        try {
          var m = JSON.parse(a.getAttribute('m')), w = /[?&]expw=(\\d+)/.exec(a.href), h = /[?&]exph=(\\d+)/.exec(a.href);
          add(m.murl, m.turl, 'image', w && w[1], h && h[1]);
        } catch (e) {}
      });
      if (out.length < 4) {
        document.querySelectorAll('img').forEach(function (i) {
          var u = i.currentSrc || i.src || '';
          if (u.indexOf('http') !== 0 && u.indexOf('data:image/') !== 0) return;
          if (Math.max(i.naturalWidth, i.clientWidth) < 140 || Math.max(i.naturalHeight, i.clientHeight) < 90) return;
          add(u, u, 'image', i.naturalWidth, i.naturalHeight);
        });
      }
      return JSON.stringify(out.slice(0, 300));
    })()
    """
}
private struct StrataPictureWebView: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

/// Uses a picture, GIF or video straight from a copied link, or a copied picture.
struct StrataLinkBar: View {
    let app: LCAppModel
    /// Where it goes; nil asks after showing it.
    let slot: StrataArtSlot?
    let artwork: LiveBoardArtworkStore
    @State private var address = ""
    @State private var chosen: StrataFoundPicture?
    @State private var problem: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "link").foregroundStyle(.secondary)
                TextField("Paste a picture, GIF or video link", text: $address)
                    .keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true).submitLabel(.go).onSubmit(open)
                Button(action: paste) { pill("Paste", filled: address.isEmpty) }.buttonStyle(.strataPlain).accessibilityIdentifier("design.paste")
                if !address.isEmpty { Button(action: open) { pill("Use", filled: true) }.buttonStyle(.strataPlain).accessibilityIdentifier("design.useLink") }
            }
            .padding(.leading, 14).padding(.trailing, 8).frame(minHeight: 52)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            if let problem { Text(problem).font(.caption).foregroundStyle(.orange) }
            else if slot == nil { Text("You’ll see it first, then crop it and choose where it goes.").font(.caption).foregroundStyle(.secondary) }
        }
        .sheet(item: $chosen, onDismiss: { address = "" }) { StrataPictureUse(app: app, slot: slot, picture: $0, referer: nil, artwork: artwork) }
    }
    private func pill(_ title: String, filled: Bool) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 36)
            .foregroundStyle(filled ? Color.black : .white).background(filled ? Color.white : .white.opacity(0.15), in: Capsule()).contentShape(Capsule())
    }
    /// A copied link opens right away; a copied picture works too.
    private func paste() {
        problem = nil
        let board = UIPasteboard.general
        if let text = (board.url?.absoluteString ?? board.string)?.trimmingCharacters(in: .whitespacesAndNewlines), StrataGameLink.url(text) != nil { address = text; open(); return }
        if let data = board.image?.pngData() {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            if (try? data.write(to: file)) != nil { chosen = StrataFoundPicture.file(file); return }
        }
        problem = "Copy a link or a picture first, then tap Paste."
    }
    private func open() {
        guard let url = StrataGameLink.url(address), url.scheme != "discord" else { problem = "That doesn’t look like a link."; return }
        problem = nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        chosen = StrataFoundPicture(id: url.absoluteString, full: url)
    }
}
