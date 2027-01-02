import SwiftUI
import ImageIO
import AVFoundation

/// Which of several pictures a game shows now. Shared, because every interface has its own store.
@MainActor enum StrataMorePictures {
    private static let key = "StrataMorePictures"
    /// "background:<game>" and "backgroundPortrait:<game>", each chosen on its own.
    private static var on = Set(LCUtils.appGroupUserDefault.stringArray(forKey: key) ?? [])
    private static var picks: [String: String] = [:]
    private static var before: [String: String] = [:]
    private static var current: String?
    static func shuffles(_ kind: LiveBoardArtworkStore.Kind, _ game: String) -> Bool { !on.isEmpty && on.contains(kind.rawValue + ":" + game) }
    static func set(_ value: Bool, _ kind: LiveBoardArtworkStore.Kind, _ game: String) {
        if value { on.insert(kind.rawValue + ":" + game) } else { on.remove(kind.rawValue + ":" + game) }
        LCUtils.appGroupUserDefault.set(on.sorted(), forKey: key)
    }
    static func pick(_ files: [String], _ kind: LiveBoardArtworkStore.Kind, _ game: String) -> String? {
        let id = kind.rawValue + ":" + game
        if let now = picks[id], files.contains(now) { return now }
        let next = files.filter { $0 != before[id] }.randomElement() ?? files.first
        picks[id] = next
        return next
    }
    /// The game that was left gets another picture for its next visit, so nothing changes while it is looked at.
    static func showing(_ game: String) {
        if let last = current, last != game { forget(last) }
        current = game
    }
    private static func forget(_ game: String) {
        for kind in [LiveBoardArtworkStore.Kind.background, .tall] { if let old = picks.removeValue(forKey: kind.rawValue + ":" + game) { before[kind.rawValue + ":" + game] = old } }
    }
    /// A picture that was just added is seen first.
    static func prefer(_ file: String, _ kind: LiveBoardArtworkStore.Kind, _ game: String) { picks[kind.rawValue + ":" + game] = file }
    /// Each opening of Omni starts with other pictures.
    private(set) static var round = 0
    private static let watch: Void = {
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolatedCompat { before.merge(picks) { $1 }; picks = [:]; round += 1 }
        }
    }()
    static func start() { _ = watch }
}

/// User-owned artwork stays outside executable guest bundles.
@MainActor final class LiveBoardArtworkStore: ObservableObject {
    enum Kind: String {
        case cover, portrait, background
        /// The background for an upright screen.
        case tall = "backgroundPortrait"
    }
    /// Whether the interface showing this artwork is upright; decides which background it gets.
    @Published var tall = false
    @Published private(set) var revision = 0
    private let defaults = LCUtils.appGroupUserDefault
    private let cache = NSCache<NSString, UIImage>()
    private var requests: [String: UUID] = [:]
    private var missing = Set<String>()
    private var mappingCache: [String: String]? { didSet { pools = [:] } }
    private var pools: [String: [(id: String, file: String)]] = [:]
    /// Set while a picture is only cropped again: it takes the old one's place instead of joining it.
    var replacesNext = false

