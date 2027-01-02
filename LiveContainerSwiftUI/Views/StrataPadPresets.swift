import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Presets: save the controller as it is, use a saved one, hand one to someone, or get theirs.
struct StrataPadPresetsPage: View {
    let key: String
    let layout: StrataPadLayout
    let artwork: LiveBoardArtworkStore
    let use: (StrataPadPackage) -> Void
    @State private var name = ""
    @State private var presets = StrataPads.presets
    @State private var favorite = StrataPads.favorite
    @State private var asked: String?
    @State private var used = ""
    @State private var importing = false
    @State private var shared: Shared?
    @State private var failure: String?
    private struct Shared: Identifiable { let id = UUID(); let file: URL }
    private struct Other: Identifiable { let id: String; let name: String; let layout: StrataPadLayout }
    @State private var others: [Other] = []
    @State private var search = ""
    private var matching: [Other] {
        let wanted = search.trimmingCharacters(in: .whitespaces)
        return wanted.isEmpty ? others : others.filter { $0.name.localizedCaseInsensitiveContains(wanted) }
    }
    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section("Save this controller") {
                TextField("Name, such as Racing", text: $name).submitLabel(.done)
                Button(presets[StrataPadPackage.safeName(title)] == nil ? "Save preset" : "Replace “\(title)”") {
                    StrataPads.keep(StrataPads.package(layout, name: title)); name = ""; reload()
                }.disabled(title.isEmpty)
            }
            if !presets.isEmpty {
                Section {
                    ForEach(presets.keys.sorted(), id: \.self) { item in if let one = presets[item] { preset(item, one) } }
                } header: { Text("My presets") } footer: { Text("Tap to use. ★ New games start with this one.") }
            }
            Section {
                Button { importing = true } label: { Label("Import a file", systemImage: "square.and.arrow.down") }
                NavigationLink { StrataPadCommunityPage(done: reload) } label: { Label("Community presets", systemImage: "person.3") }
                if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
            }
            if !others.isEmpty {
                Section("Copy from another game") {
                    if others.count > 4 {
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            TextField("Search games", text: $search).autocorrectionDisabled().submitLabel(.search)
                            if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.borderless).accessibilityLabel("Clear the search") }
                        }
                    }
                    if matching.isEmpty { Text("No game by that name.").foregroundStyle(.secondary) }
                    ForEach(matching) { item in
                        row(item.name, item.layout) { asked = nil; use(StrataPads.package(item.layout, name: item.name)); used = item.name }
                    }
                }
            }
        }
        .navigationTitle("My presets").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("This replaces your own arrangement.", isPresented: Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }), titleVisibility: .visible) {
            if let item = asked, let one = presets[item] { Button("Replace with “\(item)”", role: .destructive) { use(one); used = item } }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: StrataPadPackage.fileType) ?? .data, .json, .data]) { result in
            guard let url = try? result.get() else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size <= StrataPadPackage.mostBytes, let package = (try? Data(contentsOf: url)).flatMap({ StrataPadPackage($0) }) else { failure = "That isn’t a controller file."; return }
            failure = nil; StrataPads.keep(package); reload()
        }
        .sheet(item: $shared) { StrataShareSheet(items: [$0.file]) }
        .onAppear {
            reload()
            others = DataManager.shared.model.apps.compactMap { (app: LCAppModel) -> Other? in
                let other = liveBoardAppKey(app)
                guard other != key, let found = StrataPads.load(other), found.on, !found.follows else { return nil }
                return Other(id: other, name: app.appInfo.displayName(), layout: found)
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
    private func reload() { presets = StrataPads.presets; favorite = StrataPads.favorite }
    private func preset(_ item: String, _ one: StrataPadPackage) -> some View {
        HStack(spacing: 10) {
            row(item, one.layout) { asked = item }
            icon(favorite == item ? "star.fill" : "star", "Start new games with this", .yellow) { favorite = favorite == item ? nil : item; StrataPads.favorite = favorite }
            icon("square.and.arrow.up", "Share", .blue) { share(one) }
        }
        .swipeActions { Button(role: .destructive) { StrataPads.remove(preset: item); reload() } label: { Label("Delete", systemImage: "trash") } }
    }
    private func share(_ package: StrataPadPackage) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(package.name + "." + StrataPadPackage.fileType)
        guard let data = try? package.data(), (try? data.write(to: file, options: .atomic)) != nil else { failure = "That preset can’t be shared."; return }
        shared = Shared(file: file)
    }
    private func row(_ name: String, _ one: StrataPadLayout, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                StrataPadPicture(layout: one, pictures: [:]).strataUnturned().frame(width: 84).background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(name).lineLimit(2)
                Spacer(minLength: 4)
                if used == name { Image(systemName: "checkmark").foregroundStyle(.blue) }
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain)
    }
    private func icon(_ symbol: String, _ label: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).foregroundStyle(tint).frame(width: 32, height: 36).contentShape(Rectangle()) }.buttonStyle(.borderless).accessibilityLabel(label.ui)
    }
}

