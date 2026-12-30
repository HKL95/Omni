import SwiftUI
import UIKit
import Vision
import CoreImage

extension StrataHomeName {
    /// What the name is made of. All but floating are one large title that belongs to the picture.
    enum Style: String, Codable, CaseIterable { case depth, glass, metal, light, carved, painted, floating
        var title: String { self == .light ? "Neon" : rawValue.capitalized }
        /// The bit this style has in the drawing. Floating is drawn on its own.
        var bit: Int { self == .floating ? 0 : 1 << (Self.allCases.firstIndex(of: self) ?? 0) }
        /// Stands in the scene, so whoever is in front of it hides a part. The others lie on the picture itself.
        var stands: Bool { self == .depth || self == .metal || self == .light }
        var note: String {
            switch self {
            case .depth: return "Solid letters that stand in the picture, behind its figure"
            case .glass: return "Clear letters that bend the picture and catch its light"
            case .light: return "Glowing tubes that light up the picture"
            case .carved: return "Cut into the picture’s surface"
            case .metal: return "Polished metal that mirrors the picture"
            case .painted: return "Painted on the picture with a brush"
            case .floating: return "Several names that come and go"
            }
        }
    }
    /// What is switched on, in the order they are listed. Never empty.
    var on: [Style] {
        let chosen = Style.allCases.filter { styles.contains($0) }
        return chosen.isEmpty ? [style] : chosen
    }
    mutating func use(_ next: [Style]) {
        styles = Style.allCases.filter { next.contains($0) }
        // What an earlier version reads.
        style = styles.first ?? style
    }
    /// Switches one on or off. The last one stays.
    mutating func toggle(_ one: Style) {
        let now = on
        if !now.contains(one) { use(now + [one]) } else if now.count > 1 { use(now.filter { $0 != one }) }
    }
    var floats: Bool { on.contains(.floating) }
    var titled: Bool { on != [.floating] }
    /// The styles of the large title, as the drawing reads them.
    var mask: Int { on.reduce(0) { $0 | $1.bit } }
    var stands: Bool { on.contains { $0.stands } }
    /// Heavier than a label: this is set as a title.
    func display(_ size: CGFloat) -> UIFont {
        if let family = font.family, let named = UIFont(name: family, size: size) { return named }
        if font == .modern, #available(iOS 16.0, *) { return .systemFont(ofSize: size, weight: .heavy, width: .expanded) }
        let base = UIFont.systemFont(ofSize: size, weight: font == .light ? .light : .heavy)
        let design: UIFontDescriptor.SystemDesign = font == .serif ? .serif : font == .mono ? .monospaced : font == .rounded ? .rounded : .default
        return base.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: size) } ?? base
    }
    /// The ways to set the name, in this font.
    func blocks(_ text: String? = nil) -> [StrataNameLayout.Block] {
        // By what the letters really cover: a script is far taller than its line, capitals far lower.
        StrataNameLayout.splits(text ?? shownText).compactMap { lines in
            let ink = Dictionary(lines.map { ($0, self.ink($0)) }, uniquingKeysWith: { first, _ in first })
            return StrataNameLayout.block(lines, tall: { Double(ink[$0]?.height ?? 1) + 0.13 }) { Double(ink[$0]?.width ?? 0) }
        }
    }
}

/// Finds the figure in a picture, so the name can stand behind it. Runs on the iPhone, once for each picture.
enum StrataSubject {
    final class Cut {
        let image: UIImage?
        weak var source: UIImage?
        init(_ image: UIImage?, source: UIImage) { self.image = image; self.source = source }
    }
    private static let cache: NSCache<NSString, Cut> = { let cache = NSCache<NSString, Cut>(); cache.countLimit = 6; return cache }()
    private static let queue = DispatchQueue(label: "omni.subject", qos: .utility)

