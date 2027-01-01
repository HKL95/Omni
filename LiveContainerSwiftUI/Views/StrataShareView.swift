import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings › Share: everything that can be handed to someone, and where what they send goes.
struct StrataShareView: View {
    let apps: [LCAppModel]
    @State private var shared: Shared?
    @State private var importing = false
    @State private var message: String?
    @State private var busy = false
    private struct Shared: Identifiable { let id = UUID(); let file: URL }

    var body: some View {
        Form {
            Section("To receive") {
                StrataSteps(steps: [("square.and.arrow.down", "Get the file by AirDrop or chat"), ("square.and.arrow.up", "Tap it, then Share"), ("app.badge", "Choose Omni")])
                Button { importing = true } label: { Label("Or pick a file", systemImage: "folder") }
                if let message { Text(message).font(.footnote) }
            }
            Section {
                StrataSteps(steps: [("hand.tap", "Pick one"), ("square.and.arrow.up", "AirDrop or chat"), ("checkmark.circle", "Friend opens it in Omni")])
                Menu {
                    let mine = StrataPads.presets
                    if mine.isEmpty { Text("Save a preset first: controller editor › My presets") }
                    ForEach(mine.keys.sorted(), id: \.self) { name in Button(name) { if let one = mine[name] { controller(one) } } }
                } label: { row("Controller", "gamecontroller.fill", .blue) }
                Menu {
                    let designs = StrataOwnEditor.all.designs
                    if designs.isEmpty { Text("Make one first: Choose Interface") }
                    ForEach(designs) { design in Button(design.name) { if let url = StrataOwnFile.write(design) { shared = Shared(file: url) } } }
                } label: { row("Interface", "rectangle.3.group.fill", .purple) }
                Menu {
                    ForEach(StrataMods.targets(apps).filter { $0.container != nil }) { target in Button(target.name) { save(target) } }
                } label: { row("Game save", "externaldrive.fill", .green) }
                NavigationLink { StrataModsList(apps: apps) } label: { row("Cheat file", "wand.and.stars", .orange) }
                if busy { ProgressView() }
            } header: { Text("To send") } footer: {
                Text("A save can hold your account details. Send it only to people you trust.")
            }
            Section("Community") {
                NavigationLink { StrataPadCommunityPage(done: {}) } label: { row("Controllers", "person.3.fill", .blue) }
                NavigationLink { StrataInterfaceCommunityPage() } label: { row("Interfaces", "person.3.sequence.fill", .purple) }
                Link(destination: URL(string: "https://github.com/HKL95/Omni/issues")!) { row("Ideas and questions", "bubble.left.and.bubble.right.fill", .teal) }
            }
        }
        .navigationTitle("Share").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shared) { StrataShareSheet(items: [$0.file]) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
            guard let url = try? result.get() else { return }
            if !StrataIncoming.take(url, apps: apps, say: { message = $0 }) { message = "Omni doesn’t know this file." }
        }
    }
    private func row(_ title: String, _ symbol: String, _ tint: Color) -> some View {
        Label { Text(title).foregroundStyle(.primary) } icon: { Image(systemName: symbol).foregroundStyle(tint) }
    }
    private func controller(_ package: StrataPadPackage) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(package.name + "." + StrataPadPackage.fileType)
        guard let data = try? package.data(), (try? data.write(to: file, options: .atomic)) != nil else { message = "That preset can’t be shared."; return }
        shared = Shared(file: file)
    }
    private func save(_ target: StrataModTarget) {
        guard let container = target.container else { return }
        guard !StrataMods.running(target) else { message = "Close " + target.name + " first."; return }
        busy = true; message = nil
        let name = target.name, bundle = target.bundleID
        Task {
            do { shared = Shared(file: try await Task.detached { try StrataIncoming.pack(container, bundle: bundle, name: name) }.value) }
            catch { message = error.localizedDescription }
            busy = false
        }
    }
}

/// Files other people sent: a controller, an interface or a game save.
@MainActor enum StrataIncoming {
    static let endings = [StrataPadPackage.fileType, StrataOwnDesign.ending, StrataSaveShare.ending]

    /// The save of one game as a single file.
    nonisolated static func pack(_ container: URL, bundle: String, name: String) throws -> URL {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("Shared saves/" + UUID().uuidString, isDirectory: true)
        let folder = work.appendingPathComponent(StrataPadPackage.safeName(name), isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try StrataSaveShare.write(container, bundle: bundle, name: name, to: folder)
        let file = work.appendingPathComponent(StrataPadPackage.safeName(name) + "." + StrataSaveShare.ending)
        // Reading a folder "for uploading" hands over a zip of it.
        var coordination: NSError?, copy: Error?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordination) { zip in
            do { try fm.copyItem(at: zip, to: file) } catch { copy = error }
        }
        if let problem = coordination ?? copy { throw problem }
        try? fm.removeItem(at: folder)
        return file
    }

    /// true when the file is one of Omni's; `say` gets what happened.
    @discardableResult static func take(_ url: URL, apps: [LCAppModel], say: @escaping (String) -> Void) -> Bool {
        switch url.pathExtension.lowercased() {
        case StrataOwnDesign.ending:
            say(StrataOwnFile.take(url))
        case StrataPadPackage.fileType:
            let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size <= StrataPadPackage.mostBytes, let package = (try? Data(contentsOf: url)).flatMap({ StrataPadPackage($0) }) else { say("That isn’t a controller file."); return true }
            StrataPads.keep(package)
            say("Added the controller “\(package.name)”. Use it from the controller editor › My presets.")
        case StrataSaveShare.ending:
            save(url, apps: apps, say: say)
        default:
            return false
        }
        return true
    }

