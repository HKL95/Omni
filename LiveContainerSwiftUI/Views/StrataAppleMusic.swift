import MediaPlayer
import StoreKit
import SwiftUI

/// Plays whole songs with the person's own Apple Music subscription. Off until they turn it on.
/// It uses the iPhone's music player, so there is no account to enter and nothing is stored but the choice.
@MainActor final class StrataAppleMusic: ObservableObject {
    static let shared = StrataAppleMusic()
    static let key = "StrataAppleMusic", homeKey = "StrataMusicHomeSource"
    private static let countryKey = "StrataAppleMusicCountry"
    /// What plays on iOS Home while no game's own music does.
    static let quiet = "quiet", lastGame = "game", mix = "mix"
    static var homeSource: String { LCUtils.appGroupUserDefault.string(forKey: homeKey) ?? quiet }
    enum Status: Equatable { case off, checking, on, denied, unsubscribed, failed }
    struct Playlist: Identifiable, Hashable { let id: UInt64; let name: String; var source: String { "list:\(id):" + name } }
    @Published private(set) var status = Status.off
    private var defaults: UserDefaults { LCUtils.appGroupUserDefault }
    private var made: MPMusicPlayerController?
    private var player: MPMusicPlayerController {
        if let made { return made }
        let new = MPMusicPlayerController.applicationQueuePlayer
        made = new
        return new
    }
    private var token = 0
    private var stopped = Date.distantPast
    /// After the player didn't answer, other music is used for a while instead of waiting each time.
    private var resting = Date.distantPast

    private init() {
        if defaults.bool(forKey: Self.key) { status = MPMediaLibrary.authorizationStatus() == .authorized ? .on : .denied }
    }
    var ready: Bool { status == .on && Date() > resting }
    var country: String? { status == .on ? defaults.string(forKey: Self.countryKey) : nil }
    /// Its own sound makes iOS report "another app is playing".
    var ownSound: Bool { made.map { $0.playbackState == .playing } ?? false || Date().timeIntervalSince(stopped) < 3 }

    // MARK: Turning on
    func turn(_ on: Bool) {
        guard on else { stop(); defaults.set(false, forKey: Self.key); status = .off; return }
        guard status != .checking else { return }
        status = .checking
        Task {
            let allowed = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
                MPMediaLibrary.requestAuthorization { @Sendable result in done.resume(returning: result == .authorized) }
            }
            guard allowed else { status = .denied; return }
            let answer = StrataOnce<Status>()
            let found = await withCheckedContinuation { (done: CheckedContinuation<Status, Never>) in
                answer.begin(done)
                SKCloudServiceController().requestCapabilities { @Sendable capabilities, error in
                    answer.finish(capabilities.contains(.musicCatalogPlayback) ? .on : error == nil ? .unsubscribed : .failed)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 15) { answer.finish(.failed) }
            }
            guard status == .checking else { return }
            status = found
            defaults.set(found == .on, forKey: Self.key)
            guard found == .on else { return }
            resting = .distantPast
            SKCloudServiceController().requestStorefrontCountryCode { @Sendable code, _ in
                guard let code else { return }
                DispatchQueue.main.async { LCUtils.appGroupUserDefault.set(code.uppercased(), forKey: "StrataAppleMusicCountry") }
            }
        }
    }
    func playlists() -> [Playlist] {
        guard status == .on else { return [] }
        let all = MPMediaQuery.playlists().collections ?? []
        return all.compactMap { list in
            guard let list = list as? MPMediaPlaylist, let name = list.name, !name.isEmpty else { return nil }
            return Playlist(id: list.persistentID, name: name)
        }
    }
    static func title(_ source: String) -> String {
        if source == mix { return "Game mix" }
        if source.hasPrefix("list:") { return String(source.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).last ?? "Playlist") }
        return source == lastGame ? "Last played game" : "Nothing"
    }
    /// How long the song playing now is.
    var songLength: Double? { made?.nowPlayingItem.map { $0.playbackDuration }.flatMap { $0 > 5 ? $0 : nil } }
    var songTitle: String? { made?.nowPlayingItem?.title }

    // MARK: Playing
    /// Repeats the first `seconds`, or the whole song. False when it can't be played, so something else can.
    func play(song: String, seconds: Double?) async -> Bool {
        guard ready else { return false }
        player.setQueue(with: [song])
        guard await begin(repeating: .one, shuffle: .off) else { return false }
        if let seconds { again(seconds, token) }
        return true
    }
    private func again(_ seconds: Double, _ mine: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.token == mine, let made = self.made else { return }
            if made.playbackState == .playing { made.currentPlaybackTime = 0 }
            self.again(seconds, mine)
        }
    }
    func play(songs: [String]) async -> Bool {
        guard ready, !songs.isEmpty else { return false }
        player.setQueue(with: songs)
        return await begin(repeating: .all, shuffle: .off)
    }
    func add(songs: [String]) {
        guard status == .on, !songs.isEmpty else { return }
        player.append(MPMusicPlayerStoreQueueDescriptor(storeIDs: songs))
    }
    func play(playlist source: String) async -> Bool {
        let parts = source.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard ready, parts.count == 3, let id = UInt64(parts[1]) else { return false }
        let query = MPMediaQuery.playlists()
        query.addFilterPredicate(MPMediaPropertyPredicate(value: NSNumber(value: id), forProperty: MPMediaPlaylistPropertyPersistentID))
        guard let list = query.collections?.first, list.count > 0 else { return false }
        player.setQueue(with: list)
        return await begin(repeating: .all, shuffle: .songs)
    }
    private func begin(repeating: MPMusicRepeatMode, shuffle: MPMusicShuffleMode) async -> Bool {
        token += 1
        let mine = token, player = player, answer = StrataOnce<Int>()
        player.repeatMode = repeating; player.shuffleMode = shuffle
        // 1 is ready, 0 refused, -1 no answer at all.
        let result = await withCheckedContinuation { (done: CheckedContinuation<Int, Never>) in
            answer.begin(done)
            player.prepareToPlay { @Sendable error in answer.finish(error == nil ? 1 : 0) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { answer.finish(-1) }
        }
        if result == -1 { resting = Date().addingTimeInterval(300) }
        guard mine == token else { return false }
        guard result == 1, !Task.isCancelled else { stop(); return false }
        player.play()
        return true
    }
    func stop() {
        token += 1
        guard let made else { return }
        if made.playbackState == .playing { stopped = Date() }
        made.stop()
    }
}

