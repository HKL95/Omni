import SwiftUI
import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// A picture, GIF or video the user picked, from the web, a link or Photos.
struct StrataFoundPicture: Identifiable, Hashable {
    let id: String
    let full: URL
    var thumbnail: URL? = nil
    var badge: String? = nil
    /// The original's size, when the page says it.
    var size: CGSize? = nil
    /// Already loaded, from Photos.
    var image: UIImage? = nil
    /// The part chosen last time.
    var crop: StrataCrop? = nil
    static func file(_ url: URL) -> Self { Self(id: url.path, full: url) }
    static func photo(_ image: UIImage) -> Self { Self(id: UUID().uuidString, full: URL(fileURLWithPath: "/"), image: image) }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Shows what was picked, lets the user frame it for landscape or portrait, and saves it.
struct StrataPictureUse: View {
    let app: LCAppModel
    /// Where it goes; nil starts with the one that suits the picture's shape.
    let slot: StrataArtSlot?
    let picture: StrataFoundPicture
    let referer: URL?
    let artwork: LiveBoardArtworkStore
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: StrataArtSlot?
    @State private var still: UIImage?
    /// A GIF or video file, kept as it is so it stays animated.
    @State private var motion: URL?
    @State private var crop = StrataCrop()
    @State private var saved = Set<StrataArtSlot>()
    @State private var saving = false
    @State private var note: String?
    private var target: StrataArtSlot { chosen ?? slot ?? .background }
    private var ratio: CGFloat { target.screenRatio }