    private static func save(_ url: URL, apps: [LCAppModel], say: @escaping (String) -> Void) {
        let fm = FileManager.default
        let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
        let work = fm.temporaryDirectory.appendingPathComponent("save-" + UUID().uuidString, isDirectory: true)
        guard (try? fm.createDirectory(at: work, withIntermediateDirectories: true)) != nil, extractSafely(url.path, work.path, StrataSaveShare.mostBytes) == 0,
              let (manifest, folder) = StrataSaveShare.read(work) else { say("That isn’t a save Omni can read."); return }
        guard let target = StrataMods.targets(apps).first(where: { $0.bundleID == manifest.bundle && $0.container != nil }), let container = target.container else {
            say("This save is for a game that isn’t here, or hasn’t been opened yet."); return
        }
        guard !StrataMods.running(target) else { say("Close " + target.name + " first, then open the file again."); return }
        let alert = UIAlertController(title: "Replace the save of \(target.name)?", message: "Your current save is kept in Omni’s folder under SaveSafety.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in try? fm.removeItem(at: work) })
        alert.addAction(UIAlertAction(title: "Replace", style: .destructive) { _ in
            let safety = LCPath.docPath.appendingPathComponent("SaveSafety/" + StrataPadPackage.safeName(target.name) + "-\(Int(Date().timeIntervalSince1970))", isDirectory: true)
            do { try StrataSaveShare.apply(folder, manifest, to: container, safety: safety); say("The save of \(target.name) was replaced.") }
            catch { say(error.localizedDescription) }
            try? fm.removeItem(at: work)
        })
        var top = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }?.rootViewController
        while let next = top?.presentedViewController { top = next }
        top?.present(alert, animated: true)
    }
}

/// Interfaces people have given to Omni's repository on GitHub.
struct StrataInterfaceCommunityPage: View {
    private static let list = URL(string: "https://api.github.com/repos/HKL95/Omni/contents/community/interfaces?ref=main")!
    private static let newFile = "https://github.com/HKL95/Omni/new/main/community/interfaces"
    private struct Entry: Decodable { let name: String; let size: Int; let download_url: URL? }
    private struct Item: Identifiable { let id: String; let design: StrataOwnDesign; let data: Data }
    @State private var items: [Item] = []
    @State private var loading = true
    @State private var failure: String?
    @State private var note: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section {
                if loading { ProgressView() }
                if let failure { Text(failure).foregroundStyle(.secondary) }
                ForEach(items) { item in
                    HStack(spacing: 12) {
                        StrataOwnPicture(design: item.design, wide: false, apps: DataManager.shared.model.apps).frame(width: 44)
                        Text(item.design.name)
                        Spacer()
                        Button("Get") { add(item) }.buttonStyle(.borderedProminent).controlSize(.small)
                    }
                }
                if let note { Text(note).font(.footnote) }
            }
            Section {
                Menu {
                    let mine = StrataOwnEditor.all.designs
                    if mine.isEmpty { Text("Make one first: Choose Interface") }
                    ForEach(mine) { design in Button(design.name) { give(design) } }
                } label: { Label("Share yours", systemImage: "square.and.arrow.up") }
            } footer: {
                Text("Omni copies it and opens GitHub: paste, then propose the file. A GitHub account is needed, and your name there is public.")
            }
        }
        .navigationTitle("Community interfaces").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }
    private func add(_ item: Item) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("community." + StrataOwnDesign.ending)
        guard (try? item.data.write(to: file, options: .atomic)) != nil else { return }
        note = StrataOwnFile.take(file)
    }
    private func give(_ design: StrataOwnDesign) {
        guard let data = design.file, let text = String(data: data, encoding: .utf8), var page = URLComponents(string: Self.newFile) else { return }
        UIPasteboard.general.string = text
        note = "Copied. Paste it on GitHub."
        page.queryItems = [URLQueryItem(name: "filename", value: design.fileName)]
        if let url = page.url { openURL(url) }
    }
    private func load() async {
        defer { loading = false }
        guard items.isEmpty else { return }
        var request = URLRequest(url: Self.list, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let answer = try? await URLSession.shared.data(for: request), let status = (answer.1 as? HTTPURLResponse)?.statusCode else { failure = "Couldn’t connect. Try again later."; return }
        if status == 403 || status == 429 { failure = "GitHub is busy. Try again in an hour."; return }
        let entries = (try? JSONDecoder().decode([Entry].self, from: answer.0)) ?? []
        for entry in entries.filter({ $0.name.hasSuffix("." + StrataOwnDesign.ending) && $0.size < 1_000_000 }).prefix(40) {
            guard let url = entry.download_url, url.scheme == "https", url.host == "raw.githubusercontent.com",
                  let data = try? await URLSession.shared.data(from: url).0, let design = StrataOwnDesign.read(data) else { continue }
            items.append(Item(id: entry.name, design: design, data: data))
        }
        if items.isEmpty { failure = "Nothing has been shared yet. Yours can be the first." }
    }
}
