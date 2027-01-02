import SwiftUI

/// The version shown everywhere. Change it here only: it never follows the build number.
enum StrataVersion {
    /// Four numbers. Each release raises the last one (1.4.0.0, 1.4.0.1 …); the third only when asked for.
    static let marketing = "1.0.3.8"
    static let channel = "Release"
    static var display: String { marketing }
    static var full: String { display + " • " + channel }
}

/// The app's own name, and the one the user gave it in Customize › Name.
enum StrataName {
    static let app = "Omni"
    static func shown(_ saved: String) -> String {
        let own = StrataHomeName.decode(saved).text.trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? app : own
    }
}

extension Notification.Name {
    /// Any interface posts this to open the Settings app, on the page named by its object if there is one.
    static let strataOpenSettings = Notification.Name("StrataOpenSettings")
    /// Asks the interface on screen to open its Customize window.
    static let strataOpenCustomize = Notification.Name("StrataOpenCustomize")
    /// Opens the list of interfaces.
    static let strataOpenInterface = Notification.Name("StrataOpenInterface")
    /// Settings posts this to show the app-management list.
    static let strataOpenAppManagement = Notification.Name("StrataOpenAppManagement")
}

/// One place for every Strata setting: quick tiles (the same ones as the iOS Home tools page), search,
/// and grouped sections that open the existing settings screens.
struct StrataSettingsApp: View {
    /// Opens on this page, if set.
    @Binding var start: String?
    let openCustomize: () -> Void
    let close: () -> Void
    @EnvironmentObject private var sharedModel: SharedModel
    @AppStorage(StrataHomeName.key, store: LCUtils.appGroupUserDefault) private var homeName = ""
    @State private var query = ""
    @State private var errorInfo: String?

