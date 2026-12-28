import SwiftUI
import UIKit
import Vision
import CoreImage.CIFilterBuiltins

/// The picture the name belongs to, drawn the way the background draws it: filling the screen from its middle.
struct StrataNamePicture {
    let id: String
    let image: UIImage
    /// How much the background darkens it.
    var shade: Double = 0
}

/// The home name in the background, in the style that was chosen.
struct StrataNameLayer: View {
    let name: StrataHomeName
    var tint: [Color]? = nil
    var picture: StrataNamePicture? = nil
    var playing = true
    var avoidsControls = true
    var body: some View {
        if name.style == .classic { StrataAmbientName(name: name, tint: tint, playing: playing, avoidsControls: avoidsControls) }
        else { StrataSceneName(name: name, tint: tint, picture: picture, playing: playing, avoidsControls: avoidsControls) }
    }
}

// MARK: What is cut out of a picture

/// The subject of a picture without its background, and where it is.
final class StrataSubject {
    let image: UIImage
    let aspect: CGSize
    /// Covered cells, added up from the top left, so any part is counted with four numbers.
    private let sums: [Int]
    static let side = 48

    init(image: UIImage, covered: [Bool]) {
        self.image = image
        aspect = image.size
        let side = Self.side
        var sums = [Int](repeating: 0, count: (side + 1) * (side + 1))
        for y in 0..<side {
            for x in 0..<side {
                let here = covered[y * side + x] ? 1 : 0
                let above = sums[y * (side + 1) + x + 1], before = sums[(y + 1) * (side + 1) + x], corner = sums[y * (side + 1) + x]
                sums[(y + 1) * (side + 1) + x + 1] = here + above + before - corner
            }
        }
        self.sums = sums
    }
    var part: Double { Double(sums.last ?? 0) / Double(Self.side * Self.side) }
    /// How much of `rect` the subject covers when the picture fills `canvas`.
    func coverage(_ rect: CGRect, canvas: CGSize) -> Double {
        let scale = max(canvas.width / max(1, aspect.width), canvas.height / max(1, aspect.height))
        let shown = CGSize(width: aspect.width * scale, height: aspect.height * scale)
        let left = (canvas.width - shown.width) / 2, top = (canvas.height - shown.height) / 2
        func cell(_ value: CGFloat, _ length: CGFloat) -> Int { min(Self.side, max(0, Int((value / max(1, length) * CGFloat(Self.side)).rounded()))) }
        let x1 = cell(rect.minX - left, shown.width), x2 = cell(rect.maxX - left, shown.width)
        let y1 = cell(rect.minY - top, shown.height), y2 = cell(rect.maxY - top, shown.height)
        guard x2 > x1, y2 > y1 else { return 0 }
        let row = Self.side + 1
        let count = sums[y2 * row + x2] - sums[y1 * row + x2] - sums[y2 * row + x1] + sums[y1 * row + x1]
        return Double(count) / Double((x2 - x1) * (y2 - y1))
    }
}