    var body: some View {
        NavigationView {
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 14) {
                        if let still {
                            slotChips
                            frame(still, in: geo.size)
                            Text("Drag the frame to the part you want · pinch to resize it").font(.caption).foregroundStyle(.secondary)
                            controls(still)
                        } else if note == nil { ProgressView("Downloading…").padding(60) }
                        if let note { Text(note).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    }.padding(16).frame(maxWidth: .infinity)
                }
            }
            .background(Color(white: 0.07).ignoresSafeArea())
            .navigationTitle("Fit picture").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(saved.isEmpty ? "Cancel" : "Done") { dismiss() }.disabled(saving) } }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(still != nil)
        .strataControllerPanel()
        .task { await load() }
        .onDisappear { if let motion { try? FileManager.default.removeItem(at: motion) } }
    }

    // MARK: Parts
    private var slotChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(StrataArtSlot.allCases) { item in
                    Button { chosen = item; crop = StrataCrop(); note = nil } label: { chip(item) }.buttonStyle(.strataPlain).disabled(saving)
                }
            }.padding(.horizontal, 16)
        }.padding(.horizontal, -16)
    }
    private func chip(_ item: StrataArtSlot) -> some View {
        let active = item == target
        return Label(item.title, systemImage: saved.contains(item) ? "checkmark.circle.fill" : item.symbol)
            .font(.footnote.weight(.semibold)).padding(.horizontal, 13).frame(height: 36)
            .foregroundStyle(active ? Color.black : .white)
            .background(active ? Color.white : .white.opacity(0.12), in: Capsule()).contentShape(Capsule())
    }
    private func frame(_ still: UIImage, in space: CGSize) -> some View {
        let widest = max(80, min(560, space.width - 32)), highest = max(170, space.height * 0.5)
        let shape = still.size.width / max(1, still.size.height), width = min(widest, highest * shape)
        return StrataCropFrame(image: still, motion: motion, ratio: ratio, crop: $crop)
            .frame(width: width, height: width / shape)
    }
    private func controls(_ still: UIImage) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                if target == .icon { StrataCropSample(image: still, part: crop.rect(image: still.size, ratio: ratio)) }
                Image(systemName: "minus.magnifyingglass").foregroundStyle(.secondary)
                Slider(value: Binding(get: { Double(crop.zoom) }, set: { crop.magnify(by: CGFloat($0) / crop.zoom, image: still.size, ratio: ratio) }), in: 1...Double(StrataCrop.closest))
                Image(systemName: "plus.magnifyingglass").foregroundStyle(.secondary)
                Button("Reset") { crop = StrataCrop() }.font(.footnote.weight(.semibold)).buttonStyle(.strataPlain).disabled(crop == StrataCrop())
            }
            if target == .background {
                Label("Fits your iPhone and any TV by itself", systemImage: "tv").font(.caption).foregroundStyle(.secondary)
            }
            Text(sizes(still)).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { Task { await save(target, still) } } label: {
                HStack(spacing: 8) {
                    if saving { ProgressView().tint(.black) } else { Image(systemName: "checkmark.circle.fill") }
                    Text(saving ? "Saving…" : "Save as \(target.title.lowercased())")
                }.font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity, minHeight: 50)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous)).contentShape(Rectangle())
            }.buttonStyle(.strataPlain).disabled(saving).accessibilityIdentifier("crop.save")
        }.frame(maxWidth: 560)
    }
    private func sizes(_ still: UIImage) -> String {
        let original = StrataPictureProbe.label(picture.size ?? still.size)
        let kind = motion == nil ? "" : motion?.pathExtension.lowercased() == "gif" ? " GIF" : " video"
        let full = picture.size ?? still.size
        let part = StrataCrop.pixels(crop.rect(image: still.size, ratio: ratio), in: full)
        let soft = max(part.width, part.height) < (target == .icon ? 300 : 1000)
        return "Original\(kind) \(original)\nSelected \(StrataPictureProbe.label(part.size))" + (soft ? " · may look soft" : "")
    }

    // MARK: Saving
    private func save(_ slot: StrataArtSlot, _ still: UIImage) async {
        saving = true; note = nil
        defer { saving = false }
        // A little more than the frame, so a TV or monitor of another shape is filled as well.
        let part = slot == .background ? crop.rect(image: still.size, ratio: ratio, others: [16.0 / 10, 16.0 / 9, 21.0 / 9]) : crop.rect(image: still.size, ratio: ratio)
        do {
            guard let result = StrataMediaCrop.image(still, to: part) else { throw CocoaError(.fileReadCorruptFile) }
            if let motion {
                // The middle at full size is what the launcher shows anyway, so the file can stay as it is.
                let file = crop == StrataCrop() ? motion : try await StrataMediaCrop.motion(motion, to: part)
                defer { if file != motion { try? FileManager.default.removeItem(at: file) } }
                try slot.saveMotion(file, still: result, app, artwork)
            } else {
                try slot.save(result, app, artwork)
            }
            StrataOriginals.keep(slot, liveBoardAppKey(app), motion: motion, still: still, crop: crop)
            saved.insert(slot)
            note = "Saved as \(slot.title.lowercased()) only. Choose another one above to use it there too, or tap Done."
        } catch { note = error.localizedDescription }
    }

    // MARK: Loading
    private func load() async {
        guard still == nil else { return }
        if let image = picture.image { show(StrataMediaCrop.upright(image)); return }
        if await open(picture.full, followsPage: true) { return }
        if let thumbnail = picture.thumbnail, await open(thumbnail) { note = "The original isn’t available, so this is the smaller still version."; return }
        note = "This one couldn’t be downloaded. Check that the link opens a picture, GIF or MP4, or try another."
    }
    private func show(_ image: UIImage) {
        if slot == nil, chosen == nil { chosen = image.size.width < image.size.height * 0.85 ? .tall : .background }
        if let last = picture.crop { crop = last }
        still = image
    }
    private func open(_ url: URL, followsPage: Bool = false) async -> Bool {
        guard let file = await fetch(url) else { return false }
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size > 0, size <= 100 * 1024 * 1024 else { try? FileManager.default.removeItem(at: file); return false }
        // The first bytes tell what it really is; addresses often don't.
        let head = (try? FileHandle(forReadingFrom: file))?.readData(ofLength: 12) ?? Data()
        let gif = head.starts(with: Data("GIF8".utf8)), video = head.count >= 8 && head.dropFirst(4).starts(with: Data("ftyp".utf8)) && !["heic", "avif", "mif1"].contains(String(decoding: head.dropFirst(8), as: UTF8.self))
        if gif || video {
            let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(gif ? "gif" : "mp4")
            guard (try? FileManager.default.moveItem(at: file, to: kept)) != nil else { return false }
            guard let first = await StrataMediaCrop.firstFrame(kept) else { try? FileManager.default.removeItem(at: kept); return false }
            motion = kept
            show(first)
            return true
        }
        defer { try? FileManager.default.removeItem(at: file) }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 3000] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            // Not a picture: perhaps a web page, which usually names its main video or picture.
            guard followsPage, size < 4_000_000, let data = try? Data(contentsOf: file) else { return false }
            for link in Self.mainMedia(String(decoding: data, as: UTF8.self), page: url) { if await open(link) { return true } }
            return false
        }
        show(UIImage(cgImage: decoded))
        return true
    }
    private static func mainMedia(_ page: String, page address: URL) -> [URL] {
        var found: [URL] = []
        for name in ["og:video:secure_url", "og:video:url", "og:video", "og:image:secure_url", "og:image", "twitter:image"] {
            let quoted = NSRegularExpression.escapedPattern(for: name)
            for pattern in ["<meta[^>]*[\"']\(quoted)[\"'][^>]*content=[\"']([^\"']+)", "<meta[^>]*content=[\"']([^\"']+)[\"'][^>]*[\"']\(quoted)[\"']"] {
                guard let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                      let match = expression.firstMatch(in: page, range: NSRange(page.startIndex..., in: page)),
                      let range = Range(match.range(at: 1), in: page),
                      let url = URL(string: page[range].replacingOccurrences(of: "&amp;", with: "&"), relativeTo: address)?.absoluteURL else { continue }
                if ["http", "https"].contains(url.scheme ?? ""), !found.contains(url) { found.append(url) }
            }
        }
        return found
    }
    private func fetch(_ url: URL) async -> URL? {
        if url.isFileURL { return url }
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        if url.scheme == "data" {
            guard let data = try? Data(contentsOf: url), (try? data.write(to: kept)) != nil else { return nil }
            return kept
        }
        var request = URLRequest(url: url, timeoutInterval: 40)
        // Many sites only send pictures to a page that shows them.
        if let referer { request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer") }
        guard let (file, _) = try? await URLSession.shared.download(for: request), (try? FileManager.default.moveItem(at: file, to: kept)) != nil else { return nil }
        return kept
    }
}

