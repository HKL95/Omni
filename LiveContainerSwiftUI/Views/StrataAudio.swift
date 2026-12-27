import AVFoundation
import SwiftUI

/// Plays Strata's clicks and game music as ordinary media. System sounds, used before, are muted by silent
/// mode, follow the ringer volume, and only ever come from the iPhone's own speaker.
final class StrataAudio: @unchecked Sendable {
    static let shared = StrataAudio()
    static let silentKey = "StrataSoundsRespectSilent"
    /// Starting playback can take a few milliseconds, so it never happens on the main thread.
    private let queue = DispatchQueue(label: "strata.audio", qos: .userInteractive)
    private var cues: [String: AVAudioPlayer] = [:]
    private var preview: AVAudioPlayer?
    /// Still audible while it fades out.
    private var fading: AVAudioPlayer?
    private var previewToken = 0
    private var ready = false

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] _ in
            self?.queue.async { self?.ready = false }
        }
        center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: nil) { [weak self] _ in
            self?.queue.async { self?.ready = false; self?.cues = [:]; self?.preview = nil }
        }
    }
    /// Always mixes, so music and Bluetooth speakers are left alone. Turned on once and never switched off again.
    private func activate() {
        let session = AVAudioSession.sharedInstance()
        let respectSilent = LCUtils.appGroupUserDefault.bool(forKey: Self.silentKey)
        let category: AVAudioSession.Category = respectSilent ? .ambient : .playback
        guard !ready || session.category != category else { return }
        do {
            try session.setCategory(category, mode: .default, options: respectSilent ? [] : [.mixWithOthers])
            try session.setActive(true)
            ready = true
        } catch { NSLog("[Strata] sound session: %@", error.localizedDescription) }
    }
    func cue(_ id: String, load: @escaping () -> URL?) {
        queue.async { [self] in
            activate()
            if cues[id] == nil, let url = load() { cues[id] = try? AVAudioPlayer(contentsOf: url); cues[id]?.prepareToPlay() }
            guard let player = cues[id] else { return }
            player.currentTime = 0
            if !player.play() { ready = false; activate(); player.play() }
        }
    }
    func forget(_ id: String) { queue.async { self.cues[id] = nil } }

    /// `seconds` nil plays the whole track and repeats it.
    func playPreview(_ url: URL, volume: Float = 0.6, seconds: Double? = 30) {
        queue.async { [self] in
            previewToken += 1
            let token = previewToken
            activate()
            preview?.stop(); fading?.stop(); fading = nil
            guard let player = try? AVAudioPlayer(contentsOf: url) else { return }
            preview = player
            player.volume = 0
            player.numberOfLoops = seconds == nil ? -1 : 0
            guard player.play() else { ready = false; return }
            player.setVolume(volume, fadeDuration: 0.9)
            guard let seconds else { return }
            queue.asyncAfter(deadline: .now() + seconds) { if self.previewToken == token { self.fade(1.5) } }
        }
    }
    /// Also cuts short a track that was already fading, so one game's music never runs into the next.
    func stopPreview() { queue.async { self.previewToken += 1; self.fading?.stop(); self.fading = nil; self.fade() } }
    private func fade(_ time: Double = 0.2) {
        guard let player = preview else { return }
        preview = nil; fading = player
        player.setVolume(0, fadeDuration: time)
        queue.asyncAfter(deadline: .now() + time + 0.05) { player.stop(); if self.fading === player { self.fading = nil } }
    }
}

extension View {
    /// Plays the highlighted game's sound while `active`.
    func strataGamePreview(_ key: String?, active: Bool) -> some View { modifier(StrataGamePreview(key: key, active: active)) }
}
private struct StrataGamePreview: ViewModifier {
    let key: String?
    let active: Bool
    func body(content: Content) -> some View {
        content
            .onAppear { update(active) }
            .onDisappear { StrataGameSounds.shared.stop() }
            .onChange(of: key) { _ in update(active) }
            .onChange(of: active) { update($0) }
            .onReceive(NotificationCenter.default.publisher(for: LiveBoardControllerInput.pauseNotification)) { _ in StrataGameSounds.shared.stop() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in StrataGameSounds.shared.stop() }
    }
    private func update(_ active: Bool) { if active { StrataGameSounds.shared.highlight(key) } else { StrataGameSounds.shared.stop() } }
}
