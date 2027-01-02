import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Adding and removing apps on Omni's own screens. The installing itself is LiveContainer's.
struct StrataAppsPage: View {
    /// Closes Settings, where the installer's questions can't appear.
    let close: () -> Void
    @EnvironmentObject private var sharedModel: SharedModel
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    @State private var importing = false
    @State private var linking = false
    @State private var link = ""
    @State private var adding = false
    @State private var removing: LCAppModel?
    @State private var problem: String?
    @State private var copying = false

    private var apps: [LCAppModel] {
        sharedModel.apps.filter { !($0.appInfo is BuiltInSideStoreAppInfo) && !($0.appInfo is StrataPhoneAppInfo) && !($0.appInfo is StrataSettingsAppInfo) }
            .sorted { names.name($0).localizedStandardCompare(names.name($1)) == .orderedAscending }
    }

    var body: some View {
        List {
            Section {
                Button { importing = true } label: { Label("Add an IPA file", systemImage: "plus.circle.fill").font(.headline) }.disabled(copying)
                Button { link = ""; linking = true } label: { Label("Add an IPA from a link", systemImage: "link") }.disabled(copying)
                Button { adding = true } label: { Label("Add a web game or iPhone game", systemImage: "globe") }
                if copying { HStack(spacing: 10) { ProgressView(); Text("Reading the file…").foregroundStyle(.secondary) } }
                if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
            } footer: { Text("Settings closes and a bar shows the installation.") }
            Section("Installed") {
                ForEach(apps, id: \.self) { app in
                    HStack(spacing: 10) {
                        LiveBoardIconImage(app: app, dark: false).frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: names.name(app)).lineLimit(1)
                            Text(verbatim: app.bundleIdentifier).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        Button { removing = app } label: { Image(systemName: "trash").foregroundStyle(.red).frame(width: 36, height: 36).contentShape(Rectangle()) }
                            .buttonStyle(.borderless).accessibilityLabel("Delete " + names.name(app))
                    }
                }
                if apps.isEmpty { Text("No apps added yet.").foregroundStyle(.secondary) }
            }
            Section { } footer: { Text("iPhone and web games are removed in iPhone Apps. Containers, signing and other per-app options are under LiveContainer.") }
        }
        .navigationTitle("Add & Delete Apps").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.ipa, .tipa]) { result in
            if case .success(let url) = result { take(url) }
        }
        .alert("Add from a link", isPresented: $linking) {
            TextField("https://…/app.ipa", text: $link)
            Button("Add") { if let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "https" { install(url) } else { problem = "Enter an https link to an .ipa file." } }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $adding) { StrataAddGameView() }
        .confirmationDialog(removing.map { "Delete " + names.name($0) + "?" } ?? "", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Delete app, keep its saves", role: .destructive) { remove(data: false) }
            Button("Delete app and its saves", role: .destructive) { remove(data: true) }
        }
    }
    /// A copy of its own, so that it can still be read after Settings has closed.
    private func take(_ url: URL) {
        copying = true; problem = nil
        Task {
            let copy = await Task.detached(priority: .userInitiated) { () -> URL? in
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("web-ipa-" + UUID().uuidString, isDirectory: true)
                guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return nil }
                let place = folder.appendingPathComponent(url.lastPathComponent)
                return (try? FileManager.default.copyItem(at: url, to: place)) == nil ? nil : place
            }.value
            copying = false
            if let copy { install(copy) } else { problem = "That file can’t be read." }
        }
    }
    private func install(_ url: URL) {
        close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { NotificationCenter.default.post(name: NSNotification.InstallAppNotification, object: ["url": url]) }
    }
    private func remove(data: Bool) {
        guard let app = removing else { return }
        removing = nil; problem = nil
        guard !StrataRunningGames.isOpen(app) else { problem = "Close " + names.name(app) + " first."; return }
        let info = app.appInfo
        do {
            let path: String? = info.bundlePath()
            guard let path else { throw CocoaError(.fileNoSuchFile) }
            let containers = info.containers
            try FileManager.default.removeItem(atPath: path)
            sharedModel.apps.removeAll { $0 == app }
            sharedModel.hiddenApps.removeAll { $0 == app }
            if data {
                for container in containers {
                    let folder = container.folderName
                    try? FileManager.default.removeItem(at: LCPath.dataPath.appendingPathComponent(folder))
                    LCUtils.removeAppKeychain(dataUUID: folder)
                    DataManager.shared.model.appDataFolderNames.removeAll { $0 == folder }
                }
            }
        } catch { problem = error.localizedDescription }
    }
}

/// A bar over the launcher while an app installs, since the installer's own bar belongs to the old list.
@MainActor enum StrataInstallHUD {
    private static var window: UIWindow?
    private static let label = UILabel()
    private static let bar = UIProgressView(progressViewStyle: .default)
    static func show(_ on: Bool) {
        if !on { window?.isHidden = true; window = nil; return }
        guard window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) else { return }
        let next = UIWindow(windowScene: scene)
        next.windowLevel = .alert - 1
        next.isUserInteractionEnabled = false
        let holder = UIViewController(), card = UIView()
        holder.view.backgroundColor = .clear
        card.backgroundColor = UIColor(white: 0.08, alpha: 0.92); card.layer.cornerRadius = 16
        label.textColor = .white; label.font = .systemFont(ofSize: 14, weight: .semibold); label.textAlignment = .center
        label.text = "Installing…"; bar.progress = 0
        for view in [card, label, bar] { view.translatesAutoresizingMaskIntoConstraints = false }
        holder.view.addSubview(card); card.addSubview(label); card.addSubview(bar)
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: holder.view.centerXAnchor), card.bottomAnchor.constraint(equalTo: holder.view.safeAreaLayoutGuide.bottomAnchor, constant: -24), card.widthAnchor.constraint(equalToConstant: 280),
            label.topAnchor.constraint(equalTo: card.topAnchor, constant: 14), label.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16), label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            bar.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 10), bar.leadingAnchor.constraint(equalTo: label.leadingAnchor), bar.trailingAnchor.constraint(equalTo: label.trailingAnchor), bar.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16)])
        next.rootViewController = holder
        next.isHidden = false
        window = next
    }
    static func update(_ value: Float) {
        guard window != nil else { return }
        bar.setProgress(value, animated: true)
        label.text = "Installing… \(Int(value * 100)) %"
    }
}
/// Kept apart from the long list view, which has enough to work out already.
struct StrataInstallWatch: ViewModifier {
    let visible: Bool
    let progress: Float
    func body(content: Content) -> some View {
        content.onChange(of: visible) { StrataInstallHUD.show($0) }.onChange(of: progress) { StrataInstallHUD.update($0) }
    }
}