/// The whole picture, with the part that will be saved in a bright frame that follows the finger.
private struct StrataCropFrame: View {
    let image: UIImage
    let motion: URL?
    let ratio: CGFloat
    @Binding var crop: StrataCrop
    var body: some View {
        GeometryReader { geo in
            let part = crop.rect(image: image.size, ratio: ratio)
            let window = CGRect(x: part.minX * geo.size.width, y: part.minY * geo.size.height, width: part.width * geo.size.width, height: part.height * geo.size.height)
            ZStack(alignment: .topLeading) {
                media.frame(width: geo.size.width, height: geo.size.height)
                shade(geo.size, window)
                outline.frame(width: window.width, height: window.height).offset(x: window.minX, y: window.minY)
            }
            .overlay {
                StrataCropTouch(moved: { distance, size in crop.slide(by: distance, picture: size, image: image.size, ratio: ratio) },
                                pinched: { factor in crop.magnify(by: 1 / max(0.01, factor), image: image.size, ratio: ratio) })
            }
        }.background(Color.black).accessibilityLabel("Picture. Drag the frame to move it, pinch to resize it.")
    }
    @ViewBuilder private var media: some View {
        if let motion { StrataMotionView(url: motion, playing: true, maxPixels: 640) } else { Image(uiImage: image).resizable() }
    }
    private func shade(_ size: CGSize, _ window: CGRect) -> some View {
        Path { path in
            path.addRect(CGRect(origin: .zero, size: size))
            path.addRect(window)
        }.fill(Color.black.opacity(0.62), style: FillStyle(eoFill: true))
    }
    private var outline: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                Path { path in
                    for step in 1...2 {
                        let x = w * CGFloat(step) / 3, y = h * CGFloat(step) / 3
                        path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: h))
                        path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: w, y: y))
                    }
                }.stroke(Color.white.opacity(0.35), lineWidth: 0.7)
                Rectangle().strokeBorder(Color.white, lineWidth: 2.5)
            }
        }
    }
}
/// How the icon will look.
private struct StrataCropSample: View {
    let image: UIImage
    let part: CGRect
    private let side: CGFloat = 60
    var body: some View {
        let whole = CGSize(width: side / max(0.01, part.width), height: side / max(0.01, part.height))
        Image(uiImage: image).resizable().frame(width: whole.width, height: whole.height)
            .offset(x: -part.minX * whole.width, y: -part.minY * whole.height)
            .frame(width: side, height: side, alignment: .topLeading)
            .strataIcon(radius: side * 0.2, size: side)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
/// UIKit gestures, so dragging the picture never drags the sheet or scrolls the page.
private struct StrataCropTouch: UIViewRepresentable {
    let moved: (CGSize, CGSize) -> Void
    let pinched: (CGFloat) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isMultipleTouchEnabled = true
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:)))
        for gesture in [pan, pinch] as [UIGestureRecognizer] { gesture.delegate = context.coordinator; view.addGestureRecognizer(gesture) }
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { context.coordinator.parent = self }
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: StrataCropTouch
        init(_ parent: StrataCropTouch) { self.parent = parent }
        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let distance = gesture.translation(in: view)
            gesture.setTranslation(.zero, in: view)
            parent.moved(CGSize(width: distance.x, height: distance.y), view.bounds.size)
        }
        @objc func pinch(_ gesture: UIPinchGestureRecognizer) {
            guard gesture.numberOfTouches > 1 else { return }
            parent.pinched(gesture.scale)
            gesture.scale = 1
        }
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { gesture.view === other.view }
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { gesture.view !== other.view }
    }
}

