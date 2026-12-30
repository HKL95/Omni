import SwiftUI
import UIKit
import MetalKit
import CoreText

extension StrataHomeName {
    /// One line of the name, as it is drawn. The space after the last letter doesn't count.
    func line(_ text: String, size: CGFloat) -> CTLine {
        let string = NSMutableAttributedString(string: text, attributes: [.font: display(size), NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true])
        let last = text.isEmpty ? 0 : (text as NSString).rangeOfComposedCharacterSequence(at: (text as NSString).length - 1).location
        if pieces.count > 1, spacing > 0, last > 0 { string.addAttribute(.kern, value: size * CGFloat(spacing), range: NSRange(location: 0, length: last)) }
        return CTLineCreateWithAttributedString(string)
    }
    /// What the letters really cover, which in a decorative font differs a lot from its line height.
    func ink(_ text: String) -> CGRect {
        let bounds = CTLineGetBoundsWithOptions(line(text, size: 200), .useGlyphPathBounds)
        guard !bounds.isNull, !bounds.isInfinite, bounds.width > 0 else { return .zero }
        return CGRect(x: bounds.minX / 200, y: bounds.minY / 200, width: bounds.width / 200, height: bounds.height / 200)
    }
}

/// Draws the home name into the picture behind it: the letters have shape, bend and mirror the picture,
/// throw shadows on it and take its light. Compiled on the iPhone, like the background effects.
@MainActor final class StrataInkRenderer: NSObject, MTKViewDelegate {
    struct Job: Equatable {
        let name: StrataHomeName, block: StrataNameLayout.Block, rect: CGRect, size: CGSize, leading: Bool, shade: Double
        let picture: UIImage?, figure: UIImage?
        let colors: [SIMD3<Float>]
        static func == (a: Self, b: Self) -> Bool {
            a.name == b.name && a.block == b.block && a.rect == b.rect && a.size == b.size && a.leading == b.leading && a.shade == b.shade && a.picture === b.picture && a.figure === b.figure && a.colors == b.colors
        }
        var unit: CGFloat { max(1, CGFloat(block.lines.map(\.size).max() ?? 0) * rect.width) }
        var margin: CGFloat { unit * 0.55 }
        /// Room for shadows and glow.
        var region: CGRect { rect.insetBy(dx: -margin, dy: -margin) }
        var style: Float { Float(max(1, name.mask)) }
    }
    /// How far the name wanders, in points, so it never stands quite still.
    static let drift: CGFloat = 6
    static let device = StrataBackdropRenderer.device
    private static let commands = device?.makeCommandQueue()
    nonisolated private static let work = DispatchQueue(label: "omni.name.ink", qos: .userInitiated)
    private static var pipeline: MTLRenderPipelineState?
    private static var waiting: [() -> Void] = []
    private static var started = false
    private(set) static var failed = device == nil

