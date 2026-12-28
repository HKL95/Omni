import SwiftUI
import UIKit
import Vision
import CoreImage

extension StrataHomeName {
    /// What the name is made of. All but floating are one large title that belongs to the picture.
    enum Style: String, Codable, CaseIterable { case depth, glass, light, carved, floating
        var title: String { rawValue.capitalized }
        var note: String {
            switch self {
            case .depth: return "Stands behind the figure in the game’s picture"
            case .glass: return "Clear letters that bend the picture"
            case .light: return "Letters of light in the game’s colours"
            case .carved: return "Cut into the picture"
            case .floating: return "Several names that come and go"
            }
        }
    }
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
        let sample = display(100), gap = pieces.count > 1 ? spacing : 0
        let tall = font == .script || font == .elegant
        return StrataNameLayout.splits(text ?? shownText).compactMap { lines in
            StrataNameLayout.block(lines, leading: capitals && !tall ? 0.92 : tall ? 1.16 : 1.04) { line in
                Double((line as NSString).size(withAttributes: [.font: sample]).width) / 100 + gap * Double(line.count)
            }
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

/// The letters themselves and how they meet the picture. Everything is drawn over the picture that is already there.
struct StrataNameArt: View {
    let name: StrataHomeName
    let block: StrataNameLayout.Block
    let rect: CGRect
    var tint: [Color]? = nil
    var picture: UIImage? = nil
    /// The figure cut out of the picture.
    var figure: UIImage? = nil
    /// How much the picture is darkened under the name.
    var shade: Double = 0
    var leading = false
    /// Slowly moved by the scene.
    var shift = CGSize.zero
    var shine: CGFloat? = nil

    private var strength: Double { min(1, 0.55 + 0.45 * name.strength) }
    private var unit: CGFloat { CGFloat(block.lines.map(\.size).max() ?? 0) * rect.width }
    private var colors: [Color] { name.colors(tint) }
    private var fill: LinearGradient { LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom) }

    private var shape: some View {
        VStack(alignment: leading ? .leading : .center, spacing: 0) {
            ForEach(block.lines.indices, id: \.self) { index in
                let line = block.lines[index], size = CGFloat(line.size) * rect.width
                Text(line.text).font(Font(name.display(size) as CTFont)).tracking(name.pieces.count > 1 ? size * CGFloat(name.spacing) : 0)
                    .lineLimit(1).fixedSize().frame(height: CGFloat(line.height) * rect.width)
            }
        }.fixedSize().position(x: rect.midX, y: rect.midY).offset(shift)
    }
    private func whole(_ image: UIImage) -> some View { Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped() }
    /// Only the edge that faces `x`, `y`.
    private func edge(_ x: CGFloat, _ y: CGFloat, _ color: Color) -> some View {
        ZStack { shape.foregroundStyle(color); shape.offset(x: x, y: y).foregroundStyle(.black).blendMode(.destinationOut) }.compositingGroup()
    }
    var body: some View {
        ZStack {
            letters.opacity(strength)
            if let shine { glint(shine) }
            // The figure is the same picture again, so only what it covers changes.
            if name.style == .depth, let figure { whole(figure).colorMultiply(Color(white: 1 - shade)) }
        }
    }
    @ViewBuilder private var letters: some View {
        switch name.style {
        case .depth, .floating: depth
        case .glass: glass
        case .light: light
        case .carved: carved
        }
    }
    private var depth: some View {
        ZStack {
            shape.foregroundStyle(fill)
                // The lower part takes on the air of the picture, as far things do.
                .mask { LinearGradient(stops: [.init(color: .black, location: 0.35), .init(color: .black.opacity(figure == nil ? 0.42 : 0.66), location: 1)], startPoint: .top, endPoint: .bottom).frame(height: rect.height * 1.1).position(x: rect.midX, y: rect.midY).offset(shift) }
                .shadow(color: .black.opacity(name.finish == .black ? 0 : 0.3), radius: unit * 0.16, y: unit * 0.04)
            if let figure {
                // The figure throws a soft shadow on the letters behind it.
                whole(figure).colorMultiply(.black).blur(radius: max(5, unit * 0.11)).offset(x: unit * 0.03, y: unit * 0.05).opacity(0.62).mask { shape }
            }
        }
    }
    private var glass: some View {
        ZStack {
            shape.foregroundStyle(.black.opacity(0.5)).blur(radius: unit * 0.09).offset(y: unit * 0.07)
            if let picture {
                whole(picture).scaleEffect(1.14, anchor: UnitPoint(x: 0.5, y: 0.5)).colorMultiply(Color(white: 1 - shade)).saturation(1.3).brightness(0.09).blur(radius: 1.2).mask { shape }
            } else { shape.foregroundStyle(.ultraThinMaterial).environment(\.colorScheme, .light) }
            if name.finish != .match { shape.foregroundStyle(fill).opacity(0.34) }
            shape.foregroundStyle(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.04), .white.opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing))
            edge(1.1, 1.3, .white.opacity(0.9))
            edge(-1.1, -1.3, .white.opacity(0.35))
            edge(unit * 0.045, unit * 0.05, .white.opacity(0.22)).blur(radius: unit * 0.02).mask { shape }
        }
    }
    private var light: some View {
        ZStack {
            shape.foregroundStyle(fill).blur(radius: unit * 0.42).opacity(0.75)
            shape.foregroundStyle(fill).blur(radius: unit * 0.1).opacity(0.7)
            shape.foregroundStyle(fill).opacity(0.75)
            shape.foregroundStyle(.white).blur(radius: 0.6).opacity(0.45)
        }.compositingGroup().blendMode(.plusLighter)
    }
    private var carved: some View {
        ZStack {
            edge(0, -1.5, .white.opacity(0.5)).offset(y: 1)
            if let picture { whole(picture).colorMultiply(Color(white: 0.62 * (1 - shade))).saturation(1.15).mask { shape } }
            else { shape.foregroundStyle(.black.opacity(0.34)) }
            if name.finish != .match { shape.foregroundStyle(fill).opacity(0.3) }
            ZStack { Color.black; shape.foregroundStyle(.black).blendMode(.destinationOut) }.compositingGroup()
                .blur(radius: max(1.5, unit * 0.045)).offset(x: unit * 0.02, y: unit * 0.055).opacity(0.85).mask { shape }
        }
    }
    /// A band of light that passes over the letters.
    private func glint(_ place: CGFloat) -> some View {
        LinearGradient(colors: [.clear, .white.opacity(0.7), .clear], startPoint: .leading, endPoint: .trailing)
            .frame(width: rect.width * 0.3, height: rect.height * 2).rotationEffect(.degrees(18))
            .position(x: rect.minX + rect.width * place, y: rect.midY)
            .mask { shape }.blendMode(.plusLighter)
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
        if name.style == .floating { StrataAmbientName(name: name, tint: tint, playing: playing, avoidsControls: avoidsControls) }
        else if !name.text.trimmingCharacters(in: .whitespaces).isEmpty {
            GeometryReader { geometry in
                StrataNameStage(name: name, tint: tint, picture: picture, pictureID: pictureID, shade: shade, playing: playing, avoidsControls: avoidsControls, size: geometry.size)
            }.allowsHitTesting(false).accessibilityHidden(true)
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
    @State private var open = false
    @State private var away = false
    @State private var glint: CGFloat = -0.4
    @State private var probe = StrataNameProbe()

    var body: some View {
        ZStack {
            StrataNameProbeView(probe: probe)
            if let shown {
                StrataNameArt(name: name, block: shown.block, rect: shown.rect, tint: tint, picture: shown.picture, figure: shown.figure, shade: shade,
                              shift: away ? CGSize(width: 5, height: -2) : CGSize(width: -5, height: 2), shine: reduceMotion ? nil : glint)
                    .mask {
                        // Uncovered from one side to the other, with a soft edge.
                        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.66), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing)
                            .frame(width: size.width * 1.6).offset(x: open || reduceMotion ? size.width * 0.3 : -size.width * 1.4)
                    }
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
        withAnimation(.easeInOut(duration: 0.55)) { lit = false }
        await pause(0.6)
        guard !Task.isCancelled else { return }
        shown = nil; open = false; away = false; glint = -0.4
    }
    private func run() async {
        await hide()
        guard !Task.isCancelled, playing, size.width > 60 else { return }
        // The picture settles first.
        await pause(avoidsControls ? 0.9 : 0.15)
        var figure: UIImage?
        if name.style == .depth, let picture, !pictureID.isEmpty { figure = await StrataSubject.cut(picture, id: pictureID) }
        guard !Task.isCancelled else { return }
        let map = figure.map { StrataSubject.cover($0, in: size) } ?? [], blocks = name.blocks()
        while !Task.isCancelled {
            guard let next = compose(blocks, map, figure) else { await pause(1.5); continue }
            shown = next
            await pause(0.05)
            withAnimation(.easeOut(duration: 0.7)) { lit = true }
            withAnimation(.easeInOut(duration: 1.7)) { open = true }
            if !reduceMotion { withAnimation(.easeInOut(duration: 15).repeatForever(autoreverses: true)) { away = true } }
            await stayWhileFree(next)
            await hide()
            await pause(rest)
        }
    }
    private func stayWhileFree(_ now: Shown) async {
        var passed = 0.0, glinted = -7.0
        while !Task.isCancelled, passed < stay {
            if !reduceMotion, passed > 1.8, passed - glinted > 11 {
                glinted = passed; glint = -0.4
                withAnimation(.easeInOut(duration: 2.4)) { glint = 1.4 }
            }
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
                StrataNameArt(name: name, block: best, rect: CGRect(x: x, y: y, width: width, height: height), tint: tint, picture: picture, leading: corner)
            }
        }
    }
    private static func width(_ block: StrataNameLayout.Block, _ size: CGSize) -> CGFloat { min(size.width, size.height / CGFloat(max(0.01, block.height))) }
    private static func best(_ blocks: [StrataNameLayout.Block], _ size: CGSize) -> StrataNameLayout.Block? {
        blocks.max { width($0, size) * width($0, size) * CGFloat($0.height) < width($1, size) * width($1, size) * CGFloat($1.height) }
    }
}