    private struct Entry: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let tint: Color
        let section: String
        let keywords: String
        let destination: () -> AnyView
    }

    @StateObject private var artwork = LiveBoardArtworkStore()
    private var launcherApps: [LCAppModel] { sharedModel.apps + StrataPhoneApps.shared.models }
    private func look(_ page: StrataCustomizePage, _ tint: Color, _ keywords: String) -> Entry {
        Entry(id: page.rawValue, title: page.title, symbol: page.symbol, tint: tint, section: "Customize", keywords: "customize " + keywords) {
            AnyView(StrataCustomizePageView(page: page, app: sharedModel.apps.first { liveBoardAppKey($0) == StrataLastSelection.key }, artwork: artwork, close: close))
        }
    }
    /// Whether the interfaces in use have something to arrange on screen.
    private var arranges: Bool { [LiveBoardMode.ios, .cinematic, .bigPicture, .mine].contains { StrataInterfaceSplit.uses($0) } }
    private var allApps: [LCAppModel] { sharedModel.apps + sharedModel.hiddenApps }

    private func friends(_ way: StrataFriendsWay) -> AnyView {
        guard #available(iOS 16.0, *) else { return AnyView(EmptyView()) }
        return AnyView(friendsPage(way))
    }
    private var entries: [Entry] {
        [
            look(.interface, .teal, "choose interface sort order arrange rotation portrait landscape my interface create own"),
            look(.background, .pink, "background effect smart picture colours movement transition"),
            look(.icons, .orange, "icons style 3d depth corners dark"),
            look(.buttons, .purple, "buttons dock play together layout maximum"),
            look(.sound, .red, "sound game music navigation sounds volume silent mode previews apple music"),
            look(.name, .indigo, "home name style depth glass light carved font animation"),
            Entry(id: "categories", title: "Categories & visibility", symbol: "tag.fill", tint: .green, section: "Customize", keywords: "categories hide hidden shown games visibility library") { AnyView(StrataCategoriesView(apps: launcherApps)) },
            Entry(id: "customize", title: "Customize Homepage", symbol: "paintbrush.fill", tint: .blue, section: "Customize", keywords: "customize arrange on screen layout sizes wallpaper edit home large icons") { AnyView(EmptyView()) },
            Entry(id: "jit", title: "JIT", symbol: "bolt.fill", tint: .yellow, section: "Performance", keywords: "jit enabler stikjit debugger script universal localdevvpn pairing sidejitserver jitstreamer address udid") { AnyView(LiveBoardJITSetup(embedded: true)) },
            Entry(id: "memory", title: "Memory & Signing", symbol: "memorychip", tint: .green, section: "Performance", keywords: "ram memory limit bypass entitlement increased capability apple id overlay") { AnyView(StrataMemorySettings()) },
            Entry(id: "framegen", title: "Game performance", symbol: "speedometer", tint: .purple, section: "Performance", keywords: "performance game mode fps frame generation metal hud 120hz jit helper memory") { AnyView(StrataPerformanceList(apps: sharedModel.apps)) },
            Entry(id: "storage", title: "Storage", symbol: "internaldrive", tint: .gray, section: "Performance", keywords: "storage space size cache data") { AnyView(LCStorageManagementView()) },
            Entry(id: "return", title: "Return to Omni", symbol: "house.fill", tint: .indigo, section: "Playing", keywords: "return home button controller three finger tap gesture leave game close menu combination keep open alive background reopen") { AnyView(StrataReturnSettings()) },
            Entry(id: "saves", title: "Backup & Saves", symbol: "externaldrive.fill.badge.icloud", tint: .blue, section: "Playing", keywords: "saves backup restore sync icloud save manager history new iphone settings wallpapers music transfer") { AnyView(StrataSavesView()) },
            Entry(id: "playtime", title: "Playtime", symbol: "clock.fill", tint: .cyan, section: "Playing", keywords: "playtime hours played time tracking statistics week") { AnyView(StrataPlaytimeView(apps: allApps)) },
            Entry(id: "controllers", title: "Controllers", symbol: "gamecontroller.fill", tint: .blue, section: "Controller", keywords: "controllers connected players player 1 2 reassign remap keys bluetooth gamepad keyboard mouse magic ipad layout on-screen") { () -> AnyView in if #available(iOS 16.0, *) { return AnyView(StrataControllersView()) } else { return AnyView(EmptyView()) } },
            Entry(id: "coop", title: "Play with Friends", symbol: "person.2.fill", tint: .green, section: "Controller", keywords: "play together co-op coop controller player 2 another phone friend pair code connect gamepad second phone nearby multiplayer invite") { friends(.share) },
            Entry(id: "together", title: "Play Together", symbol: "envelope.fill", tint: .orange, section: "Controller", keywords: "") { friends(.each) },
            Entry(id: "windows", title: "Multitask Mode", symbol: "macwindow.on.rectangle", tint: .teal, section: "Playing", keywords: "multitask mode windows and guide floating controller joystick gamepad drop guide notes walkthrough handle corner windows multitask window split half side by side picture in picture") { if #available(iOS 16.1, *) { return AnyView(LCMultitaskSettingView()) } else { return AnyView(Text("Requires iOS 16.1 or later.")) } },
            Entry(id: "themes", title: "Theme", symbol: "paintbrush.fill", tint: .orange, section: "Customize", keywords: "theme themes background icons buttons home name customize homepage scene animated spaceship stars orbs shinobi ninja dinosaur eggs donuts glass material ocean synthwave sakura arcade") { AnyView(StrataThemeHub(app: sharedModel.apps.first { liveBoardAppKey($0) == StrataLastSelection.key }, artwork: artwork, arrange: arranges ? openCustomize : nil, close: close)) },
            Entry(id: "pergame", title: "Per Game Settings", symbol: "tablecells.fill", tint: .blue, section: "Apps", keywords: "per game settings table overview all games performance controller wallpaper music mods at a glance categories hidden") { AnyView(StrataPerGamePage(apps: sharedModel.apps, artwork: artwork)) },
            Entry(id: "manage", title: "Add & Delete Apps", symbol: "square.and.arrow.down.on.square.fill", tint: .blue, section: "Apps", keywords: "install remove delete add ipa tipa apps manage uninstall link") { AnyView(StrataAppsPage(close: close)) },
            Entry(id: "profile", title: "Profile", symbol: "person.crop.circle.fill", tint: .blue, section: "System", keywords: "profile apple id account sign in login password key api steamgriddb signing identity personal data backup playtime") { AnyView(StrataProfilePage(apps: sharedModel.apps)) },
            Entry(id: "artwork", title: "Game Artwork", symbol: "photo.stack.fill", tint: .indigo, section: "Apps", keywords: "artwork covers backgrounds icons steamgriddb pictures automatic") { AnyView(StrataArtworkFillPage(apps: sharedModel.apps)) },
            Entry(id: "mods", title: "Game Mods", symbol: "wand.and.stars", tint: .pink, section: "Apps", keywords: "mods mod cheats cheat codes graphics texture skin romfs patch nx2apple") { AnyView(StrataModsList(apps: sharedModel.apps)) },
            Entry(id: "share", title: "Share", symbol: "square.and.arrow.up.fill", tint: .teal, section: "Apps", keywords: "share send receive friend community controller interface save cheat airdrop file omnipad omnilayout omnisave") { AnyView(StrataShareView(apps: sharedModel.apps)) },
            Entry(id: "nxlanding", title: "NX2Apple Games", symbol: "gamecontroller.fill", tint: .purple, section: "Apps", keywords: "nx2apple nxnative landing screen presets env skip start settings") { AnyView(StrataNXLandingList(apps: sharedModel.apps)) },
            Entry(id: "iphone", title: "iPhone Apps", symbol: "iphone", tint: .blue, section: "Apps", keywords: "iphone native ios apps shortcut url add") { AnyView(StrataPhoneAppsView()) },
            Entry(id: "extensions", title: "App Extensions", symbol: "puzzlepiece.extension", tint: .teal, section: "Apps", keywords: "extensions share widgets plugins helper") { AnyView(StrataExtensionsView(apps: sharedModel.apps)) },
            Entry(id: "sources", title: "Sources", symbol: "books.vertical", tint: .orange, section: "Apps", keywords: "sources repositories install altstore") { AnyView(LCSourcesView(embedded: true)) },
            Entry(id: "tweaks", title: "Tweaks", symbol: "wrench.and.screwdriver", tint: .pink, section: "Apps", keywords: "tweaks dylib inject") { AnyView(LCTweaksView(embedded: true)) },
            Entry(id: "runtime", title: "Runtime Manager", symbol: "shippingbox.fill", tint: .brown, section: "System", keywords: "runtime guests files backups restore containers hostjit") { if #available(iOS 16.0, *) { return AnyView(runtimeCenter) } else { return AnyView(Text("Requires iOS 16 or later.")) } },
            Entry(id: "refresh", title: "Refresh", symbol: "arrow.triangle.2.circlepath", tint: .cyan, section: "System", keywords: "refresh auto background wireguard localdevvpn connect sidestore expiry certificate vpn shortcut automation") { AnyView(StrataAutoRefreshSettings()) },
            Entry(id: "identity", title: "Signing Identity", symbol: "signature", tint: .mint, section: "System", keywords: "signing identity certificate localsigner keychain") { if #available(iOS 16.0, *) { return AnyView(StrataIdentitySettings()) } else { return AnyView(Text("Requires iOS 16 or later.")) } },
            Entry(id: "language", title: "Language", symbol: "globe", tint: .blue, section: "System", keywords: "language english chinese 中文 简体 繁體 语言 語言 translation") { AnyView(StrataLanguagePage(close: close)) },
            Entry(id: "advanced", title: "Advanced (LiveContainer)", symbol: "gearshape.2", tint: .gray, section: "System", keywords: "advanced livecontainer settings certificate import jit-less multiple 32-bit emulator links notifications developer") { AnyView(LCSettingsView(embedded: true)) },
            Entry(id: "about", title: "About", symbol: "info.circle", tint: .blue, section: "About", keywords: "about version update runtime credits github") { AnyView(StrataAboutView()) },
        ]
    }

    @available(iOS 16.0, *)
    private var runtimeCenter: some View {
        StrataRuntimeCenter(apps: allApps, launch: { app in Task { do {
            if app.uiIsLocked && !sharedModel.isHiddenAppUnlocked { guard try await LCUtils.authenticateUser() else { return } }
            try await app.runApp()
        } catch { errorInfo = error.localizedDescription } } }, manage: { _ in openManagement() })
    }

    private func quick(editing: Bool) -> some View {
        let apps = allApps
        var pages = entries.map { entry in
            StrataQuickItem(id: entry.id, title: entry.title, symbol: entry.symbol, tint: entry.tint, fact: { StrataQuickFacts.fact(entry.id, apps: apps) }, kind: .page { if entry.id == "customize" { openCustomize() } else { open(entry.id) } })
        }
        return StrataQuickSettings(pages: pages, openInterface: {
            close()
            // The list can only open once this window is gone.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NotificationCenter.default.post(name: .strataOpenInterface, object: nil) }
        }, open: { open($0) }, editing: editing).strataUnturned()
    }
    private var matches: [Entry] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return entries }
        return entries.filter { $0.id != "together" }.filter { $0.title.localizedCaseInsensitiveContains(text) || $0.title.ui.localizedCaseInsensitiveContains(text) || $0.section.ui.localizedCaseInsensitiveContains(text) || $0.keywords.localizedCaseInsensitiveContains(text) || $0.section.localizedCaseInsensitiveContains(text) }
    }

    @State private var path: [String] = []
    @State private var started = false

    var body: some View { pages.strataReading() }
    @ViewBuilder private var pages: some View {
        if #available(iOS 16.0, *) {
            // Value-based navigation: every row pushes its own destination reliably
            // (NavigationView links in a long List could highlight without opening).
            NavigationStack(path: $path) {
                content.navigationDestination(for: String.self) { id in destination(id) }
            }
            .onAppear { if let start, path.isEmpty, !started { path = [start] }; started = true }
        } else {
            NavigationView { content }.navigationViewStyle(.stack)
        }
    }

    private var content: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    (StrataAppIcon.image ?? StrataSettingsIcon.image).resizable().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(StrataName.shown(homeName)).font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        Text(verbatim: StrataVersion.full).font(.subheadline).foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings.version")
                    }
                }.padding(.vertical, 4)
                actionRow("Profile", symbol: "person.crop.circle.fill", tint: .blue, id: "settings.row.profile", note: "Apple ID, keys and your data") { openProfile() }
                HStack { Image(systemName: "magnifyingglass").foregroundStyle(.secondary); TextField("Search settings", text: $query).autocapitalization(.none).disableAutocorrection(true).submitLabel(.search).accessibilityIdentifier("settings.search") }
            }
            if query.isEmpty { mainSections } else {
                Section("Results") {
                    ForEach(matches) { entry in link(entry.id) }
                    if matches.isEmpty { Text("No settings match “\(query)”.").foregroundStyle(.secondary) }
                }
            }
        }
        .sheet(isPresented: $profile) { NavigationView { StrataProfilePage(apps: sharedModel.apps) }.navigationViewStyle(.stack) }
        .navigationTitle("Settings")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { close() }.accessibilityIdentifier("settings.done") } }
        .alert("Launch", isPresented: Binding(get: { errorInfo != nil }, set: { if !$0 { errorInfo = nil } })) { Button("OK") { errorInfo = nil } } message: { Text(errorInfo ?? "") }
    }

    @ViewBuilder private var mainSections: some View {
        Section {
            quick(editing: false).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        } header: {
            HStack {
                Text("Quick Settings")
                Spacer()
                Button("Edit") { open("quick") }.buttonStyle(.strataPlain).font(.subheadline.weight(.semibold)).foregroundStyle(.blue).accessibilityIdentifier("settings.quick.edit")
            }.textCase(nil)
        }
        tiles("Look & sound", ["interface", "themes", "sound", "language"])
        tiles("My games", ["manage", "pergame", "mods", "share", "iphone", "nxlanding", "livecontainer"])
        tiles("Controllers & friends", ["controllers", "coop", "return"])
        tiles("Play & performance", ["windows", "framegen", "memory", "jit"])
        tiles("Data & system", ["storage", "refresh", "runtime", "advanced", "about"])
    }

    /// A group of pages as a grid of icons, so that everything is seen at a glance.
    private func tiles(_ title: String, _ ids: [String]) -> some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 6, alignment: .top)], spacing: 14) {
                ForEach(ids, id: \.self) { id in gridTile(id) }
            }
            .padding(.vertical, 6)
            .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
        } header: { Text(title).textCase(nil) }
    }
    @ViewBuilder private func gridTile(_ id: String) -> some View {
        if id == "livecontainer" {
            face("LiveContainer", "square.stack.3d.up", .gray, warns: false, id: "settings.livecontainer") { openManagement() }
        } else if let entry = entries.first(where: { $0.id == id }) {
            let pick = { if id == "customize" { openCustomize() } else { open(id) } }
            if #available(iOS 16.0, *) {
                face(entry.title, entry.symbol, entry.tint, warns: note(id) != nil, id: "settings.row." + id, action: pick)
            } else if id == "customize" {
                face(entry.title, entry.symbol, entry.tint, warns: false, id: "settings.row." + id, action: pick)
            } else {
                NavigationLink { entry.destination().navigationTitle(entry.title.ui) } label: { faceLabel(entry.title, entry.symbol, entry.tint, warns: note(id) != nil) }
                    .buttonStyle(.plain).accessibilityIdentifier("settings.row." + id)
            }
        }
    }
    private func face(_ title: String, _ symbol: String, _ tint: Color, warns: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { faceLabel(title, symbol, tint, warns: warns) }
            .buttonStyle(.strataPlain).accessibilityIdentifier(id)
    }
    private func faceLabel(_ title: String, _ symbol: String, _ tint: Color, warns: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(LinearGradient(colors: [tint, tint.opacity(0.72)], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(alignment: .topTrailing) { if warns { Circle().fill(Color.orange).frame(width: 13, height: 13).overlay(Circle().strokeBorder(.white, lineWidth: 2)).offset(x: 4, y: -4) } }
            Text(title.ui).font(.caption2).foregroundStyle(.primary).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .top)
        }.contentShape(Rectangle())
    }

    @available(iOS 16.0, *)
    private func friendsPage(_ way: StrataFriendsWay) -> some View {
        StrataFriendsView(way: way, apps: sharedModel.apps, play: { playTogether($0) })
    }

    @ViewBuilder private func destination(_ id: String) -> some View {
        if id == "quick" { quick(editing: true) }
        else if id == "keys", #available(iOS 16.0, *) { StrataKeyMapView() }
        else if id == "community" { StrataPadCommunityPage(done: {}) }
        else if let entry = entries.first(where: { $0.id == id }) {
            entry.destination().navigationTitle(entry.title.ui)
                // Opened straight from an interface's button, so it also closes from here.
                .toolbar { ToolbarItem(placement: .confirmationAction) { if start == id, path.count == 1, StrataDockButton(rawValue: id)?.page != nil { Button("Done") { close() } } } }
        }
    }
    private func open(_ id: String) { path.append(id) }
    @State private var profile = false
    private func openProfile() { if #available(iOS 16.0, *) { open("profile") } else { profile = true } }

    private func playTogether(_ app: LCAppModel) {
        let key = liveBoardAppKey(app)
        // The answer has to leave first, and this window has to close.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { close() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { StrataControlsLibrary.select(key) }
    }
    private func note(_ id: String) -> String? { id == "memory" && !StrataMemoryNotice.allowed ? "Extra memory is off" : nil }
    private func openManagement() {
        close()
        NotificationCenter.default.post(name: .strataOpenAppManagement, object: nil)
    }
    @ViewBuilder private func link(_ id: String) -> some View {
        if let entry = entries.first(where: { $0.id == id }) {
            if id == "customize" {
                actionRow(entry.title, symbol: entry.symbol, tint: entry.tint, id: "settings.customize", note: "Arrange, sizes and wallpaper") { openCustomize() }
            } else if #available(iOS 16.0, *) {
                actionRow(entry.title, symbol: entry.symbol, tint: entry.tint, id: "settings.row." + id, chevron: true, note: note(id)) { open(id) }
            } else {
                NavigationLink { entry.destination().navigationTitle(entry.title.ui) } label: { row(entry.title, symbol: entry.symbol, tint: entry.tint) }
                    .accessibilityIdentifier("settings.row." + id)
            }
        }
    }
    /// A full-width row that looks like a settings cell (no blue link text).
    private func actionRow(_ title: String, symbol: String, tint: Color, id: String, chevron: Bool = true, note: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                row(title, symbol: symbol, tint: tint, note: note)
                Spacer(minLength: 8)
                if chevron { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.strataPlain)
        .accessibilityIdentifier(id)
    }
    private func row(_ title: String, symbol: String, tint: Color, note: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 29, height: 29).background(tint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).foregroundStyle(.primary)
                if let note, !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