    static func prepare(_ ready: @escaping () -> Void) {
        if pipeline != nil || failed { ready(); return }
        waiting.append(ready)
        guard !started, let device else { return }
        started = true
        work.async {
            var result: MTLRenderPipelineState?
            do {
                let library = try device.makeLibrary(source: StrataInkShader.source, options: nil)
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "ink_vertex")
                descriptor.fragmentFunction = library.makeFunction(name: "ink_fragment")
                descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
                result = try device.makeRenderPipelineState(descriptor: descriptor)
            } catch { NSLog("[Omni] home name effect unavailable: %@", error.localizedDescription) }
            DispatchQueue.main.async {
                pipeline = result
                failed = result == nil
                let all = waiting
                waiting = []
                all.forEach { $0() }
            }
        }
    }

    weak var view: MTKView?
    /// Appears slowly, then moves a little. Off for samples and the widget.
    var live = false
    private var job: Job?
    private var wanted: Job?
    private var field: MTLTexture?, picture: MTLTexture?, figure: MTLTexture?
    private var began: CFTimeInterval = 0
    private static let empty: MTLTexture? = {
        let texture = device?.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false))
        texture?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: 4), bytesPerRow: 4)
        return texture
    }()

    func show(_ next: Job) {
        guard next != wanted, let device = Self.device, let commands = Self.commands else { return }
        wanted = next
        Self.work.async { [weak self] in
            let field = StrataInkTextures.field(next, device: device)
            let picture = next.picture.flatMap { StrataInkTextures.picture($0, device: device, commands: commands) }
            let figure = next.figure.flatMap { StrataInkTextures.picture($0, device: device, commands: commands) }
            DispatchQueue.main.async {
                guard let self, self.wanted == next, let field else { return }
                // A new name arrives; one that is only adjusted stays.
                if self.job == nil { self.began = CACurrentMediaTime() }
                self.job = next; self.field = field; self.picture = picture; self.figure = figure
                self.refresh()
            }
        }
    }
    func refresh() {
        guard let view else { return }
        let moves = live && job != nil && Self.pipeline != nil
        view.enableSetNeedsDisplay = !moves
        view.isPaused = !moves
        if !moves { view.setNeedsDisplay() }
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        guard let pipeline = Self.pipeline, let job, let field, view.bounds.width > 1, view.drawableSize.width > 1, let empty = Self.empty,
              let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let buffer = Self.commands?.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let time = live ? CACurrentMediaTime() - began : 0
        let away = live ? CGPoint(x: Self.drift * 0.8 * sin(time * 0.21), y: Self.drift * 0.4 * sin(time * 0.16)) : .zero
        let region = job.region.offsetBy(dx: away.x, dy: away.y), origin = job.region.insetBy(dx: -Self.drift, dy: -Self.drift).origin
        let shown = live ? min(1, time / 2.4) : 1, reveal = 1.4 * shown * shown * (3 - 2 * shown)
        // A band of light passes every twelve seconds.
        let turn = (time - 3).truncatingRemainder(dividingBy: 12), glint = live && time > 3 && turn < 2.6 ? -0.5 + turn / 2.6 * 2.1 : -2
        let ratio = picture.map { Float($0.width) / Float(max(1, $0.height)) } ?? 1
        var values: [SIMD4<Float>] = [
            SIMD4(Float(region.minX), Float(region.minY), Float(region.width), Float(region.height)),
            SIMD4(Float(job.size.width), Float(job.size.height), ratio, picture == nil ? 0 : 1),
            SIMD4(job.style, Float(job.unit), Float(time.truncatingRemainder(dividingBy: 3600)), Float(job.shade)),
            SIMD4(Float(min(1, 0.55 + 0.45 * job.name.strength)), Float(reveal), Float(glint), figure == nil ? 0 : 1),
            SIMD4(0, 0, job.name.finish == .match ? 0 : 1, Float(job.margin))
        ]
        for color in job.colors { values.append(SIMD4(color.x, color.y, color.z, 1)) }
        values.append(SIMD4(Float(origin.x), Float(origin.y), Float(view.drawableSize.width / view.bounds.width), 0))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(values, length: MemoryLayout<SIMD4<Float>>.stride * values.count, index: 0)
        encoder.setFragmentTexture(picture ?? empty, index: 0)
        encoder.setFragmentTexture(field, index: 1)
        encoder.setFragmentTexture(figure ?? empty, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

/// Made away from the main thread, one after the other, so samples of the same picture share it.
private enum StrataInkTextures {
    final class Entry {
        weak var image: UIImage?
        let texture: MTLTexture
        init(_ image: UIImage, _ texture: MTLTexture) { self.image = image; self.texture = texture }
    }
    private static let cache: NSCache<NSNumber, Entry> = { let cache = NSCache<NSNumber, Entry>(); cache.totalCostLimit = 36 * 1024 * 1024; return cache }()

    /// With smaller copies, for soft reflections.
    static func picture(_ image: UIImage, device: MTLDevice, commands: MTLCommandQueue) -> MTLTexture? {
        let key = NSNumber(value: ObjectIdentifier(image).hashValue)
        if let known = cache.object(forKey: key), known.image === image { return known.texture }
        let still = image.images?.first ?? image, longest = max(still.size.width, still.size.height)
        guard longest > 0 else { return nil }
        let part = min(still.scale, 1280 / longest)
        let width = max(1, Int(still.size.width * part)), height = max(1, Int(still.size.height * part))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        upright(context, height) { still.draw(in: CGRect(x: 0, y: 0, width: width, height: height)) }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: true)
        descriptor.usage = .shaderRead
        guard let bytes = context.data, let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 4)
        if texture.mipmapLevelCount > 1 {
            guard let buffer = commands.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder() else { return nil }
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            buffer.commit()
        }
        cache.setObject(Entry(image, texture), forKey: key, cost: width * height * 5)
        return texture
    }
    /// UIKit's way up.
    private static func upright(_ context: CGContext, _ height: Int, _ draw: () -> Void) {
        context.translateBy(x: 0, y: CGFloat(height)); context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context); draw(); UIGraphicsPopContext()
    }
    /// The letters, and how far each point is from their edge.
    static func field(_ job: StrataInkRenderer.Job, device: MTLDevice) -> MTLTexture? {
        let region = job.region
        guard region.width > 1, region.height > 1 else { return nil }
        let scale = min(2, 1800 / region.width, (1_100_000 / (region.width * region.height)).squareRoot())
        let width = max(2, Int(region.width * scale)), height = max(2, Int(region.height * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 0, alpha: 1); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(gray: 1, alpha: 1)
        context.scaleBy(x: CGFloat(width) / region.width, y: CGFloat(height) / region.height)
        var top = job.margin
        for line in job.block.lines {
            let size = CGFloat(line.size) * job.rect.width, tall = CGFloat(line.height) * job.rect.width
            let text = job.name.line(line.text, size: size), ink = CTLineGetBoundsWithOptions(text, .useGlyphPathBounds)
            if !ink.isNull, !ink.isInfinite {
                let left = job.leading ? job.margin : job.margin + (job.rect.width - ink.width) / 2
                // Core Graphics counts from the bottom.
                context.textPosition = CGPoint(x: left - ink.minX, y: region.height - top - tall / 2 - ink.midY)
                CTLineDraw(text, context)
            }
            top += tall
        }
        guard let bytes = context.data else { return nil }
        let cover = Array(UnsafeBufferPointer(start: bytes.assumingMemoryBound(to: UInt8.self), count: width * height))
        let away = StrataNameField.distances(cover, width: width, height: height), unit = Float(job.unit * scale)
        var pairs = [Int16](repeating: 0, count: width * height * 2)
        for index in cover.indices {
            pairs[index * 2] = Int16(Float(cover[index]) / 255 * 32767)
            pairs[index * 2 + 1] = Int16(max(-1, min(1, away[index] / unit)) * 32767)
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Snorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pairs, bytesPerRow: width * 4)
        return texture
    }
}

