import AVFoundation
import SwiftUI

/// Plays Strata's clicks and game music as ordinary media. System sounds, used before, are muted by silent
/// mode, follow the ringer volume, and only ever come from the iPhone's own speaker.
final class StrataAudio: @unchecked Sendable {
    static let shared = StrataAudio()
    /// The main switch, "All sounds". True means off: Omni is silent. The name is from when it followed silent mode instead.
    static let silentKey = "StrataSoundsRespectSilent"
    /// Silent while the iPhone is in silent mode.
    static let syncKey = "StrataSoundSyncsSilent"
    static var syncs: Bool { LCUtils.appGroupUserDefault.bool(forKey: syncKey) }
    static let cueVolumeKey = "StrataSoundVolume"
    static var muted: Bool { LCUtils.appGroupUserDefault.bool(forKey: silentKey) }
    private static var cueVolume: Float { Float(LCUtils.appGroupUserDefault.object(forKey: cueVolumeKey) as? Double ?? 1) }
    /// Starting playback can take a few milliseconds, so it never happens on the main thread.
    private let queue = DispatchQueue(label: "strata.audio", qos: .userInteractive)
    private var cues: [String: AVAudioPlayer] = [:]
    private var preview: AVAudioPlayer?
    /// Still audible while it fades out.
    private var fading: AVAudioPlayer?
    private var previewToken = 0
    /// Game music's own volume, which can change while it plays.
    private var level: Float = 0.5
    private var dipped = false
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
        // iOS itself silences the ambient category in silent mode, also while something plays. Apps can't read the switch.
        let wanted: AVAudioSession.Category = Self.syncs ? .ambient : .playback
        guard !ready || session.category != wanted else { return }
        do {
            try session.setCategory(wanted, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            ready = true
        } catch { NSLog("[Strata] sound session: %@", error.localizedDescription) }
    }
    func cue(_ id: String, load: @escaping () -> URL?) {
        guard !Self.muted else { return }
        queue.async { [self] in
            activate()
            if cues[id] == nil, let url = load() { cues[id] = try? AVAudioPlayer(contentsOf: url); cues[id]?.prepareToPlay() }
            guard let player = cues[id] else { return }
            player.currentTime = 0; player.volume = Self.cueVolume
            if !player.play() { ready = false; activate(); player.play() }
        }
    }
    /// After the switch for silent mode was changed, also for what plays now.
    func syncChanged() { queue.async { self.activate() } }
    func forget(_ id: String) { queue.async { self.cues[id] = nil } }

    /// Repeats `seconds` from `start` until something else plays, fading in and out each time. `from` is where to go on the first time.
    func playPreview(_ url: URL, volume: Float = 0.6, start: Double = 0, seconds: Double, from: Double? = nil, blend: Bool = false) {
        guard !Self.muted else { return }
        queue.async { [self] in
            previewToken += 1
            let token = previewToken
            level = volume; dipped = false
            activate()
            // The track before gives way softly.
            fading?.stop(); fading = nil; fade(blend ? Self.blend : 0.8)
            guard let player = try? AVAudioPlayer(contentsOf: url) else { return }
            preview = player
            player.volume = 0
            // Too short to fade: it repeats by itself.
            let fades = seconds >= 6
            player.numberOfLoops = fades ? 0 : -1
            player.currentTime = from ?? start
            guard player.play() else { ready = false; return }
            player.setVolume(volume, fadeDuration: blend ? Self.blend : Self.fadeIn)
            if fades { again(player, start, seconds, token, first: from.map { start + seconds - $0 }) }
        }
    }
    /// Heard at once in the music that plays now.
    func setPreviewVolume(_ volume: Float) {
        queue.async { [self] in level = volume; if !dipped { preview?.setVolume(volume, fadeDuration: 0.05) } }
    }
    private static let fadeIn = 1.4, fadeOut = 1.8
    /// How long one song gives way to the next. Longer than `fadeOut`, so it begins before the end of the part.
    static let blend = 3.0
    /// Fades out near the end of the part, then starts it over.
    private func again(_ player: AVAudioPlayer, _ start: Double, _ part: Double, _ token: Int, first: Double? = nil) {
        queue.asyncAfter(deadline: .now() + (first ?? part) - Self.fadeOut - 0.1) { [self] in
            guard previewToken == token, preview === player else { return }
            dipped = true; player.setVolume(0, fadeDuration: Self.fadeOut)
            queue.asyncAfter(deadline: .now() + Self.fadeOut + 0.1) { [self] in
                guard previewToken == token, preview === player else { return }
                player.currentTime = start
                if !player.isPlaying { player.play() }
                dipped = false; player.setVolume(level, fadeDuration: Self.fadeIn)
                again(player, start, part, token)
            }
        }
    }
    /// Also cuts short a track that was already fading, so one game's music never runs into the next.
    func stopPreview(fade time: Double = 0.5) { queue.async { self.previewToken += 1; self.fading?.stop(); self.fading = nil; self.fade(time) } }
    private func fade(_ time: Double) {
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
    @State private var id = UUID()
    func body(content: Content) -> some View {
        content
            .onAppear { update(Spot(key: key, active: active)) }
            // The next interface can appear before this one is gone, so only its own music is stopped.
            .onDisappear { StrataGameSounds.shared.leave(id) }
            // The closure keeps the view it was made with, so `key` in here would still be the previous game's.
            .onChange(of: Spot(key: key, active: active)) { update($0) }
            .onReceive(NotificationCenter.default.publisher(for: LiveBoardControllerInput.pauseNotification)) { _ in StrataGameSounds.shared.stop() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in StrataGameSounds.shared.stop() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in StrataGameSounds.shared.stop() }
            .onReceive(NotificationCenter.default.publisher(for: LiveBoardControllerInput.resumeNotification)) { _ in StrataGameSounds.shared.resume() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in StrataGameSounds.shared.resume() }
    }
    private struct Spot: Equatable { let key: String?; let active: Bool }
    private func update(_ spot: Spot) { if spot.active, let key = spot.key { StrataMorePictures.showing(key) }; if spot.active { StrataGameSounds.shared.highlight(spot.key, by: id) } else { StrataGameSounds.shared.leave(id) } }
}
