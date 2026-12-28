import SwiftUI
import UniformTypeIdentifiers

/// Sound style picker, plus one importable file per action for the custom style.
struct StrataSoundSettings: View {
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

/// The main switch. Off, Omni is silent; on, navigation sounds and game music follow their own switches.
struct StrataSoundModeToggle: View {
    @AppStorage(StrataAudio.silentKey, store: LCUtils.appGroupUserDefault) private var muted = false
    var body: some View {
        StrataNotedToggle(title: "Always play sound", note: muted ? "Off: Omni is silent" : "On: plays even in silent mode", isOn: Binding(get: { !muted }, set: { muted = !$0; if muted { StrataGameSounds.shared.stop() } }))
            .accessibilityIdentifier("sound.mode")
    }
}

/// A volume of its own. `done` lets it be heard.
private struct StrataVolumeSlider: View {
    let title: String
    var note: String?
    @Binding var value: Double
    let done: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(title); Spacer(minLength: 8); Text("\(Int((value * 100).rounded()))%").foregroundStyle(.secondary).monospacedDigit() }
            Slider(value: $value, in: 0.05...1) { began in if !began { done() } }.accessibilityLabel(title + " volume")
            if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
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
    @AppStorage(StrataMusic.wholeKey, store: LCUtils.appGroupUserDefault) private var whole = true
    @ObservedObject private var apple = StrataAppleMusic.shared
    private var note: String? {
        guard apple.status == .on else { return nil }
        return whole ? "Whole Apple Music songs play at your iPhone’s volume. Move this to use clips instead" : "Apple Music plays 30-second clips at this volume"
    }
    private var value: Binding<Double> {
        Binding(get: { volume }, set: { volume = $0; if apple.status == .on { whole = false }; StrataAudio.shared.setPreviewVolume(Float($0)) })
    }
    var body: some View {
        StrataVolumeSlider(title: "Game music", note: note, value: value) { StrataGameSounds.shared.sample() }
            .onDisappear { StrataGameSounds.shared.stop() }
    }
}
