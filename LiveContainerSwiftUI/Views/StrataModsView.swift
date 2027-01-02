import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings › Game Mods: the games, each with its mods and cheat codes.
struct StrataModsList: View {
    let apps: [LCAppModel]
    @State private var targets: [StrataModTarget] = []
    var body: some View {
        Form {
            Section {
                StrataSteps(steps: [("arrow.down.circle", "Download a mod"), ("plus.app", "Add it to the game"), ("play.fill", "Switch on and play")])
            }
            Section {
                ForEach(targets) { target in
                    NavigationLink { StrataModsPage(target: target) } label: {
                        Label {
                            Text(target.name)
                        } icon: { Image(systemName: target.nx ? "wand.and.stars" : "photo.on.rectangle") }
                    }
                }
                if targets.isEmpty { Text("No games yet.").foregroundStyle(.secondary) }
            } footer: {
                Label("NX2Apple games take mods and cheats. Other games: swapping files only.", systemImage: "wand.and.stars")
            }
            Section { NavigationLink { StrataModSourcesPage() } label: { Label("Sources", systemImage: "list.bullet.rectangle") } }
        }
        .navigationTitle("Game Mods").navigationBarTitleDisplayMode(.inline)
        .onAppear { targets = StrataMods.targets(apps) }
    }
}

struct StrataModsPage: View {
    @State var target: StrataModTarget
    @State private var titleID = ""
    @State private var mods: [StrataMod] = []
    @State private var cheats: [StrataMods.CheatFile] = []
    @State private var importing = false
    @State private var online = false
    @State private var incoming: StrataMods.Incoming?
    @State private var busy = false
    @State private var failure: String?
    @State private var added: String?
    @State private var typing = false
    @State private var found: String?
    @State private var codes = ""
    @State private var shared: Shared?
    private struct Shared: Identifiable { let id = UUID(); let file: URL }

    var body: some View {
        Form {
            Section {
                Button { importing = true } label: { Label("Add a mod", systemImage: "plus.circle.fill").font(.headline) }.disabled(busy)
                Button { online = true } label: { Label("Get mods online", systemImage: "globe").font(.headline) }.disabled(busy)
                if busy { HStack(spacing: 10) { ProgressView(); Text("Unpacking and checking…").foregroundStyle(.secondary) } }
                if let added { Label(added, systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(.green) }
                if let failure { Label(failure, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange) }
            } footer: {
                Text(target.nx ? "Pick a .zip, .7z, folder or cheat .txt. Omni sorts it out." : "Pick a .zip or folder. Files go where their names match, or as laid out in Documents, Library or Game.app folders. Switching off undoes it.")
            }
            Section {
                if target.nx {
                    HStack { Text("NX2Apple game"); Spacer(); Text(target.titleID.isEmpty ? "ID unknown" : target.titleID).font(.footnote.monospaced()).foregroundStyle(.secondary) }
                } else {
                    Text("Omni didn’t recognise this as a game made with NX2Apple.").font(.footnote)
                }
                if !target.shell, !target.nx || target.titleID.isEmpty {
                    TextField("Title ID (optional, 16 characters)", text: $titleID).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    Button(target.nx ? "Save the ID" : "It is an NX2Apple game") { mark(titleID) }
                }
                if !target.shell, StrataMods.told[target.bundleID] != nil { Button("Detect it automatically again", role: .destructive) { mark(nil) } }
            }
            if !mods.isEmpty {
                Section("Mods") {
                    ForEach(mods) { mod in
                        Toggle(isOn: Binding(get: { mod.on }, set: { set(mod, $0) })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(mod.name)
                                Text("\(mod.files) file\(mod.files == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions { Button(role: .destructive) { run { try StrataMods.remove(mod, from: target) } } label: { Label("Delete", systemImage: "trash") } }
                    }
                }
            }
            if target.nx {
                ForEach(cheats) { file in
                    Section {
                        if !file.fits { Label("For another version of the game", systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange) }
                        ForEach(file.cheats) { cheat in
                            Toggle(cheat.name, isOn: Binding(get: { file.on.contains(cheat.id) }, set: { on in run { try StrataMods.switchCheat(cheat.id, on: on, in: file, of: target) } })).disabled(!file.fits)
                        }
                        Button { shared = Shared(file: file.url) } label: { Label("Share this cheat file", systemImage: "square.and.arrow.up") }
                    } header: { Label("Cheats", systemImage: "wand.and.stars") } footer: { Text("Cheats that change the game’s code can’t run on iPhone.") }
                }
                if !target.buildID.isEmpty {
                    Section {
                        Button(action: findCheats) { Label("Find cheats online", systemImage: "magnifyingglass") }.disabled(busy)
                        Button { typing = true } label: { Label("Type or paste cheat codes", systemImage: "keyboard") }
                        if let found { Text(found).font(.footnote) }
                    } footer: { Text("From the community cheat database on GitHub, for your exact version. Codes are plain text, not checked by anyone in particular.") }
                }
            }
        }
        .navigationTitle(target.name).navigationBarTitleDisplayMode(.inline)
        .onAppear { if !busy, incoming == nil { StrataMods.cleanUp() }; reload() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item, .folder]) { result in
            guard let url = try? result.get() else { return }
            work({ try StrataMods.open(url, for: target) }) { incoming = $0 }
        }
        .sheet(item: $incoming) { package in
            StrataModPreview(package: package, game: target.name) { add in
                incoming = nil
                if add { work({ try StrataMods.install(package, into: target) }) { _ in added = "Added “\(package.name)”. It is listed below: check that it is switched on, then start the game." } }
                else { try? FileManager.default.removeItem(at: package.folder) }
            }
        }
        .sheet(isPresented: $typing) { editor }
        .sheet(isPresented: $online) {
            StrataModWebView(game: target.name, title: target.titleID, nx: target.nx) { file in
                work({ defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }; return try StrataMods.open(file, for: target) }) { incoming = $0 }
            }
        }
        .sheet(item: $shared) { StrataShareSheet(items: [$0.file]) }
    }

    private var editor: some View {
        NavigationView {
            TextEditor(text: $codes).font(.system(.footnote, design: .monospaced)).autocorrectionDisabled().textInputAutocapitalization(.never).padding(8)
                .navigationTitle("Cheat codes").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { typing = false } }
                    ToolbarItem(placement: .confirmationAction) { Button("Add") { typing = false; run { try StrataMods.addCheats(codes, to: target); codes = "" } }.disabled(codes.isEmpty) }
                }
        }.navigationViewStyle(.stack)
    }

    private func mark(_ id: String?) {
        var all = StrataMods.told
        all[target.bundleID] = id.map { StrataModLogic.isHex16($0) ? $0.uppercased() : "" }
        StrataMods.told = all
        if let app = DataManager.shared.model.apps.first(where: { $0.bundleIdentifier == target.bundleID }), let next = StrataMods.targets([app]).first { target = next }
        reload()
    }
    private func findCheats() {
        busy = true; found = nil; failure = nil
        Task { @MainActor in
            do { found = try await StrataModFetch.findCheats(for: target) } catch { failure = error.localizedDescription }
            busy = false
            reload()
        }
    }
    private func reload() {
        mods = StrataMods.list(target)
        cheats = target.nx ? StrataMods.cheatFiles(target) : []
    }
    private func set(_ mod: StrataMod, _ on: Bool) { work({ try StrataMods.set(mod.id, on: on, for: target) }) { _ in } }
    private func run(_ action: () throws -> Void) {
        do { try action(); failure = nil } catch { failure = error.localizedDescription }
        reload()
    }
    @MainActor private func work<T: Sendable>(_ action: @escaping @Sendable () throws -> T, done: @escaping (T) -> Void) {
        busy = true; failure = nil; added = nil
        Task {
            do { done(try await Task.detached(priority: .userInitiated, operation: action).value) } catch { failure = error.localizedDescription }
            busy = false
            reload()
        }
    }
}

