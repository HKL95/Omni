import SwiftUI

enum LiveBoardMode: String, CaseIterable, Identifiable {
    case ios, cinematic, bigPicture, switchboard, shelf, arcade, coverFlow, wheel, theater, orbit, deck, bookshelf, cartridge, journey, mine
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ios: return "iOS Home"
        case .cinematic: return "Cinematic"
        case .bigPicture: return "Big Picture"
        case .switchboard: return "Switchboard"
        case .shelf: return "Shelf"
        case .arcade: return "Arcade"
        case .coverFlow: return "Cover Flow"
        case .wheel: return "Wheel"
        case .theater: return "Theater"
        case .orbit: return "Orbit"
        case .deck: return "Card Deck"
        case .bookshelf: return "Bookshelf"
        case .cartridge: return "Cartridge"
        case .journey: return "Journey"
        case .mine: return "My Interface"
        }
    }
    var symbol: String {
        switch self {
        case .ios: return "square.grid.3x3.fill"
        case .cinematic: return "rectangle.stack.fill"
        case .bigPicture: return "gamecontroller.fill"
        case .switchboard: return "rectangle.split.3x1.fill"
        case .shelf: return "square.grid.3x2.fill"
        case .arcade: return "app.badge.fill"
        case .coverFlow: return "square.stack.3d.forward.dottedline.fill"
        case .wheel: return "circle.dashed"
        case .theater: return "film.stack"
        case .orbit: return "circle.hexagonpath"
        case .deck: return "rectangle.stack.badge.play.fill"
        case .bookshelf: return "books.vertical.fill"
        case .cartridge: return "memorychip.fill"
        case .journey: return "point.topleft.down.curvedto.point.bottomright.up"
        case .mine: return "wand.and.stars"
        }
    }
}

// The existing list stays mounted to retain install, deep-link and JIT delegates.
struct LiveBoardRootView: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @AppStorage("LiveBoardMode", store: LCUtils.appGroupUserDefault) private var mode = "ios"
    @State private var interfacePresented = false
    @State private var settingsPresented = false
    @State private var customizeNext = false
    @State private var destinationPresented = false
    @State private var settingsStart: String?
    @State private var memoryNotice = false

    var body: some View {
        LCAppListView(openInterface: { interfacePresented = true })
        .modifier(StrataThemeTint())
        .onAppear { if mode == "dashboard" || mode == "spotlight" { mode = "cinematic" }; StrataMemoryOverlay.shared.apply(); StrataPlaytime.shared.reload() }
        .task { while sharedModel.registryLoading { try? await Task.sleep(nanoseconds: 300_000_000) }; StrataSaves.shared.start(); StrataBackup.shared.start() }
        .task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !settingsPresented, !interfacePresented, !destinationPresented, UIApplication.shared.applicationState == .active, StrataMemoryNotice.due() else { return }
            memoryNotice = true
        }
        .alert("Extra memory is off", isPresented: $memoryNotice) {
            Button("Fix") { NotificationCenter.default.post(name: .strataOpenSettings, object: "memory") }
            Button("Not now", role: .cancel) {}
        } message: { Text("Large games may close by themselves. You can turn it on later in Settings › Memory & Signing.") }
        .modifier(StrataUpdatePrompt())
        .onReceive(NotificationCenter.default.publisher(for: StrataUpdate.clearNotification)) { _ in
            settingsPresented = false; interfacePresented = false; destinationPresented = false
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $interfacePresented, onDismiss: { NotificationCenter.default.post(name: LiveBoardControllerInput.resumeNotification, object: nil) }) {
            StrataInterfaceChooser(apps: Array(sharedModel.apps.prefix(12)), close: { interfacePresented = false })
                .preferredColorScheme(.dark).strataControllerPanel()
        }
        .sheet(isPresented: $destinationPresented, onDismiss: { sharedModel.selectedTab = .apps; NotificationCenter.default.post(name: LiveBoardControllerInput.resumeNotification, object: nil) }) {
            VStack(spacing: 0) {
                HStack { Spacer(); Button("Done") { destinationPresented = false }.padding() }
                switch sharedModel.selectedTab {
                case .sources: LCSourcesView()
                case .tweaks: LCTweaksView()
                case .settings: LCSettingsView()
                case .apps: EmptyView()
                }
            }.strataControllerPanel(dismiss: { destinationPresented = false })
        }
        .onReceive(NotificationCenter.default.publisher(for: .strataOpenSettings)) { note in
            settingsStart = note.object as? String
            NotificationCenter.default.post(name: LiveBoardControllerInput.pauseNotification, object: nil)
            if interfacePresented { interfacePresented = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { settingsPresented = true } } else { settingsPresented = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .strataOpenInterface)) { _ in
            NotificationCenter.default.post(name: LiveBoardControllerInput.pauseNotification, object: nil)
            interfacePresented = true
        }
        .fullScreenCover(isPresented: $settingsPresented, onDismiss: {
            settingsStart = nil
            NotificationCenter.default.post(name: LiveBoardControllerInput.resumeNotification, object: nil)
            guard customizeNext else { return }
            customizeNext = false
            // The interface underneath needs a moment to be on screen again.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NotificationCenter.default.post(name: .strataOpenCustomize, object: nil) }
        }) {
            StrataSettingsApp(start: $settingsStart, openCustomize: { customizeNext = true; settingsPresented = false }, close: { settingsPresented = false })
                .environmentObject(sharedModel)
                .strataControllerPanel(dismiss: { settingsPresented = false })
        }
        // No game is on show behind these, so its music waits.
        .onChange(of: interfacePresented) { StrataGameSounds.shared.hush("interface", $0) }
        .onChange(of: settingsPresented) { StrataGameSounds.shared.hush("settings", $0) }
        .onChange(of: destinationPresented) { StrataGameSounds.shared.hush("tabs", $0) }
        .onChange(of: sharedModel.selectedTab) { tab in
            if tab != .apps { NotificationCenter.default.post(name: LiveBoardControllerInput.pauseNotification, object: nil) }
            if tab == .apps {
                destinationPresented = false
            } else {
                destinationPresented = true
            }
        }
    }

}