/// Finds subjects and softens pictures away from the main thread, and keeps the last few.
@MainActor enum StrataNameArt {
    private final class Entry { var subject: StrataSubject?; var soft: UIImage?; var looked = false }
    private static let kept: NSCache<NSString, Entry> = { let cache = NSCache<NSString, Entry>(); cache.countLimit = 4; return cache }()
    private static func entry(_ id: String) -> Entry {
        if let known = kept.object(forKey: id as NSString) { return known }
        let made = Entry(); kept.setObject(made, forKey: id as NSString); return made
    }
    static func subject(_ picture: StrataNamePicture) async -> StrataSubject? {
        let entry = entry(picture.id)
        if entry.looked { return entry.subject }
        let image = picture.image
        let found = await Task.detached(priority: .utility) { StrataNameWork.subject(image) }.value
        entry.subject = found; entry.looked = true
        return found
    }
    static func soft(_ picture: StrataNamePicture) async -> UIImage? {
        let entry = entry(picture.id)
        if let known = entry.soft { return known }
        let image = picture.image
        let made = await Task.detached(priority: .utility) { StrataNameWork.soft(image) }.value
        entry.soft = made
        return made
    }
}
private enum StrataNameWork {
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static func fitted(_ image: UIImage, longest: CGFloat) -> CGImage? {
        let size = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        guard size.width > 1, size.height > 1 else { return nil }
        let scale = min(1, longest / max(size.width, size.height))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }.cgImage
    }
    static func soft(_ image: UIImage) -> UIImage? {
        guard let small = fitted(image, longest: 320) else { return nil }
        let picture = CIImage(cgImage: small), blur = CIFilter.gaussianBlur()
        blur.inputImage = picture.clampedToExtent(); blur.radius = 5
        guard let output = blur.outputImage, let made = context.createCGImage(output, from: picture.extent) else { return nil }
        return UIImage(cgImage: made)
    }
    /// iOS finds the subject on the device; nothing is sent anywhere.
    static func subject(_ image: UIImage) -> StrataSubject? {
        guard #available(iOS 17.0, *), let picture = fitted(image, longest: 1600) else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: picture)
        guard (try? handler.perform([request])) != nil, let result = request.results?.first, !result.allInstances.isEmpty,
              let buffer = try? result.generateMaskedImage(ofInstances: result.allInstances, from: handler, croppedToInstancesExtent: false) else { return nil }
        let cut = CIImage(cvPixelBuffer: buffer)
        guard let made = context.createCGImage(cut, from: cut.extent) else { return nil }
        let side = StrataSubject.side
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let small = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            small.interpolationQuality = .medium
            small.draw(made, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        let covered = (0..<(side * side)).map { pixels[$0 * 4 + 3] > 127 }
        let subject = StrataSubject(image: UIImage(cgImage: made), covered: covered)
        // A speck, or nearly everything, leaves nothing to stand behind.
        return (0.03...0.8).contains(subject.part) ? subject : nil
    }
}

// MARK: Where the name goes

/// One name, as large as the free part of the screen allows.
struct StrataNameSpot: Equatable {
    var lines: [String]
    var size: CGFloat
    var rect: CGRect

    /// Whole, or in two lines at the space nearest to its middle.
    static func splits(_ text: String) -> [[String]] {
        let words = text.split(separator: " ").map(String.init)
        guard words.count > 1 else { return [[text]] }
        var best = 1, gap = Int.max
        for cut in 1..<words.count {
            let first = words[..<cut].joined(separator: " ").count, second = words[cut...].joined(separator: " ").count
            if abs(first - second) < gap { best = cut; gap = abs(first - second) }
        }
        return [[words.joined(separator: " ")], [words[..<best].joined(separator: " "), words[best...].joined(separator: " ")]]
    }
    /// `coverage` tells how much of a place the picture's subject covers: a little lets the name pass behind it, a lot would hide it.
    @MainActor static func find(_ name: StrataHomeName, area: CGRect, blocked: [CGRect], coverage: ((CGRect) -> Double)?) -> StrataNameSpot? {
        guard area.width > 60, area.height > 40 else { return nil }
        var best: StrataNameSpot?, top = -Double.infinity
        for lines in splits(name.shownText) {
            let unit = lines.map { name.sceneWidth($0, size: 100) }.max().map { $0 / 100 } ?? 1
            for part in [0.94, 0.8, 0.66, 0.54, 0.42, 0.32] as [CGFloat] {
                let wide = area.width * part * CGFloat(min(1.5, name.size)) / max(0.1, unit), tall = area.height * 0.4 / CGFloat(lines.count)
                let size = min(wide, tall, 230, area.width * 0.98 / max(0.1, unit))
                guard size >= 18 else { continue }
                let need = CGSize(width: unit * size + size * 0.3, height: size * (CGFloat(lines.count) * 0.95 + 0.4))
                guard need.width <= area.width, need.height <= area.height else { continue }
                for column in 0...4 {
                    for row in 0...10 {
                        let x = area.minX + (area.width - need.width) * CGFloat(column) / 4, y = area.minY + (area.height - need.height) * CGFloat(row) / 10
                        let rect = CGRect(origin: CGPoint(x: x, y: y), size: need)
                        if blocked.contains(where: { $0.intersects(rect) }) { continue }
                        let aside: Double = abs(Double(column) - 2) * 0.03, low: Double = abs(Double(row) - 3) * 0.012
                        var score: Double = Double(size) / 164 - aside - low
                        if let coverage {
                            let covered = coverage(rect)
                            if covered > 0.5 { score -= 2 } else if covered > 0.05 { score += 0.5 * (1 - abs(covered - 0.22) / 0.28) }
                        }
                        if score > top { top = score; best = StrataNameSpot(lines: lines, size: size, rect: rect) }
                    }
                }
            }
        }
        return best
    }
}
extension StrataHomeName {
    /// Heavier than in the classic look: these letters are large, and part of the picture.
    func sceneFont(_ size: CGFloat) -> UIFont {
        if let family = font.family, let named = UIFont(name: family, size: size) { return named }
        let weight: UIFont.Weight = font == .light ? .thin : font == .serif ? .bold : .heavy
        let design: UIFontDescriptor.SystemDesign = font == .serif ? .serif : font == .mono ? .monospaced : font == .rounded ? .rounded : .default
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        return base.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: size) } ?? base
    }
    /// Joined scripts fall apart when their letters are spaced.
    func sceneKern(_ size: CGFloat) -> CGFloat { pieces.count > 1 ? size * CGFloat(spacing - 0.07) * 0.6 : 0 }
    func sceneWidth(_ text: String, size: CGFloat) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: sceneFont(size), .kern: sceneKern(size)]).width
    }
}