    private var mappings: [String: String] {
        if let mappingCache { return mappingCache }
        let value = defaults.dictionary(forKey: "LiveBoardConsoleArtwork") as? [String: String] ?? [:]
        mappingCache = value; return value
    }
    private var files: LiveBoardArtworkFiles {
        LiveBoardArtworkFiles(
            directory: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Artwork", isDirectory: true),
            legacyDirectory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LiveBoard/Artwork", isDirectory: true))
    }
    private var round = 0
    static let filled = Notification.Name("StrataArtworkFilled")
    private var watching: NSObjectProtocol?
    init() {
        StrataMorePictures.start(); cache.totalCostLimit = 64 * 1024 * 1024; reloadFromDisk(); unifyIcons()
        // Pictures fetched on the Game Artwork page show on the screens behind it.
        watching = NotificationCenter.default.addObserver(forName: Self.filled, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.reloadFromDisk() } }
    }
    deinit { if let watching { NotificationCenter.default.removeObserver(watching) } }
    func reloadFromDisk() {
        // Coming back to Strata with nothing changed keeps the decoded images, so nothing reloads or flickers.
        let previous = mappingCache
        if round != StrataMorePictures.round { round = StrataMorePictures.round; revision += 1 }
        mappingCache = nil
        if let loadedAt, let previous, previous == mappings, loadedAt == folderDate { return }
        if let migrated = try? files.migrate(mappings) {
            defaults.set(migrated, forKey: "LiveBoardConsoleArtwork"); mappingCache = migrated
        }
        writeIndex()
        cache.removeAllObjects(); requests.removeAll(); missing.removeAll(); revision += 1
        loadedAt = folderDate
    }
    private var loadedAt: Date?
    private var folderDate: Date? { (try? FileManager.default.attributesOfItem(atPath: files.directory.path))?[.modificationDate] as? Date }
    private func writeIndex() {
        guard let data = try? JSONSerialization.data(withJSONObject: mappings, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: files.directory.appendingPathComponent("Artwork Index.json"), options: .atomic)
    }
    private func removeUnreferenced(_ filenames: [String], mappings: [String: String]) {
        let retained = Set(mappings.values)
        for filename in Set(filenames) where !retained.contains(filename) {
            if let url = files.existingURL(filename) { try? FileManager.default.removeItem(at: url) }
        }
    }
    private func assigned(_ key: String, _ kind: Kind) -> String? { LiveBoardArtworkFiles.assigned(mappings, kind: kind.rawValue, key: key) }
    /// The pictures besides the main one.
    func more(_ key: String, _ kind: Kind) -> [(id: String, file: String)] {
        let id = kind.rawValue + ":" + key
        if let known = pools[id] { return known }
        let map = mappings, all = LiveBoardArtworkFiles.more(map, kind: kind.rawValue, key: key)
        pools[id] = all; return all
    }
    /// The file to show: the main one, or the one that is up while they are shuffled.
    private func shown(_ key: String, _ kind: Kind) -> String? {
        guard let main = assigned(key, kind) else { return nil }
        guard StrataMorePictures.shuffles(kind, key) else { return main }
        let others = more(key, kind)
        return others.isEmpty ? main : StrataMorePictures.pick([main] + others.map { $0.file }, kind, key) ?? main
    }
    private func cacheID(_ key: String, _ kind: Kind, _ file: String?) -> String {
        let id = kind.rawValue + ":" + key
        guard let file, file != assigned(key, kind) else { return id }
        return id + "|" + file
    }
    func shuffle(_ on: Bool, _ key: String, _ kind: Kind) { StrataMorePictures.set(on, kind, key); revision += 1 }
    /// Every picture of this kind, the main one first.
    func pictures(_ key: String, _ kind: Kind) -> [String] { (assigned(key, kind).map { [$0] } ?? []) + more(key, kind).map { $0.file } }
    func picture(_ file: String, _ key: String, _ kind: Kind) -> UIImage? { load(key, kind, file) }
    /// Takes one away. Another becomes the main one when that was it.
    func removePicture(_ file: String, _ key: String, _ kind: Kind) {
        var map = mappings
        let others = more(key, kind)
        if let one = others.first(where: { $0.file == file }) { map[one.id] = nil }
        else if assigned(key, kind) == file {
            guard let next = others.first else { remove(for: key, kind: kind); return }
            for id in LiveBoardArtworkFiles.ids(kind: kind.rawValue, key: key) { map[id] = nil }
            map[next.id] = nil; map[LiveBoardArtworkFiles.sharedID(kind: kind.rawValue, key: key)] = next.file
        } else { return }
        mappingCache = map; defaults.set(map, forKey: "LiveBoardConsoleArtwork")
        removeUnreferenced([file], mappings: map); writeIndex()
        cache.removeAllObjects(); requests.removeAll(); missing.removeAll(); revision += 1
    }
    /// Replaces the main picture, or keeps it beside the new one while they are shuffled.
    private func replace(_ key: String, _ kind: Kind, with filename: String) {
        var map = mappings
        let old = LiveBoardArtworkFiles.assigned(map, kind: kind.rawValue, key: key)
        // One picture for every interface: it replaces whatever each of them had.
        let previous = LiveBoardArtworkFiles.ids(kind: kind.rawValue, key: key).compactMap { map.removeValue(forKey: $0) }
        if let old, !replacesNext, StrataMorePictures.shuffles(kind, key) { map[LiveBoardArtworkFiles.moreID(kind: kind.rawValue, key: key)] = old }
        map[LiveBoardArtworkFiles.sharedID(kind: kind.rawValue, key: key)] = filename
        StrataMorePictures.prefer(filename, kind, key)
        mappingCache = map; defaults.set(map, forKey: "LiveBoardConsoleArtwork")
        removeUnreferenced(previous, mappings: map)
        writeIndex()
    }
    /// The game icon's GIF or video, if it has one. The still icon lives in `LiveBoardAppCustomization`.
    func iconMotion(for key: String) -> URL? { motionURL(for: key, kind: assigned(key, .cover) == nil ? .portrait : .cover) }
    func saveIcon(_ image: UIImage, for key: String) throws {
        try LiveBoardAppCustomization.shared.saveIcon(image, key: key)
        remove(for: key, kind: .cover); remove(for: key, kind: .portrait)
    }
    func saveIconMotion(_ url: URL, still: UIImage, for key: String) throws {
        try saveMotion(url, for: key, kind: .cover)
        remove(for: key, kind: .portrait)
        try LiveBoardAppCustomization.shared.saveIcon(still, key: key)
    }
    /// Earlier versions had a landscape and a portrait icon besides the app icon. Each game keeps one: what its tile showed.
    private static var unifying = false
    private func unifyIcons() {
        let done = "StrataOneGameIcon"
        guard !Self.unifying, !defaults.bool(forKey: done) else { return }
        Self.unifying = true
        var jobs: [(key: String, url: URL)] = []
        for (key, kind) in LiveBoardArtworkFiles.oldIcons(mappings) {
            if let name = LiveBoardArtworkFiles.assigned(mappings, kind: kind, key: key), let url = files.existingURL(name) { jobs.append((key: key, url: url)) }
        }
        let defaults = defaults
        Task {
            for job in jobs {
                let image = await Task.detached(priority: .userInitiated) { Self.decode(job.url, maximum: 1200) }.value
                if let image { try? LiveBoardAppCustomization.shared.saveIcon(image, key: job.key, keepsPrevious: true) }
            }
            defaults.set(true, forKey: done)
        }
    }
    /// Portrait and landscape are separate: neither ever stands in for the other.
    private func backdropKind(_ key: String) -> Kind { tall ? .tall : .background }
    func backdrop(for key: String) -> UIImage? { image(for: key, kind: backdropKind(key)) }
    func backdropMotion(for key: String) -> URL? { motionURL(for: key, kind: backdropKind(key)) }
    func hasBackdrop(for key: String) -> Bool { hasArtwork(for: key, kind: backdropKind(key)) }
    /// The saved file itself, for adjusting it later.
    func fileURL(for key: String, kind: Kind) -> URL? { assigned(key, kind).flatMap(files.existingURL) }
    func image(for key: String, kind: Kind) -> UIImage? { load(key, kind, shown(key, kind)) }
    private func load(_ key: String, _ kind: Kind, _ file: String?) -> UIImage? {
        let id = cacheID(key, kind, file)
        if let cached = cache.object(forKey: id as NSString) { return cached }
        guard !missing.contains(id), requests[id] == nil else { return nil }
        guard let filename = file, let url = files.existingURL(filename) else { missing.insert(id); return nil }
        let token = UUID(); requests[id] = token
        let maximum = kind == .background || kind == .tall ? 1600 : 640
        Task { [weak self] in
            let image = await Task.detached(priority: .userInitiated) { Self.decode(url, maximum: maximum) }.value
            guard let self, self.requests[id] == token else { return }
            self.requests[id] = nil
            if let image { self.cache.setObject(image, forKey: id as NSString, cost: Int(image.size.width * image.size.height * 4)) }
            else { self.missing.insert(id) }
            self.publishSoon()
        }
        return nil
    }