/// The app's own icon as installed.
enum StrataAppIcon {
    static let image: Image? = UIImage(contentsOfFile: Bundle.main.bundleURL.appendingPathComponent("AppIcon60x60@2x.png").path).map { Image(uiImage: $0) }
}

/// Gear icon shared by the Settings header and the built-in Settings app tile.
enum StrataSettingsIcon {
    static let uiImage: UIImage = {
        let size = CGSize(width: 180, height: 180)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colors = [UIColor(white: 0.58, alpha: 1).cgColor, UIColor(white: 0.36, alpha: 1).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            let config = UIImage.SymbolConfiguration(pointSize: 112, weight: .regular)
            if let gear = UIImage(systemName: "gearshape.fill", withConfiguration: config)?.withTintColor(UIColor(white: 0.93, alpha: 1), renderingMode: .alwaysOriginal) {
                gear.draw(in: CGRect(x: (size.width - gear.size.width) / 2, y: (size.height - gear.size.height) / 2, width: gear.size.width, height: gear.size.height))
            }
        }
    }()
    static var image: Image { Image(uiImage: uiImage) }
}

/// Settings as an app in every interface. It reuses the iPhone-app entry type, which already skips
/// guest-only launch options (JIT, Game Mode, Multitask); launching it opens the Settings app.
final class StrataSettingsAppInfo: StrataPhoneAppInfo {
    override func iconIsDarkIcon(_ isDarkIcon: Bool) -> UIImage! { StrataSettingsIcon.uiImage }
}

@MainActor enum StrataBuiltInSettings {
    static let entryID = UUID(uuidString: "5E771465-5E77-4465-8000-5E7714655E77")!
    static let model: LCAppModel? = {
        let folder = LCPath.docPath.appendingPathComponent("Strata3/LauncherEntries/settings", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let info: [String: Any] = ["CFBundleIdentifier": "com.strata.builtin.settings", "CFBundleDisplayName": "Settings", "CFBundleName": "Settings", "CFBundleShortVersionString": StrataVersion.marketing, "CFBundleExecutable": "Settings"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0).write(to: folder.appendingPathComponent("Info.plist"), options: .atomic)
            let entry = StrataPhoneAppEntry(id: entryID, name: "Settings", target: "", shortcut: false)
            return LCAppModel(appInfo: StrataSettingsAppInfo(entry: entry, path: folder.path))
        } catch { return nil }
    }()
}