/// Cuts pictures, GIFs and videos to a part of themselves.
enum StrataMediaCrop {
    /// Turned the right way up, and small enough to edit smoothly.
    static func upright(_ image: UIImage) -> UIImage {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let factor = min(1, 3000 / max(pixels.width, pixels.height, 1))
        let size = CGSize(width: max(1, (pixels.width * factor).rounded()), height: max(1, (pixels.height * factor).rounded()))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        format.opaque = image.cgImage.map { [CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains($0.alphaInfo) } ?? false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
    static func image(_ image: UIImage, to part: CGRect) -> UIImage? {
        guard let whole = image.cgImage else { return nil }
        let area = StrataCrop.pixels(part, in: CGSize(width: whole.width, height: whole.height))
        return whole.cropping(to: area).map { UIImage(cgImage: $0) }
    }
    static func firstFrame(_ url: URL) async -> UIImage? {
        await Task.detached(priority: .userInitiated) { () -> UIImage? in
            if url.pathExtension.lowercased() == "gif" {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateImageAtIndex(source, 0, nil).map { UIImage(cgImage: $0) }
            }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            return (try? generator.copyCGImage(at: .zero, actualTime: nil)).map { UIImage(cgImage: $0) }
        }.value
    }
    static func motion(_ url: URL, to part: CGRect) async throws -> URL {
        if url.pathExtension.lowercased() == "gif" { return try await Task.detached(priority: .userInitiated) { try gif(url, to: part) }.value }
        return try await video(url, to: part)
    }
    private static func gif(_ url: URL, to part: CGRect) throws -> URL {
        let result = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gif")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw CocoaError(.fileReadCorruptFile) }
        // The launcher plays at most this many frames.
        let count = min(CGImageSourceGetCount(source), 90)
        guard count > 0, let target = CGImageDestinationCreateWithURL(result as CFURL, UTType.gif.identifier as CFString, count, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationSetProperties(target, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for index in 0..<count {
            autoreleasepool {
                guard let frame = CGImageSourceCreateImageAtIndex(source, index, nil),
                      let cut = frame.cropping(to: StrataCrop.pixels(part, in: CGSize(width: frame.width, height: frame.height))) else { return }
                let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
                let timing = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
                let delay = (timing?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (timing?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
                CGImageDestinationAddImage(target, cut, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: delay, kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
            }
        }
        guard CGImageDestinationFinalize(target) else { try? FileManager.default.removeItem(at: result); throw CocoaError(.fileWriteUnknown) }
        return result
    }
    private static func video(_ url: URL, to part: CGRect) async throws -> URL {
        let result = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        let asset = AVURLAsset(url: url)
        // Frames arrive already turned the right way up, measured from the bottom.
        let composition = AVMutableVideoComposition(asset: asset, applyingCIFiltersWithHandler: { request in
            let whole = request.sourceImage.extent
            let area = CGRect(x: whole.minX + part.minX * whole.width, y: whole.minY + (1 - part.maxY) * whole.height, width: part.width * whole.width, height: part.height * whole.height)
            let moved = request.sourceImage.cropped(to: area).transformed(by: CGAffineTransform(translationX: -area.minX, y: -area.minY))
            let sized = moved.transformed(by: CGAffineTransform(scaleX: request.renderSize.width / area.width, y: request.renderSize.height / area.height))
            request.finish(with: sized, context: nil)
        })
        let whole = composition.renderSize
        guard whole.width > 0, whole.height > 0 else { throw CocoaError(.fileReadCorruptFile) }
        composition.renderSize = StrataCrop.videoSize(CGSize(width: whole.width * part.width, height: whole.height * part.height))
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { throw CocoaError(.fileWriteUnknown) }
        export.videoComposition = composition
        export.outputURL = result
        export.outputFileType = .mp4
        await export.export()
        guard export.status == .completed else { try? FileManager.default.removeItem(at: result); throw export.error ?? CocoaError(.fileWriteUnknown) }
        return result
    }
}

/// Finds a picture's real size from the start of its file, without downloading all of it.
enum StrataPictureProbe {
    static func label(_ size: CGSize) -> String { "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))" }
    static func size(_ url: URL, referer: URL?) async -> CGSize? {
        guard ["http", "https"].contains(url.scheme ?? "") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("bytes=0-131071", forHTTPHeaderField: "Range")
        if let referer { request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer") }
        guard let (bytes, _) = try? await URLSession.shared.bytes(for: request) else { return nil }
        let source = CGImageSourceCreateIncremental(nil)
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count % 8192 == 0, let size = read(source, data) { return size }
                if data.count >= 131_072 { break }
            }
        } catch { return nil }
        return read(source, data)
    }
    private static func read(_ source: CGImageSource, _ data: Data) -> CGSize? {
        CGImageSourceUpdateData(source, data as CFData, false)
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Double, let height = properties[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0 else { return nil }
        let turned = ((properties[kCGImagePropertyOrientation] as? Int) ?? 1) > 4
        return turned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }
}