    nonisolated private static func decode(_ url: URL, maximum: Int) -> UIImage? {
        if LiveBoardArtworkFiles.videoExtensions.contains(url.pathExtension.lowercased()) {
            // Still frame shown while the video is not playing.
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maximum, height: maximum)
            return (try? generator.copyCGImage(at: .zero, actualTime: nil)).map { UIImage(cgImage: $0) }
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: maximum] as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Neighbouring covers finish decoding together; redraw once for all of them.
    private var publishing = false
    private func publishSoon() {
        guard !publishing else { return }
        publishing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in self?.publishing = false; self?.revision += 1 }
    }

    /// True when user artwork is assigned (and not known to be unreadable), even if it is still decoding.
    /// Lets the backdrop keep the outgoing image instead of flashing the icon-derived fallback.
    func hasArtwork(for key: String, kind: Kind) -> Bool {
        let file = shown(key, kind), id = cacheID(key, kind, file)
        if cache.object(forKey: id as NSString) != nil { return true }
        guard !missing.contains(id) else { return false }
        return file != nil
    }
    /// The assigned GIF or video for this slot, if it has one.
    func motionURL(for key: String, kind: Kind) -> URL? {
        guard let filename = shown(key, kind),
              LiveBoardArtworkFiles.motionExtensions.contains((filename as NSString).pathExtension.lowercased()) else { return nil }
        return files.existingURL(filename)
    }
    /// Copies a GIF or short video unchanged so it keeps its animation.
    func saveMotion(_ source: URL, for key: String, kind: Kind) throws {
        let ext = source.pathExtension.lowercased()
        guard LiveBoardArtworkFiles.motionExtensions.contains(ext) else { throw CocoaError(.fileReadUnsupportedScheme) }
        let size = (try source.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
        guard size <= 100 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
        try files.prepare()
        let id = kind.rawValue + ":" + key
        guard let folder = LiveBoardArtworkFiles.folder(mode: "shared", kind: kind.rawValue) else { throw CocoaError(.fileWriteInvalidFileName) }
        let filename = folder + "/" + LiveBoardArtworkFiles.filename(key: key, ext: ext)
        guard let url = files.visibleURL(filename) else { throw CocoaError(.fileWriteInvalidFileName) }
        try FileManager.default.copyItem(at: source, to: url)
        replace(key, kind, with: filename)
        requests[id] = nil; missing.remove(id); cache.removeObject(forKey: id as NSString); revision += 1
    }

    func save(_ image: UIImage, for key: String, kind: Kind) throws {
        let factor = min(1, 2400 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * factor, height: image.size.height * factor)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = resized.jpegData(compressionQuality: 0.9) else { throw CocoaError(.fileWriteUnknown) }
        try files.prepare()
        let id = kind.rawValue + ":" + key
        guard let folder = LiveBoardArtworkFiles.folder(mode: "shared", kind: kind.rawValue) else { throw CocoaError(.fileWriteInvalidFileName) }
        let filename = folder + "/" + LiveBoardArtworkFiles.filename(key: key)
        guard let url = files.visibleURL(filename) else { throw CocoaError(.fileWriteInvalidFileName) }
        try data.write(to: url, options: .atomic)
        replace(key, kind, with: filename)
        requests[id] = nil; missing.remove(id); cache.setObject(resized, forKey: id as NSString, cost: Int(resized.size.width * resized.size.height * 4)); revision += 1
    }
    func remove(for key: String, kind: Kind) {
        let id = kind.rawValue + ":" + key
        guard assigned(key, kind) != nil else { return }
        var map = mappings
        let others = LiveBoardArtworkFiles.more(map, kind: kind.rawValue, key: key).map { $0.id }
        let removed = (LiveBoardArtworkFiles.ids(kind: kind.rawValue, key: key) + others).compactMap { map.removeValue(forKey: $0) }
        StrataMorePictures.set(false, kind, key)
        mappingCache = map
        defaults.set(map, forKey: "LiveBoardConsoleArtwork")
        removeUnreferenced(removed, mappings: map)
        writeIndex()
        requests[id] = nil; missing.remove(id); cache.removeObject(forKey: id as NSString); revision += 1
    }
}

extension View {
    /// Tells the artwork whether this interface is upright, for its portrait or landscape backgrounds.
    func strataArtworkOrientation(_ artwork: LiveBoardArtworkStore) -> some View {
        background(GeometryReader { geo in
            let tall = geo.size.height > geo.size.width
            Color.clear.onAppear { if artwork.tall != tall { artwork.tall = tall } }
                .onChange(of: tall) { artwork.tall = $0 }
        }.ignoresSafeArea())
    }
}