// MARK: Drawing

/// The letters themselves. Everything is drawn only inside `rect`, a part of `canvas`.
struct StrataSceneLetters: View {
    let name: StrataHomeName
    let spot: StrataNameSpot
    let canvas: CGSize
    var tint: [Color]? = nil
    var picture: StrataNamePicture? = nil
    var soft: UIImage? = nil
    var subject: StrataSubject? = nil
    /// Seconds since the name appeared; nil keeps it still.
    var time: Double? = nil

    private var size: CGFloat { spot.size }
    private var edge: CGFloat { max(0.7, size * 0.014) }
    private var style: StrataHomeName.Style { name.style == .depth && subject == nil ? .glass : name.style }
    private var drift: CGSize {
        guard let time else { return .zero }
        let x: Double = sin(time * 0.17) * 0.035, y: Double = sin(time * 0.11 + 1) * 0.02
        return CGSize(width: size * CGFloat(x), height: size * CGFloat(y))
    }
    private var letters: some View {
        let font = Font(name.sceneFont(size) as CTFont), kern = name.sceneKern(size)
        return VStack(spacing: -size * 0.24) {
            ForEach(spot.lines.indices, id: \.self) { index in Text(spot.lines[index]).font(font).kerning(kern).lineLimit(1).fixedSize() }
        }
        .frame(width: spot.rect.width, height: spot.rect.height)
        .offset(drift)
    }
    /// The same part of the picture that lies behind the letters.
    private func behind(_ image: UIImage) -> some View {
        Image(uiImage: image).resizable().scaledToFill()
            .frame(width: canvas.width, height: canvas.height).clipped()
            .offset(x: -spot.rect.minX, y: -spot.rect.minY)
            .frame(width: spot.rect.width, height: spot.rect.height, alignment: .topLeading).clipped()
    }
    /// Only the edge of the letters that faces one way.
    private func rim(_ color: Color, _ x: CGFloat, _ y: CGFloat) -> some View {
        ZStack {
            letters.foregroundStyle(color)
            letters.offset(x: x, y: y).blendMode(.destinationOut)
        }.compositingGroup()
    }
    private var colors: [Color] {
        name.finish == .match ? [.white, Color(white: 0.9)] : name.colors(tint)
    }
    private var glow: [Color] {
        let own = name.finish == .match ? tint ?? [.white, .cyan] : name.colors(tint)
        return own.isEmpty ? [.white] : own
    }
    /// A band of light that passes now and then.
    @ViewBuilder private var sweep: some View {
        if let time {
            let place = (time / 8).truncatingRemainder(dividingBy: 1) * 2.4 - 0.7
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white.opacity(0.6), location: 0.5), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing)
                .frame(width: spot.rect.width * 0.3, height: spot.rect.height * 2.4)
                .rotationEffect(.degrees(18))
                .position(x: spot.rect.width * CGFloat(place), y: spot.rect.height / 2)
                .mask(letters).blendMode(.plusLighter)
        }
    }

    var body: some View {
        ZStack {
            switch style {
            case .depth: depth
            case .light: light
            case .engraved: engraved
            default: glass
            }
        }
        .frame(width: spot.rect.width, height: spot.rect.height)
        .opacity(min(1, name.strength))
        .position(x: spot.rect.midX, y: spot.rect.midY)
    }
    /// Between the picture's background and its subject, which throws a soft shadow on it.
    @ViewBuilder private var depth: some View {
        letters.foregroundStyle(Color.black.opacity(0.4)).blur(radius: size * 0.09).offset(y: size * 0.04)
        letters.foregroundStyle(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
        if name.finish == .match, let own = tint?.first {
            letters.foregroundStyle(LinearGradient(colors: [own.opacity(0.05), own.opacity(0.5)], startPoint: .top, endPoint: .bottom))
        }
        rim(.white.opacity(0.7), edge, edge)
        sweep
        if let subject {
            behind(subject.image).colorMultiply(.black).blur(radius: size * 0.08).opacity(0.5).mask(letters)
            behind(subject.image).colorMultiply(Color(white: 1 - (picture?.shade ?? 0)))
        }
    }
    /// Thick clear glass: the picture inside is larger and softer, with light on one edge and shade on the other.
    @ViewBuilder private var glass: some View {
        letters.foregroundStyle(Color.black.opacity(0.32)).blur(radius: size * 0.1).offset(y: size * 0.05)
        if let soft { behind(soft).scaleEffect(1.18).saturation(1.35).brightness(0.1).mask(letters) }
        letters.foregroundStyle(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.08), .white.opacity(0.2)], startPoint: .top, endPoint: .bottom))
        rim(.black.opacity(0.32), -edge * 1.4, -edge * 1.6)
        rim(.white.opacity(0.95), edge, edge * 1.2)
        sweep
    }
    /// Lit from inside in the picture's own colours. The light wanders slowly.
    @ViewBuilder private var light: some View {
        let turn = time ?? 2
        let center = UnitPoint(x: 0.5 + 0.42 * sin(turn * 0.35), y: 0.45 + 0.2 * cos(turn * 0.27))
        let near = glow.first ?? .white, far = glow.last ?? near
        letters.foregroundStyle(LinearGradient(colors: glow, startPoint: .leading, endPoint: .trailing)).blur(radius: size * 0.2).opacity(0.75)
        letters.foregroundStyle(LinearGradient(colors: glow, startPoint: .leading, endPoint: .trailing)).blur(radius: size * 0.05).opacity(0.6)
        letters.foregroundStyle(Color(white: 0.08).opacity(0.45))
        letters.foregroundStyle(RadialGradient(colors: [.white, near, far.opacity(0.55)], center: center, startRadius: 0, endRadius: spot.rect.width * 0.6))
        rim(.white.opacity(0.75), edge * 0.8, edge * 0.8)
    }
    /// Cut into the picture: darker inside, a shadow under the upper edge and light on the lower one.
    @ViewBuilder private var engraved: some View {
        letters.foregroundStyle(Color.white.opacity(0.5)).offset(x: edge * 0.8, y: edge * 1.1)
        if let picture { behind(picture.image).colorMultiply(Color(white: 0.42 * (1 - picture.shade))).mask(letters) }
        else { letters.foregroundStyle(Color.black.opacity(0.42)) }
        rim(.black.opacity(0.75), edge * 3, edge * 3.6).blur(radius: edge * 1.3).mask(letters)
    }
}