/// Answers a continuation exactly once, whichever of two callbacks comes first.
final class StrataOnce<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var done: CheckedContinuation<Value, Never>?
    func begin(_ done: CheckedContinuation<Value, Never>) { lock.lock(); self.done = done; lock.unlock() }
    func finish(_ value: Value) {
        lock.lock(); let waiting = done; done = nil; lock.unlock()
        waiting?.resume(returning: value)
    }
}

// MARK: Settings

struct StrataAppleMusicRow: View {
    @ObservedObject private var music = StrataAppleMusic.shared
    private var note: String {
        switch music.status {
        case .off: return "Whole songs, with your subscription"
        case .checking: return "Checking…"
        case .on: return "Connected"
        case .denied: return "Not allowed. Turn on Media & Apple Music for Omni in iPhone Settings"
        case .unsubscribed: return "No active subscription on this iPhone"
        case .failed: return "Apple Music didn’t answer. Try again"
        }
    }
    var body: some View {
        StrataNotedToggle(title: "Apple Music", note: note, isOn: Binding(get: { music.status == .on || music.status == .checking }, set: { music.turn($0) }))
    }
}

/// What iOS Home plays, where no game is selected.
struct StrataHomeMusicPicker: View {
    @AppStorage(StrataAppleMusic.homeKey, store: LCUtils.appGroupUserDefault) private var source = StrataAppleMusic.quiet
    @ObservedObject private var music = StrataAppleMusic.shared
    @State private var lists: [StrataAppleMusic.Playlist] = []
    var body: some View {
        Form {
            Section {
                row(StrataAppleMusic.quiet, "Only a held icon’s music")
                row(StrataAppleMusic.lastGame, "Its own music")
                if music.status == .on { row(StrataAppleMusic.mix, "Songs of the games you play most recently") }
            }
            if !lists.isEmpty { Section("Your playlists") { ForEach(lists) { list in row(list.source, nil) } } }
        }.navigationTitle("On iOS Home").navigationBarTitleDisplayMode(.inline)
            .onAppear { lists = StrataAppleMusic.shared.playlists() }
    }
    private func row(_ value: String, _ note: String?) -> some View {
        Button { source = value } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(StrataAppleMusic.title(value)).foregroundStyle(.primary).lineLimit(1)
                    if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 8)
                if source == value { Image(systemName: "checkmark").foregroundStyle(.blue) }
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain)
    }
}