/// What Omni found in a download, before anything is changed.
struct StrataModPreview: View {
    let package: StrataMods.Incoming
    let game: String
    let answer: (Bool) -> Void
    var body: some View {
        NavigationView {
            List {
                Section {
                    ForEach(package.checks) { check in
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(check.title)
                                Text(check.detail).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: check.level == .passed ? "checkmark.shield.fill" : check.level == .warning ? "exclamationmark.triangle.fill" : "xmark.octagon.fill")
                                .foregroundStyle(check.level == .passed ? Color.green : check.level == .warning ? .orange : .red)
                        }
                    }
                } header: { Text(package.blocked ? "Safety check: blocked" : "Safety check") } footer: {
                    Text("Omni’s own checks of what is inside. They aren’t an antivirus.")
                }
                Section("Found") {
                    ForEach(Array(package.plan.parts.enumerated()), id: \.offset) { _, part in
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(part.name)
                                Text("\(title(part.kind)) · \(part.copies.count) file\(part.copies.count == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: symbol(part)) }
                    }
                    if package.plan.parts.isEmpty { Label("Nothing here can be added. The reason is below.", systemImage: "xmark.circle").foregroundStyle(.secondary) }
                }
                if !package.plan.notes.isEmpty {
                    Section { ForEach(package.plan.notes, id: \.self) { Label($0, systemImage: "info.circle").font(.footnote) } }
                }
                if !package.inside.isEmpty {
                    Section { DisclosureGroup("What’s inside") { ForEach(package.inside, id: \.self) { Text(verbatim: $0).font(.caption2).foregroundStyle(.secondary) } } }
                }
            }
            .navigationTitle(game).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { answer(false) } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { answer(true) }.disabled(package.plan.parts.isEmpty || package.blocked) }
            }
        }
        .navigationViewStyle(.stack)
        .interactiveDismissDisabled()
    }
    private func title(_ kind: StrataModLogic.Part.Kind) -> String {
        switch kind { case .gameFiles: return "Game files mod"; case .cheats: return "Cheat codes"; case .replace: return "Replaces game files" }
    }
    private func symbol(_ part: StrataModLogic.Part) -> String {
        if part.kind == .cheats { return "wand.and.stars" }
        let pictures = part.copies.filter { ["png", "jpg", "jpeg", "bntx", "bfres", "dds", "ktx", "astc", "pvr", "webp"].contains(($0.destination as NSString).pathExtension.lowercased()) }
        return pictures.count * 2 >= part.copies.count ? "photo.on.rectangle" : "doc.on.doc"
    }
}

/// The game menu's Mods.
@MainActor enum StrataModsPresenter {
    static func show(_ app: LCAppModel) {
        let found = StrataMods.targets([app])
        guard let first = found.first else { return }
        let page: AnyView = found.count == 1 ? AnyView(StrataModsPage(target: first)) : AnyView(StrataModsList(apps: [app]))
        let holder = UIHostingController(rootView: AnyView(EmptyView()))
        holder.rootView = AnyView(NavigationView { page.toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { [weak holder] in holder?.dismiss(animated: true) } } } }.navigationViewStyle(.stack))
        var top = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.filter { $0.activationState == .foregroundActive }.flatMap(\.windows).first { $0.isKeyWindow }?.rootViewController
        while let next = top?.presentedViewController { top = next }
        top?.present(holder, animated: true)
    }
}
