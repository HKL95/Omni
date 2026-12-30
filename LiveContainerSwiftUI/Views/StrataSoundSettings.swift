import SwiftUI
import UniformTypeIdentifiers

/// Sound style picker, plus one importable file per action for the custom style.
struct StrataSoundSettings: View {
    /// Games open in windows follow the switches too: see LiveContainer/StrataGameSound.m.
    static func tellGames() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("com.strata.sound.changed" as CFString), nil, nil, true)
    }
    @AppStorage(LiveBoardNavigationAudio.styleKey, store: LCUtils.appGroupUserDefault) private var style = LiveBoardNavigationAudio.Style.click.rawValue
    @StateObject private var audio = LiveBoardNavigationAudio()
    @State private var importing: LiveBoardNavigationAudio.Cue?
    @State private var showingImporter = false
    @State private var failure: String?
    @State private var revision = 0

    var body: some View {
        StrataPicker("Sound style", selection: $style, options: LiveBoardNavigationAudio.Style.allCases.map(\.rawValue)) { LiveBoardNavigationAudio.Style(rawValue: $0)?.title ?? $0 }
        .onChange(of: style) { _ in audio.play(.select) }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.audio]) { result in
            guard let cue = importing else { return }
            do { try LiveBoardNavigationAudio.importCustom(try result.get(), for: cue); revision += 1; audio.play(cue) }
            catch { failure = error.localizedDescription }
        }
        .alert("Sound", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
        if style == LiveBoardNavigationAudio.Style.custom.rawValue {
            ForEach(LiveBoardNavigationAudio.Cue.allCases, id: \.rawValue) { cue in
                let imported = revision >= 0 && FileManager.default.fileExists(atPath: LiveBoardNavigationAudio.customURL(cue).path)
                HStack {
                    Button("\(cue.title): \(imported ? "Replace sound" : "Choose sound")") { importing = cue; showingImporter = true }
                    Spacer()
                    if imported {
                        Button { LiveBoardNavigationAudio.removeCustom(cue); revision += 1 } label: { Image(systemName: "trash") }
                            .accessibilityLabel("Remove \(cue.title) sound")
                    }
                }.buttonStyle(StrataFocusStyle(base: BorderlessButtonStyle()))
            }
        }
    }
}

/// The main switch, and whether the iPhone's silent mode counts. Navigation sounds and game music have their own switches below.
struct StrataSoundSwitches: View {
    @AppStorage(StrataAudio.silentKey, store: LCUtils.appGroupUserDefault) private var muted = false
    @AppStorage(StrataAudio.syncKey, store: LCUtils.appGroupUserDefault) private var syncs = false
    var body: some View {
        StrataNotedToggle(title: "All sounds", note: muted ? "Off: Omni is silent" : "On: each sound follows its own switch", isOn: Binding(get: { !muted }, set: { muted = !$0; if muted { StrataGameSounds.shared.stop() }; StrataSoundSettings.tellGames() }))
            .accessibilityIdentifier("sound.mode")
        StrataNotedToggle(title: "Sync with silent mode", note: syncs ? "On: silent when your iPhone is" : "Off: plays even in silent mode", isOn: Binding(get: { syncs }, set: { syncs = $0; if $0 { StrataGameSounds.shared.stop() }; StrataAudio.shared.syncChanged(); StrataSoundSettings.tellGames() }))
            .disabled(muted).opacity(muted ? 0.45 : 1).accessibilityIdentifier("sound.sync")
    }
}

/// A volume of its own. `done` lets it be heard.
private struct StrataVolumeSlider: View {
    let title: String
    @Binding var value: Double
    let done: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(title); Spacer(minLength: 8); Text("\(Int((value * 100).rounded()))%").foregroundStyle(.secondary).monospacedDigit() }
            Slider(value: $value, in: 0.05...1) { began in if !began { done() } }.accessibilityLabel((title + " volume").ui)
        }
    }
}
struct StrataCueVolume: View {
    @AppStorage(StrataAudio.cueVolumeKey, store: LCUtils.appGroupUserDefault) private var volume = 1.0
    @StateObject private var audio = LiveBoardNavigationAudio()
    var body: some View { StrataVolumeSlider(title: "Navigation sounds", value: $volume) { audio.play(.select) } }
}
struct StrataMusicVolume: View {
    @AppStorage(StrataMusic.volumeKey, store: LCUtils.appGroupUserDefault) private var volume = 0.5
    private var value: Binding<Double> { Binding(get: { volume }, set: { volume = $0; StrataAudio.shared.setPreviewVolume(Float($0)) }) }
    var body: some View {
        StrataVolumeSlider(title: "Game music", value: value) { StrataGameSounds.shared.sample() }
            .onDisappear { StrataGameSounds.shared.stop() }
    }
}