    static func cut(_ image: UIImage, id: String) async -> UIImage? {
        guard #available(iOS 17.0, *) else { return nil }
        if let known = cache.object(forKey: id as NSString), known.source === image { return known.image }
        return await withCheckedContinuation { continuation in
            queue.async {
                let found = autoreleasepool { find(image) }
                cache.setObject(Cut(found, source: image), forKey: id as NSString)
                continuation.resume(returning: found)
            }
        }
    }
    @available(iOS 17.0, *) private static func find(_ image: UIImage) -> UIImage? {
        // Upright, and no larger than a screen shows.
        let longest = max(image.size.width, image.size.height) * image.scale
        guard longest > 40 else { return nil }
        let part = min(1, 1280 / longest) * image.scale
        let size = CGSize(width: floor(image.size.width * part), height: floor(image.size.height * part))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let flat = UIGraphicsImageRenderer(size: size, format: format).image { _ in (image.images?.first ?? image).draw(in: CGRect(origin: .zero, size: size)) }
        guard let picture = flat.cgImage else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: picture)
        guard (try? handler.perform([request])) != nil, let result = request.results?.first, !result.allInstances.isEmpty,
              let buffer = try? result.generateMaskedImage(ofInstances: result.allInstances, from: handler, croppedToInstancesExtent: false) else { return nil }
        let cut = CIImage(cvPixelBuffer: buffer)
        guard let done = CIContext().createCGImage(cut, from: cut.extent) else { return nil }
        let figure = UIImage(cgImage: done)
        // A picture that is all figure, or has only a speck of one, has no depth to use.
        let map = cover(figure, in: size), whole = map.reduce(0, +) / Double(max(1, map.count))
        return (0.03...0.62).contains(whole) ? figure : nil
    }
    static let side = 24
    /// How much of each part of the screen the figure hides, drawn as the background draws the picture.
    static func cover(_ image: UIImage, in size: CGSize) -> [Double] {
        guard size.width > 0, size.height > 0, image.size.width > 0, image.size.height > 0, let picture = image.cgImage else { return [] }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        let width = image.size.width * scale / size.width * CGFloat(side), height = image.size.height * scale / size.height * CGFloat(side)
        let made = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(picture, in: CGRect(x: (CGFloat(side) - width) / 2, y: (CGFloat(side) - height) / 2, width: width, height: height))
            return true
        }
        return made ? (0..<side * side).map { Double(pixels[$0 * 4 + 3]) / 255 } : []
    }
}

/// The letters without any effect: for names that float past, and where the iPhone can't draw the effects.
struct StrataNamePlain: View {
    let name: StrataHomeName
    let block: StrataNameLayout.Block
    let rect: CGRect
    var tint: [Color]? = nil
    var leading = false
    var body: some View {
        VStack(alignment: leading ? .leading : .center, spacing: 0) {
            ForEach(block.lines.indices, id: \.self) { index in
                let line = block.lines[index], size = CGFloat(line.size) * rect.width
                Text(line.text).font(Font(name.display(size) as CTFont)).tracking(name.pieces.count > 1 ? size * CGFloat(name.spacing) : 0)
                    .lineLimit(1).fixedSize().frame(height: CGFloat(line.height) * rect.width)
            }
        }.fixedSize().foregroundStyle(LinearGradient(colors: name.colors(tint), startPoint: .top, endPoint: .bottom))
            .shadow(color: .black.opacity(name.finish == .black ? 0 : 0.3), radius: 6, y: 2)
            .opacity(min(1, 0.55 + 0.45 * name.strength)).position(x: rect.midX, y: rect.midY)
    }
}