/// Uncovers the name from one side with a soft edge.
private struct StrataReveal: AnimatableModifier {
    var progress: Double
    var animatableData: Double { get { progress } set { progress = newValue } }
    func body(content: Content) -> some View {
        let front = progress * 1.5
        let from = Gradient.Stop(color: .black, location: CGFloat(max(0, min(1, front - 0.5))))
        let to = Gradient.Stop(color: front >= 1.5 ? .black : .clear, location: CGFloat(max(0, min(1, front))))
        return content.mask(LinearGradient(stops: [from, to], startPoint: .leading, endPoint: .trailing))
    }
}

/// One large name that belongs to the picture. It keeps clear of the controls, moves with every new game and never stays in one place for ever.
private struct StrataSceneName: View {
    let name: StrataHomeName
    let tint: [Color]?
    let picture: StrataNamePicture?
    let playing: Bool
    let avoidsControls: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var probe = StrataProbe()
    @State private var shown: Shown?
    @State private var visible = false
    @State private var reveal = 0.0
    /// What was ready when the name appeared, so nothing changes under it.
    private struct Shown { var spot: StrataNameSpot; var canvas: CGSize; var picture: StrataNamePicture?; var soft: UIImage?; var subject: StrataSubject?; var start: Date }
    private struct Trigger: Equatable { let name: StrataHomeName; let playing: Bool; let picture: String? }