private struct StrataInkSurface: UIViewRepresentable {
    let job: StrataInkRenderer.Job
    let live: Bool
    final class Surface: MTKView {
        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0, bounds.height > 0 else { return }
            let factor = min(2, window?.screen.scale ?? 2, 1900 / max(bounds.width, bounds.height))
            let size = CGSize(width: max(1, (bounds.width * factor).rounded()), height: max(1, (bounds.height * factor).rounded()))
            if drawableSize != size { drawableSize = size }
            if isPaused { setNeedsDisplay() }
        }
    }
    func makeCoordinator() -> StrataInkRenderer { StrataInkRenderer() }
    func makeUIView(context: Context) -> Surface {
        let view = Surface(frame: .zero, device: StrataInkRenderer.device), renderer = context.coordinator
        view.autoResizeDrawable = false
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 15 : 30
        view.isUserInteractionEnabled = false
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.delegate = renderer
        renderer.view = view
        StrataInkRenderer.prepare { [weak renderer] in renderer?.refresh() }
        return view
    }
    func updateUIView(_ view: Surface, context: Context) {
        context.coordinator.live = live
        context.coordinator.show(job)
        // Several effects on top of each other are drawn less often, to stay cool.
        view.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled || Int(job.style).nonzeroBitCount > 2 ? 15 : 30
        context.coordinator.refresh()
    }
    static func dismantleUIView(_ view: Surface, coordinator: StrataInkRenderer) { view.isPaused = true; view.delegate = nil }
}

/// The name in its place, over the picture that is already there.
struct StrataNameInk: View {
    let name: StrataHomeName
    let block: StrataNameLayout.Block
    let rect: CGRect
    /// The space the picture fills.
    let size: CGSize
    var tint: [Color]? = nil
    var picture: UIImage? = nil
    var figure: UIImage? = nil
    var shade: Double = 0
    var leading = false
    var live = false
    @State private var plain = false

    private var job: StrataInkRenderer.Job {
        .init(name: name, block: block, rect: rect, size: size, leading: leading, shade: shade, picture: picture, figure: figure, colors: Self.three(name.colors(tint)))
    }
    var body: some View {
        if plain || !name.titled { StrataNamePlain(name: name, block: block, rect: rect, tint: tint, leading: leading) }
        else {
            let job = self.job, room = job.region.insetBy(dx: -StrataInkRenderer.drift, dy: -StrataInkRenderer.drift)
            StrataInkSurface(job: job, live: live).frame(width: room.width, height: room.height).position(x: room.midX, y: room.midY)
                .allowsHitTesting(false).onAppear { StrataInkRenderer.prepare { plain = StrataInkRenderer.failed } }
        }
    }
    /// Top, middle and foot of the letters.
    private static func three(_ colors: [Color]) -> [SIMD3<Float>] {
        let all = colors.map { color -> SIMD3<Float> in
            var red: CGFloat = 1, green: CGFloat = 1, blue: CGFloat = 1, alpha: CGFloat = 1
            UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            return SIMD3(Float(min(1, max(0, red))), Float(min(1, max(0, green))), Float(min(1, max(0, blue))))
        }
        guard let first = all.first, let last = all.last else { return Array(repeating: SIMD3(1, 1, 1), count: 3) }
        return [first, all.count > 2 ? all[all.count / 2] : (first + last) / 2, last]
    }
}