/// The home name as part of the scene: placed where the screen is free, lit by the picture, behind its figure.
struct StrataNameScene: View {
    let name: StrataHomeName
    var tint: [Color]? = nil
    /// The still picture that is showing, or nil for a live effect or video.
    var picture: UIImage? = nil
    var pictureID = ""
    var shade: Double = 0
    var playing = true
    /// Off in previews, where the launcher's own controls don't matter.
    var avoidsControls = true
    var body: some View {
        // Both at once: the large title, and the names that float past it.
        ZStack {
            if name.floats { StrataAmbientName(name: name, tint: tint, playing: playing, avoidsControls: avoidsControls) }
            if name.titled, !name.text.trimmingCharacters(in: .whitespaces).isEmpty {
                GeometryReader { geometry in
                    StrataNameStage(name: name, tint: tint, picture: picture, pictureID: pictureID, shade: shade, playing: playing, avoidsControls: avoidsControls, size: geometry.size)
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}
private struct StrataNameStage: View {
    let name: StrataHomeName
    let tint: [Color]?
    let picture: UIImage?
    let pictureID: String
    let shade: Double
    let playing: Bool
    let avoidsControls: Bool
    let size: CGSize
    private struct Shown: Equatable {
        let block: StrataNameLayout.Block, rect: CGRect, picture: UIImage?, figure: UIImage?, id: String
        static func == (a: Self, b: Self) -> Bool { a.block == b.block && a.rect == b.rect && a.id == b.id }
    }
    private struct Trigger: Equatable { let name: StrataHomeName, id: String, playing: Bool, size: CGSize }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Shown?
    @State private var lit = false
    @State private var probe = StrataNameProbe()

    var body: some View {
        ZStack {
            StrataNameProbeView(probe: probe)
            if let shown {
                StrataNameInk(name: name, block: shown.block, rect: shown.rect, size: size, tint: tint, picture: shown.picture, figure: shown.figure, shade: shade, live: !reduceMotion)
                    .opacity(lit ? 1 : 0)
            }
        }
        .frame(width: size.width, height: size.height)
        .task(id: Trigger(name: name, id: pictureID, playing: playing, size: size)) { await run() }
    }
    private func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
    private var stay: Double { switch name.frequency { case .rarely: return 10; case .sometimes: return 16; case .often: return 26; case .always: return .infinity } }
    private var rest: Double { switch name.frequency { case .rarely: return 40; case .sometimes: return 14; case .often: return 5; case .always: return 0.6 } }

    private func blocked() -> [CGRect] {
        guard avoidsControls, let view = probe.view, let window = view.window else { return [] }
        return StrataOccupied.rects(in: window).map { view.convert($0, from: nil) }
    }
    private func hide() async {
        guard shown != nil else { return }
        StrataOccupied.title = nil
        withAnimation(.easeInOut(duration: 0.55)) { lit = false }
        await pause(0.6)
        guard !Task.isCancelled else { return }
        shown = nil
    }
    private func run() async {
        await hide()
        guard !Task.isCancelled, playing, size.width > 60 else { return }
        // The picture settles first.
        await pause(avoidsControls ? 0.9 : 0.15)
        var figure: UIImage?
        if name.stands, let picture, !pictureID.isEmpty { figure = await StrataSubject.cut(picture, id: pictureID) }
        guard !Task.isCancelled else { return }
        let map = figure.map { StrataSubject.cover($0, in: size) } ?? [], blocks = name.blocks()
        while !Task.isCancelled {
            guard let next = compose(blocks, map, figure) else { await pause(1.5); continue }
            shown = next
            // The floating names keep off the title.
            if let view = probe.view { StrataOccupied.title = view.convert(next.rect, to: nil) }
            await pause(0.05)
            withAnimation(.easeOut(duration: 0.7)) { lit = true }
            await stayWhileFree(next)
            await hide()
            await pause(rest)
        }
    }
    private func stayWhileFree(_ now: Shown) async {
        var passed = 0.0
        while !Task.isCancelled, passed < stay {
            await pause(0.4); passed += 0.4
            if blocked().contains(where: { $0.intersects(now.rect) }) { return }
        }
    }
    private func compose(_ blocks: [StrataNameLayout.Block], _ map: [Double], _ figure: UIImage?) -> Shown? {
        let inset = avoidsControls ? probe.view?.window?.safeAreaInsets ?? .zero : .zero
        let area = CGRect(origin: .zero, size: size).inset(by: inset).insetBy(dx: 16, dy: 12), size = self.size
        let cover: ((CGRect) -> Double)? = map.isEmpty ? nil : { StrataNameLayout.covered(map, side: StrataSubject.side, size: size, rect: $0) }
        guard let place = StrataNameLayout.place(blocks, in: area, blocked: blocked(), size: name.size, cover: cover) else { return nil }
        return Shown(block: blocks[place.block], rect: place.rect, picture: picture, figure: figure, id: pictureID)
    }
}
private final class StrataNameProbe { weak var view: UIView? }
private struct StrataNameProbeView: UIViewRepresentable {
    let probe: StrataNameProbe
    func makeUIView(context: Context) -> UIView { let view = UIView(); view.isUserInteractionEnabled = false; probe.view = view; return view }
    func updateUIView(_ view: UIView, context: Context) { probe.view = view }
}

/// The name set into a fixed space, for the widget and the samples in Customize.
struct StrataNameFitted: View {
    let name: StrataHomeName
    let text: String
    var tint: [Color]? = nil
    var picture: UIImage? = nil
    var corner = false
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size, blocks = name.blocks(text)
            if let best = Self.best(blocks, size) {
                let width = Self.width(best, size), height = width * CGFloat(best.height)
                let x = corner ? 0 : (size.width - width) / 2, y = corner ? size.height - height : (size.height - height) / 2
                StrataNameInk(name: name, block: best, rect: CGRect(x: x, y: y, width: width, height: height), size: size, tint: tint, picture: picture, leading: corner)
            }
        }
    }
    private static func width(_ block: StrataNameLayout.Block, _ size: CGSize) -> CGFloat { min(size.width, size.height / CGFloat(max(0.01, block.height))) }
    private static func best(_ blocks: [StrataNameLayout.Block], _ size: CGSize) -> StrataNameLayout.Block? {
        blocks.max { width($0, size) * width($0, size) * CGFloat($0.height) < width($1, size) * width($1, size) * CGFloat($1.height) }
    }
}