struct StrataShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Controller files people have given to Omni's repository on GitHub. Anyone can look and take one without an account;
/// giving one needs a GitHub account and is checked before it appears.
struct StrataPadCommunityPage: View {
    let done: () -> Void
    private static let list = URL(string: "https://api.github.com/repos/HKL95/Omni/contents/community/controllers?ref=main")!
    private static let newFile = "https://github.com/HKL95/Omni/new/main/community/controllers"
    private struct Entry: Decodable { let name: String; let size: Int; let download_url: URL? }
    private struct Item: Identifiable { let id: String; let package: StrataPadPackage }
    @State private var items: [Item] = []
    @State private var loading = true
    @State private var failure: String?
    @State private var taken: Set<String> = []
    @State private var copied = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if loading { ProgressView().frame(maxWidth: .infinity).padding(.top, 30) }
                if let failure { Text(failure).foregroundStyle(.secondary).frame(maxWidth: .infinity).multilineTextAlignment(.center) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                    ForEach(items) { item in card(item) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Label("Share yours", systemImage: "square.and.arrow.up").font(.headline)
                    Text("Choose a preset: Omni copies it and opens GitHub. Paste it into the new file, then propose it. It appears here once accepted. A GitHub account is needed, and your GitHub name and the preset are public.")
                        .font(.footnote).foregroundStyle(.secondary)
                    let mine = StrataPads.presets
                    if mine.isEmpty { Text("Save a preset first.").font(.footnote.weight(.semibold)) }
                    else {
                        Menu(copied ? "Copied. Paste it on GitHub" : "Share a preset") {
                            ForEach(mine.keys.sorted(), id: \.self) { name in Button(name) { if let one = mine[name] { give(one) } } }
                        }.buttonStyle(.bordered)
                    }
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }.padding(16)
        }
        .navigationTitle("Community presets").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }
    private func give(_ package: StrataPadPackage) {
        guard let data = try? package.data(), let text = String(data: data, encoding: .utf8), var page = URLComponents(string: Self.newFile) else { return }
        UIPasteboard.general.string = text
        copied = true
        page.queryItems = [URLQueryItem(name: "filename", value: package.name + "." + StrataPadPackage.fileType)]
        if let url = page.url { openURL(url) }
    }
    private func card(_ item: Item) -> some View {
        VStack(spacing: 8) {
            StrataPadPicture(layout: item.package.layout, pictures: item.package.pictures.compactMapValues { UIImage(data: $0) })
                .strataUnturned().background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(item.package.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            if !item.package.author.isEmpty { Text("by \(item.package.author)").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            Button(taken.contains(item.id) ? "Added" : "Get") { StrataPads.keep(item.package); taken.insert(item.id); done() }
                .buttonStyle(.borderedProminent).controlSize(.small).disabled(taken.contains(item.id))
        }
        .padding(10)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    private func load() async {
        defer { loading = false }
        guard items.isEmpty else { return }
        var request = URLRequest(url: Self.list, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let answer = try? await URLSession.shared.data(for: request), let status = (answer.1 as? HTTPURLResponse)?.statusCode else { failure = "Couldn’t connect. Try again later."; return }
        if status == 403 || status == 429 { failure = "GitHub is busy. Try again in an hour."; return }
        let entries = (try? JSONDecoder().decode([Entry].self, from: answer.0)) ?? []
        for entry in entries.filter({ $0.name.hasSuffix("." + StrataPadPackage.fileType) && $0.size <= StrataPadPackage.mostBytes }).prefix(40) {
            guard let url = entry.download_url, url.scheme == "https", url.host == "raw.githubusercontent.com",
                  let data = try? await URLSession.shared.data(from: url).0, let package = StrataPadPackage(data) else { continue }
            items.append(Item(id: entry.name, package: package))
        }
        if items.isEmpty { failure = "Nothing has been shared yet. Yours can be the first." }
    }
}