    var body: some View {
        ZStack {
            StrataProbeView(probe: probe)
            if let shown {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || !visible)) { context in
                    StrataSceneLetters(name: name, spot: shown.spot, canvas: shown.canvas, tint: tint, picture: shown.picture, soft: shown.soft, subject: shown.subject,
                                       time: reduceMotion ? nil : max(0, context.date.timeIntervalSince(shown.start)))
                }
                .modifier(StrataReveal(progress: reveal))
                .opacity(visible ? 1 : 0)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: Trigger(name: name, playing: playing, picture: picture?.id)) { await run() }
    }

    private var stay: Double {
        switch name.frequency { case .rarely: return 9; case .sometimes: return 16; case .often: return 26; case .always: return 50 }
    }
    private var rest: Double {
        switch name.frequency { case .rarely: return 40; case .sometimes: return 14; case .often: return 5; case .always: return 0.4 }
    }
    private func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
    private func occupied() -> [CGRect] {
        guard avoidsControls, let view = probe.view, let window = view.window else { return [] }
        return StrataOccupied.rects(in: window).map { view.convert($0, from: nil) }
    }
    private func hide(_ seconds: Double) async {
        guard visible else { return }
        withAnimation(.easeInOut(duration: seconds)) { visible = false }
        await pause(seconds)
    }
    private func run() async {
        await hide(0.35)
        guard !Task.isCancelled else { return }
        shown = nil
        guard playing, !name.text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        // Games that are only passed over cost nothing.
        await pause(avoidsControls ? 1.1 : 0.25)
        guard !Task.isCancelled else { return }
        var soft: UIImage?, subject: StrataSubject?
        if let picture {
            if name.style == .depth { subject = await StrataNameArt.subject(picture) }
            if name.style == .glass || name.style == .depth && subject == nil { soft = await StrataNameArt.soft(picture) }
        }
        while !Task.isCancelled {
            guard let view = probe.view, let window = view.window, let spot = find(view, window, subject) else { await pause(1); continue }
            reveal = reduceMotion ? 1 : 0
            shown = Shown(spot: spot, canvas: view.bounds.size, picture: picture, soft: soft, subject: subject, start: Date())
            await pause(0.05)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.8)) { visible = true }
            if !reduceMotion { withAnimation(.easeInOut(duration: 1.7)) { reveal = 1 } }
            let until = Date().addingTimeInterval(stay), canvas = view.bounds.size
            var covered = false
            while !Task.isCancelled, Date() < until, !covered {
                await pause(0.3)
                covered = canvas != view.bounds.size || occupied().contains { $0.intersects(spot.rect) }
            }
            guard !Task.isCancelled else { return }
            await hide(covered ? 0.35 : 0.9)
            await pause(covered ? 0.4 : rest)
        }
    }
    private func find(_ view: UIView, _ window: UIWindow, _ subject: StrataSubject?) -> StrataNameSpot? {
        let safe = avoidsControls ? window.safeAreaInsets : .zero, canvas = view.bounds.size
        let area = view.bounds.inset(by: safe).insetBy(dx: 10, dy: 8)
        return StrataNameSpot.find(name, area: area, blocked: occupied(), coverage: subject.map { subject in { subject.coverage($0, canvas: canvas) } })
    }
}
