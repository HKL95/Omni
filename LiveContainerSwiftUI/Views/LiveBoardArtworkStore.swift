import SwiftUI
import ImageIO
import AVFoundation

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
    private var mappingCache: [String: String]?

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
    init() { cache.totalCostLimit = 64 * 1024 * 1024; reloadFromDisk(); unifyIcons() }
    func reloadFromDisk() {
        // Coming back to Strata with nothing changed keeps the decoded images, so nothing reloads or flickers.
        let previous = mappingCache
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
    func image(for key: String, kind: Kind) -> UIImage? {
        let id = kind.rawValue + ":" + key
        if let cached = cache.object(forKey: id as NSString) { return cached }
        guard !missing.contains(id), requests[id] == nil else { return nil }
        guard let filename = assigned(key, kind), let url = files.existingURL(filename) else { missing.insert(id); return nil }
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
        let id = kind.rawValue + ":" + key
        if cache.object(forKey: id as NSString) != nil { return true }
        guard !missing.contains(id) else { return false }
        return assigned(key, kind) != nil
    }
    /// The assigned GIF or video for this slot, if it has one.
    func motionURL(for key: String, kind: Kind) -> URL? {
        guard let filename = assigned(key, kind),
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
        var map = mappings
        // One picture for every interface: it replaces whatever each of them had.
        let previousFiles = LiveBoardArtworkFiles.ids(kind: kind.rawValue, key: key).compactMap { map.removeValue(forKey: $0) }
        map[LiveBoardArtworkFiles.sharedID(kind: kind.rawValue, key: key)] = filename; mappingCache = map; defaults.set(map, forKey: "LiveBoardConsoleArtwork")
        removeUnreferenced(previousFiles, mappings: map)
        writeIndex()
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
        var map = mappings
        // One picture for every interface: it replaces whatever each of them had.
        let previousFiles = LiveBoardArtworkFiles.ids(kind: kind.rawValue, key: key).compactMap { map.removeValue(forKey: $0) }
        map[LiveBoardArtworkFiles.sharedID(kind: kind.rawValue, key: key)] = filename; mappingCache = map; defaults.set(map, forKey: "LiveBoardConsoleArtwork")
        removeUnreferenced(previousFiles, mappings: map)
        writeIndex()
        requests[id] = nil; missing.remove(id); cache.setObject(resized, forKey: id as NSString, cost: Int(resized.size.width * resized.size.height * 4)); revision += 1
    }
    func remove(for key: String, kind: Kind) {
        let id = kind.rawValue + ":" + key
        guard assigned(key, kind) != nil else { return }
        var map = mappings
        let removed = LiveBoardArtworkFiles.ids(kind: kind.rawValue, key: key).compactMap { map.removeValue(forKey: $0) }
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
