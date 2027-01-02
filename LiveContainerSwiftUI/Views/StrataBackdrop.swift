import SwiftUI
import MetalKit

/// How an interface's background looks: the game's own artwork, or a live effect drawn on the GPU.
struct StrataLook: Codable, Equatable {
    enum Style: String, Codable, CaseIterable, Identifiable {
        case artwork, flow, water, silk, glass, aurora, dust
        /// Chosen for each game from its picture and colours.
        case smart
        /// As offered to the user.
        static let choices: [Self] = [.smart, .artwork, .flow, .water, .silk, .glass, .aurora, .dust]
        var id: String { rawValue }
        var title: String {
            switch self {
            case .artwork: return "Game artwork"
            case .flow: return "Liquid gradient"
            case .water: return "Water"
            case .silk: return "Silk"
            case .glass: return "Fluted glass"
            case .aurora: return "Aurora"
            case .dust: return "Stardust"
            case .smart: return "Smart"
            }
        }
        var index: Float { Float((Self.allCases.firstIndex(of: self) ?? 1) - 1) }
    }
    enum Palette: String, Codable, CaseIterable, Identifiable {
        case game, midnight, gold, ocean, emerald, rose, violet, sunset, graphite
        var id: String { rawValue }
        var title: String { self == .game ? "Game colours" : rawValue.capitalized }
        /// Deep, middle and highlight colours.
        var colors: [SIMD3<Float>] {
            switch self {
            case .game, .midnight: return [SIMD3(0.02, 0.04, 0.12), SIMD3(0.10, 0.20, 0.52), SIMD3(0.55, 0.75, 1.0)]
            case .gold: return [SIMD3(0.05, 0.035, 0.02), SIMD3(0.36, 0.23, 0.08), SIMD3(1.0, 0.82, 0.48)]
            case .ocean: return [SIMD3(0.0, 0.06, 0.12), SIMD3(0.0, 0.32, 0.46), SIMD3(0.55, 0.95, 1.0)]
            case .emerald: return [SIMD3(0.01, 0.07, 0.06), SIMD3(0.02, 0.34, 0.28), SIMD3(0.55, 1.0, 0.80)]
            case .rose: return [SIMD3(0.08, 0.02, 0.07), SIMD3(0.46, 0.12, 0.30), SIMD3(1.0, 0.68, 0.76)]
            case .violet: return [SIMD3(0.05, 0.02, 0.13), SIMD3(0.30, 0.13, 0.58), SIMD3(0.82, 0.68, 1.0)]
            case .sunset: return [SIMD3(0.12, 0.03, 0.10), SIMD3(0.62, 0.20, 0.18), SIMD3(1.0, 0.76, 0.45)]
            case .graphite: return [SIMD3(0.03, 0.03, 0.035), SIMD3(0.19, 0.20, 0.22), SIMD3(0.88, 0.90, 0.95)]
            }
        }
    }
    enum Motion: String, Codable, CaseIterable, Identifiable {
        case still, calm, lively
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var speed: Double {
            switch self {
            case .still: return 0
            case .calm: return 1
            case .lively: return 2.2
            }
        }
    }
    var style: Style = .artwork
    var palette: Palette = .game
    var motion: Motion = .calm
    /// How strongly the game's artwork shows through a live effect.
    var artwork: Double = 0.35

    init(style: Style = .artwork, palette: Palette = .game) { self.style = style; self.palette = palette }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        style = (try? values.decode(Style.self, forKey: .style)) ?? .artwork
        palette = (try? values.decode(Palette.self, forKey: .palette)) ?? .game
        motion = (try? values.decode(Motion.self, forKey: .motion)) ?? .calm
        artwork = min(1, max(0, (try? values.decode(Double.self, forKey: .artwork)) ?? 0.35))
    }
}

/// One look for everything, plus any game's own.
@MainActor final class StrataLooks: ObservableObject {
    static let shared = StrataLooks()
    private struct Saved: Codable { var common = StrataLook(); var games: [String: StrataLook] = [:] }
    private static let key = "StrataLooks"
    @Published private var saved = Saved()
    private init() {
        guard let text = LCUtils.appGroupUserDefault.string(forKey: Self.key),
              let value = try? JSONDecoder().decode(Saved.self, from: Data(text.utf8)) else { return }
        saved = value
    }
    var common: StrataLook { saved.common }
    func own(_ key: String) -> StrataLook? { saved.games[key] }
    func look(for key: String?) -> StrataLook { key.flatMap { saved.games[$0] } ?? saved.common }
    /// What to draw behind a game. A video is never mixed with an effect: that looked like ghosting.
    func backdrop(_ app: LCAppModel?, video: Bool, store: LiveBoardArtworkStore) -> StrataLook {
        let key = app.map(liveBoardAppKey)
        var look = look(for: key)
        if look.style == .smart {
            if !video { return smart(look, app: app, store: store) }
            look.style = .artwork
            return look
        }
        if video, key.flatMap({ own($0) }).map({ $0.style == .artwork }) ?? true { look.style = .artwork }
        return look
    }
    /// The effect, colours and strength that suit this game's picture, or its icon when it has none.
    func smart(_ base: StrataLook, app: LCAppModel?, store: LiveBoardArtworkStore) -> StrataLook {
        var look = base
        look.style = .flow; look.palette = .game
        guard let app else { return look }
        let key = liveBoardAppKey(app), source = StrataGameColors.artworkSource(store, key: key)
        // Keeps the current effect while the next picture is still loading.
        if source.pending { return lastSmart.map { var last = $0; last.motion = base.motion; return last } ?? look }
        guard let image = source.image ?? LiveBoardIconStore.image(app, dark: false), let mood = mood(image, key: key) else { return look }
        look.style = StrataLook.Style(rawValue: mood.effect.rawValue) ?? .flow
        look.palette = mood.grey ? .graphite : .game
        look.artwork = source.image == nil ? 0 : mood.strength
        lastSmart = look
        return look
    }
    private var lastSmart: StrataLook?
    private var moods: [String: (image: ObjectIdentifier, mood: StrataPictureMood)] = [:]
    private func mood(_ image: UIImage, key: String) -> StrataPictureMood? {
        let id = ObjectIdentifier(image)
        if let known = moods[key], known.image == id { return known.mood }
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let picture = image.cgImage, let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let mood = StrataPictureMood(pixels: pixels, side: side) else { return nil }
        moods[key] = (image: id, mood: mood)
        return mood
    }
    /// `key` nil changes the common look; `look` nil makes a game follow the common look again.
    func set(_ look: StrataLook?, for key: String?) {
        if let key { saved.games[key] = look } else { saved.common = look ?? StrataLook() }
        guard let data = try? JSONEncoder().encode(saved) else { return }
        LCUtils.appGroupUserDefault.set(String(data: data, encoding: .utf8), forKey: Self.key)
    }
    /// Light versions of an effect's colours, for text that should belong to it.
    static func tint(_ colors: [SIMD3<Float>]?) -> [Color]? {
        guard let colors, colors.count == 3 else { return nil }
        // Typed step by step: some Xcodes give up working it out in one line.
        let base: SIMD3<Float> = colors[2]
        let soft: SIMD3<Float> = base * Float(0.35) + SIMD3<Float>(repeating: 0.65)
        let strong: SIMD3<Float> = base * Float(0.75) + SIMD3<Float>(repeating: 0.25)
        return [soft, strong].map { (c: SIMD3<Float>) -> Color in Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)) }
    }
    /// The colour of light for the name: the effect's own, or the game's when its picture is showing.
    static func nameTint(_ look: StrataLook, app: LCAppModel?, store: LiveBoardArtworkStore) -> [Color]? {
        var light = look
        if light.style == .artwork { light.palette = .game; if app == nil { return nil } }
        return tint(colors(light, app: app, store: store))
    }
    static func colors(_ look: StrataLook, app: LCAppModel?, store: LiveBoardArtworkStore) -> [SIMD3<Float>]? {
        guard look.palette == .game, let app else { return look.palette.colors }
        // nil while artwork is still decoding: the effect keeps its current colours.
        guard let pair = StrataGameColors.gradient(store, app: app), let first = pair.first else { return nil }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(first).getRed(&r, green: &g, blue: &b, alpha: &a)
        let vivid = SIMD3<Float>(Float(r), Float(g), Float(b))
        let white = SIMD3<Float>(repeating: 1)
        return [vivid * 0.14, vivid * 0.8, vivid * 0.6 + white * 0.4]
    }
}

/// A game's picture inside a live effect: it moves with the water, silk or glass instead of lying flat on top.
struct StrataBackdropPicture {
    let id: String
    let image: UIImage
    /// How much of the picture shows, 0 to 1.
    let strength: Double
}

/// A live effect, sized by its container. Shows a plain gradient until the GPU program is ready.
struct StrataBackdropView: View {
    let look: StrataLook
    let colors: [SIMD3<Float>]?
    var playing = true
    var picture: StrataBackdropPicture? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            LinearGradient(colors: fallback, startPoint: .topLeading, endPoint: .bottomTrailing)
            StrataMetalBackdrop(style: look.style == .artwork ? 0 : look.style.index, colors: colors, picture: picture,
                                speed: look.motion.speed, playing: playing && !reduceMotion && look.motion != .still, fades: playing && !reduceMotion)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
    private var fallback: [Color] {
        let list = colors ?? look.palette.colors
        return [list[1], list[0]].map { Color(red: Double($0.x), green: Double($0.y), blue: Double($0.z)) }
    }
}

private struct StrataMetalBackdrop: UIViewRepresentable {
    let style: Float
    let colors: [SIMD3<Float>]?
    let picture: StrataBackdropPicture?
    let speed: Double
    let playing: Bool
    /// A still effect also changes smoothly to the next game.
    let fades: Bool

    final class Surface: MTKView {
        /// Soft effects don't need every pixel: drawing fewer keeps the phone cool and the interface smooth.
        var detailed = false { didSet { if detailed != oldValue { setNeedsLayout() } } }
        override func layoutSubviews() {
            super.layoutSubviews()
            let longest = max(bounds.width, bounds.height)
            guard longest > 0 else { return }
            let factor = detailed ? min(2, 1280 / longest) : min(1.5, 960 / longest)
            let size = CGSize(width: max(1, (bounds.width * factor).rounded()), height: max(1, (bounds.height * factor).rounded()))
            if drawableSize != size { drawableSize = size }
            if isPaused { setNeedsDisplay() }
        }
    }

    func makeCoordinator() -> StrataBackdropRenderer { StrataBackdropRenderer() }
    func makeUIView(context: Context) -> Surface {
        let view = Surface(frame: .zero, device: StrataBackdropRenderer.device)
        view.autoResizeDrawable = false
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.preferredFramesPerSecond = 30
        view.isUserInteractionEnabled = false
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.delegate = context.coordinator
        context.coordinator.view = view
        StrataBackdropRenderer.prepare { [weak view] in view?.setNeedsDisplay() }
        return view
    }
    func updateUIView(_ view: Surface, context: Context) {
        let renderer = context.coordinator
        view.detailed = picture != nil
        renderer.speed = playing ? speed : 0
        renderer.playing = playing
        renderer.fades = fades
        renderer.show(style: style, colors: colors, picture: picture)
        renderer.refresh()
    }
    static func dismantleUIView(_ view: Surface, coordinator: StrataBackdropRenderer) { view.isPaused = true; view.delegate = nil }
}

/// Pictures copied to the GPU away from the main thread, so arriving at a game never stalls the animation.
@MainActor private enum StrataBackdropTextures {
    final class Entry {
        weak var image: UIImage?
        let texture: MTLTexture
        init(image: UIImage, texture: MTLTexture) { self.image = image; self.texture = texture }
    }
    private static let cache: NSCache<NSString, Entry> = {
        let cache = NSCache<NSString, Entry>(); cache.totalCostLimit = 40 * 1024 * 1024; return cache
    }()
    private static let queue = DispatchQueue(label: "Strata.Backdrop.Textures", qos: .userInitiated)
    static func ready(_ picture: StrataBackdropPicture) -> MTLTexture? {
        guard let entry = cache.object(forKey: picture.id as NSString), entry.image === picture.image else { return nil }
        return entry.texture
    }
    static func load(_ picture: StrataBackdropPicture, done: @escaping (MTLTexture?) -> Void) {
        guard let device = StrataBackdropRenderer.device else { done(nil); return }
        let image = picture.image, id = picture.id
        queue.async {
            let texture = make(image, device: device)
            DispatchQueue.main.async {
                if let texture { cache.setObject(Entry(image: image, texture: texture), forKey: id as NSString, cost: texture.width * texture.height * 4) }
                done(texture)
            }
        }
    }
    nonisolated private static func make(_ image: UIImage, device: MTLDevice) -> MTLTexture? {
        guard let source = image.cgImage else { return nil }
        let factor = min(1, 1280 / CGFloat(max(source.width, source.height)))
        let width = max(1, Int(CGFloat(source.width) * factor)), height = max(1, Int(CGFloat(source.height) * factor))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let bytes = context.data, let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 4)
        return texture
    }
}

@MainActor final class StrataBackdropRenderer: NSObject, MTKViewDelegate {
    static let device = MTLCreateSystemDefaultDevice()
    private static let queue = device?.makeCommandQueue()
    private static var pipeline: MTLRenderPipelineState?
    private static var waiting: [() -> Void]? = []
    private static var started = false

    /// Compiles the effect once, away from the main thread.
    static func prepare(_ ready: @escaping () -> Void) {
        if pipeline != nil { ready(); return }
        waiting?.append(ready)
        guard !started, let device else { return }
        started = true
        DispatchQueue.global(qos: .userInitiated).async {
            var result: MTLRenderPipelineState?
            do {
                let library = try device.makeLibrary(source: StrataBackdropShader.source, options: nil)
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "st_vertex")
                descriptor.fragmentFunction = library.makeFunction(name: "st_fragment")
                descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
                result = try device.makeRenderPipelineState(descriptor: descriptor)
            } catch { NSLog("[Strata] background effect unavailable: %@", error.localizedDescription) }
            DispatchQueue.main.async {
                pipeline = result
                waiting?.forEach { $0() }
                waiting = nil
            }
        }
    }

    /// Everything one game shows. Effect, colours and picture always change together, as one image into the next.
    private struct Scene {
        var style: Float
        var picture: String?
        var texture: MTLTexture?
        var strength: Float
        var strengthGoal: Float
        var colors: [SIMD3<Float>]
        var colorGoal: [SIMD3<Float>]
        var aspect: Float { texture.map { Float($0.width) / Float(max(1, $0.height)) } ?? 1 }
        mutating func ease(_ amount: Float) {
            for index in colors.indices { colors[index] += (colorGoal[index] - colors[index]) * amount }
            strength += (strengthGoal - strength) * amount
        }
    }
    weak var view: MTKView?
    var speed = 1.0
    var playing = false
    var fades = true
    private var current: Scene?
    private var incoming: Scene?
    private var queued: Scene?
    private var blend: Float = 0
    private var kind: Float = 0
    private var requested: String?
    private var colors = StrataLook.Palette.midnight.colors
    private var time = 40.0
    private var last: CFTimeInterval?
    private static let empty: MTLTexture? = {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        let texture = device?.makeTexture(descriptor: descriptor)
        texture?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: 4), bytesPerRow: 4)
        return texture
    }()

    func show(style: Float, colors next: [SIMD3<Float>]?, picture: StrataBackdropPicture?) {
        if let next, next.count == 3 { colors = next }
        let name = "\(style)|" + (picture?.id ?? "")
        requested = name
        let strength = Float(picture?.strength ?? 0), colors = colors
        func commit(_ texture: MTLTexture?) {
            enter(Scene(style: style, picture: picture?.id, texture: texture, strength: texture == nil ? 0 : strength, strengthGoal: texture == nil ? 0 : strength, colors: colors, colorGoal: colors))
        }
        guard let picture else { commit(nil); return }
        if let texture = StrataBackdropTextures.ready(picture) { commit(texture); return }
        // The picture on screen stays until the next one is ready.
        StrataBackdropTextures.load(picture) { [weak self] texture in
            guard let self, self.requested == name else { return }
            commit(texture)
            self.refresh()
        }
    }
    private func same(_ a: Scene, _ b: Scene) -> Bool { a.style == b.style && a.picture == b.picture && a.texture === b.texture }
    private func enter(_ scene: Scene) {
        func adjust(_ old: Scene) -> Scene { var value = old; value.colorGoal = scene.colorGoal; value.strengthGoal = scene.strengthGoal; return value }
        guard let current, fades else { self.current = scene; incoming = nil; queued = nil; blend = 0; return }
        if let incoming {
            if same(incoming, scene) { self.incoming = adjust(incoming); queued = nil } else { queued = scene }
        } else if same(current, scene) { self.current = adjust(current) } else { begin(scene) }
    }
    private func begin(_ scene: Scene) {
        incoming = scene; blend = 0
        switch StrataArtworkTransition.current { case .fade: kind = 0; case .zoom: kind = 1; case .slide: kind = 2 }
    }
    /// Still effects only draw while something changes.
    func refresh() {
        guard let view else { return }
        let moving = playing || incoming != nil
        if moving && view.isPaused { last = nil }
        view.enableSetNeedsDisplay = !moving
        view.isPaused = !moving
        if !moving { view.setNeedsDisplay() }
    }
    private func advance(_ step: Double) {
        time = (time + step * speed).truncatingRemainder(dividingBy: 3600)
        let pull = playing ? Float(1 - exp(-step * 4)) : 1
        current?.ease(pull); incoming?.ease(pull)
        guard let incoming else { return }
        // A newer choice doesn't cut in: the change under way finishes faster, then the newest follows.
        blend += Float(step / (queued == nil ? 0.85 : 0.3))
        guard blend >= 1 else { return }
        current = incoming; self.incoming = nil; blend = 0
        if let next = queued { queued = nil; begin(next) }
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        guard let pipeline = Self.pipeline, view.drawableSize.width > 1, view.drawableSize.height > 1 else { return }
        let now = CACurrentMediaTime()
        advance(view.isPaused ? 0 : min(0.05, now - (last ?? now)))
        last = now
        guard let old = current, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let buffer = Self.queue?.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let new = incoming ?? old
        let eased = incoming == nil ? 1 : blend * blend * (3 - 2 * blend)
        let aspect = Float(view.drawableSize.width / view.drawableSize.height)
        var values: [SIMD4<Float>] = [SIMD4(aspect, Float(time), old.style, new.style), SIMD4(eased, old.strength, new.strength, kind), SIMD4(old.aspect, new.aspect, 0, 0)]
        for color in old.colors + new.colors { values.append(SIMD4(color.x, color.y, color.z, 1)) }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(values, length: MemoryLayout<SIMD4<Float>>.stride * values.count, index: 0)
        encoder.setFragmentTexture(old.texture ?? Self.empty, index: 0)
        encoder.setFragmentTexture(new.texture ?? Self.empty, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
        if incoming == nil && !playing && !view.isPaused { DispatchQueue.main.async { [weak self] in self?.refresh() } }
    }
}

/// Compiled on the device, so the build machine needs no Metal toolchain.
private enum StrataBackdropShader {
    static let source = """
#include <metal_stdlib>
using namespace metal;
float st_hash(float2 p) {
    float3 q = fract(float3(p.x, p.y, p.x) * 0.1031);
    q = q + dot(q, float3(q.y, q.z, q.x) + 33.33);
    return fract((q.x + q.y) * q.z);
}
float st_noise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = st_hash(i);
    float b = st_hash(i + float2(1.0, 0.0));
    float c = st_hash(i + float2(0.0, 1.0));
    float d = st_hash(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
float st_fbm(float2 p) {
    return st_noise(p) * 0.55 + st_noise(p * 2.03 + 17.1) * 0.29 + st_noise(p * 4.11 + 5.7) * 0.16;
}
float3 st_flow(float2 p, float t, float3 deep, float3 mid, float3 glow) {
    float n = st_fbm(p * 0.9 + float2(t * 0.05, -t * 0.03));
    float m = st_fbm(p * 1.3 + float2(n * 1.6 - t * 0.04, n * 1.2 + t * 0.05));
    float3 col = mix(deep, mid, smoothstep(0.25, 0.75, m));
    return mix(col, glow, smoothstep(0.55, 0.95, n * 0.5 + m * 0.6) * 0.55);
}
float st_cell(float2 p, float t) {
    float2 i = floor(p);
    float2 f = p - i;
    float best = 1.0;
    for (int y = -1; y < 2; y++) {
        for (int x = -1; x < 2; x++) {
            float2 g = float2(float(x), float(y));
            float h = st_hash(i + g + 41.0) * 6.2831;
            float2 c = g + 0.5 + 0.42 * float2(sin(t + h), cos(t * 0.83 + h * 1.7)) - f;
            best = min(best, dot(c, c));
        }
    }
    return best;
}
float3 st_water(float2 p, float t, float3 deep, float3 mid, float3 glow) {
    float2 q = p * 3.1;
    q = q + 0.55 * float2(st_noise(p * 2.3 + t * 0.16), st_noise(p * 2.3 + 9.2 - t * 0.14));
    float one = st_cell(q, t * 0.55);
    float two = st_cell(q * 1.37 + float2(4.7 + t * 0.05, 1.3), t * 0.47 + 2.0);
    float light = pow(clamp(one * two * 2.6, 0.0, 1.0), 1.15);
    light = light + 0.35 * pow(clamp(one * 1.25, 0.0, 1.0), 3.0);
    float swell = st_noise(p * 1.1 + float2(t * 0.06, -t * 0.04));
    float3 col = mix(mid, deep, clamp(p.y * 0.8 + swell * 0.55 - 0.18, 0.0, 1.0));
    float depth = 1.0 - clamp(p.y * 0.55, 0.0, 0.8);
    return col + mix(mid, glow, clamp(light * 1.4, 0.0, 1.0)) * light * 0.95 * depth;
}
float3 st_silk(float2 p, float t, float3 deep, float3 mid, float3 glow) {
    float2 q = float2(p.x * 0.8 + p.y * 0.55, p.y * 1.1 - p.x * 0.45);
    float warp = st_noise(q * 1.5 + float2(t * 0.07, t * 0.04)) * 3.4 + st_noise(q * 0.8 - t * 0.05) * 4.6;
    float h = q.y * 7.5 + warp + t * 0.12;
    float fold = 0.5 + 0.5 * sin(h + 0.6 * sin(h));
    float fine = 0.5 + 0.5 * sin(h * 2.7 + warp * 1.5);
    float shine = pow(0.5 + 0.5 * cos(h - 1.1), 18.0);
    float3 col = mix(deep, mid, 0.10 + 0.72 * fold * fold + 0.16 * fine * fold);
    return col + glow * (shine * 0.30 + pow(fine * fold, 5.0) * 0.10);
}
float3 st_glass(float2 p, float t, float3 deep, float3 mid, float3 glow) {
    float ribs = 9.0;
    float x = fract(p.x * ribs) - 0.5;
    float2 q = float2(p.x + x * 0.32, p.y);
    float3 col = st_flow(q * 1.25, t * 1.6, deep, mid, glow);
    float edge = smoothstep(0.36, 0.5, abs(x));
    col = col * (1.0 - 0.28 * edge);
    float spec = 1.0 - smoothstep(0.0, 0.10, abs(x + 0.31));
    return col + mix(glow, float3(1.0, 1.0, 1.0), 0.5) * spec * 0.10;
}
float3 st_aurora(float2 p, float t, float3 deep, float3 mid, float3 glow) {
    float3 col = deep * (0.55 + 0.30 * p.y);
    for (int i = 0; i < 3; i++) {
        float k = float(i);
        float base = 0.30 + k * 0.13 + 0.16 * st_noise(float2(p.x * 1.5 + k * 7.0 + t * 0.06, t * 0.05 + k)) + 0.05 * sin(p.x * 3.0 + t * 0.2 + k);
        float rays = 0.55 + 0.45 * st_noise(float2(p.x * 13.0 + k * 11.0 - t * 0.15, k + t * 0.1));
        float d = base - p.y;
        float body = smoothstep(-0.05, 0.02, d) * exp(-max(d, 0.0) * 5.5);
        col = col + mix(mid * 1.3, glow, 1.0 - k * 0.35) * body * rays * 0.62;
    }
    return col;
}
float3 st_dust(float2 p, float t, float3 deep, float3 mid, float3 glow) {
    float3 col = st_flow(p * 0.8, t * 0.7, deep * 0.8, mix(deep, mid, 0.6), mix(mid, glow, 0.25));
    for (int i = 0; i < 3; i++) {
        float k = float(i);
        float size = 3.0 + k * 3.5;
        float2 g = p * size + float2(k * 3.7 + 0.2 * sin(t * 0.13 + k), t * (0.05 + 0.035 * k));
        float2 id = floor(g);
        float r = st_hash(id + k * 31.0);
        float2 c = float2(0.3 + 0.4 * st_hash(id + 5.3), 0.3 + 0.4 * st_hash(id + 8.9));
        float d = length(fract(g) - c);
        float radius = 0.05 + 0.17 * r * r;
        float twinkle = 0.35 + 0.65 * pow(0.5 + 0.5 * sin(t * (0.4 + r) + r * 40.0), 2.0);
        col = col + glow * (1.0 - smoothstep(radius * 0.35, radius, d)) * step(0.45, r) * twinkle * (0.42 - 0.09 * k);
    }
    return col;
}
float3 st_style(float style, float2 p, float t, float3 deep, float3 mid, float3 glow) {
    if (style < 0.5) { return st_flow(p, t * 1.5, deep, mid, glow); }
    if (style < 1.5) { return st_water(p, t, deep, mid, glow); }
    if (style < 2.5) { return st_silk(p, t, deep, mid, glow); }
    if (style < 3.5) { return st_glass(p, t, deep, mid, glow); }
    if (style < 4.5) { return st_aurora(p, t, deep, mid, glow); }
    return st_dust(p, t, deep, mid, glow);
}
// How the picture itself moves, in the manner of each effect.
float2 st_bend(float style, float2 uv, float2 p, float t) {
    float2 drift = float2(st_noise(p * 1.5 + float2(t * 0.13, 3.1)), st_noise(p * 1.5 + float2(7.7, t * 0.11))) - 0.5;
    if (style < 0.5) { return drift * 0.060; }
    if (style < 1.5) {
        float2 wave = float2(sin(p.y * 17.0 + t * 1.3 + drift.x * 5.0) + 0.6 * sin((p.x + p.y) * 11.0 - t * 0.9),
                             sin(p.x * 14.0 - t * 1.1 + drift.y * 5.0) + 0.6 * sin((p.x - p.y) * 9.0 + t * 0.8));
        return wave * (0.0022 + 0.0030 * uv.y) + drift * 0.018;
    }
    if (style < 2.5) {
        float gust = 0.6 + 0.4 * sin(t * 0.23 + p.x * 0.7);
        float h = p.y * 5.0 - p.x * 3.2 + drift.x * 3.0 + t * 0.55;
        return float2(0.55, 1.0) * sin(h) * 0.0085 * gust + float2(sin(t * 0.31 + p.y * 2.0), 0.0) * 0.006 + drift * 0.016;
    }
    if (style < 3.5) {
        float x = fract(p.x * 9.0) - 0.5;
        return float2(x * 0.020, 0.0) + drift * 0.040;
    }
    if (style < 4.5) {
        float shimmer = st_noise(float2(p.x * 5.0 - t * 0.22, p.y * 1.3 + t * 0.10)) - 0.5;
        return float2(shimmer * 0.026, shimmer * 0.010) + drift * 0.018;
    }
    float breath = 0.018 * sin(t * 0.17);
    return (uv - 0.5) * breath + float2(sin(t * 0.11), cos(t * 0.09)) * 0.010 + drift * 0.012;
}
float3 st_picture(texture2d<float> image, float ratio, float aspect, float2 uv) {
    constexpr sampler soft(filter::linear, address::clamp_to_edge);
    float2 c = (uv - 0.5) * 0.945;
    if (ratio > aspect) { c.x = c.x * aspect / ratio; } else { c.y = c.y * ratio / aspect; }
    return image.sample(soft, c + 0.5).rgb;
}
float3 st_scene(float2 uv, float2 p, float aspect, float t, float style, float strength, float ratio, texture2d<float> image, float3 deep, float3 mid, float3 glow) {
    float3 col = st_style(style, p, t, deep, mid, glow);
    if (strength > 0.002) {
        float3 picture = st_picture(image, ratio, aspect, uv + st_bend(style, uv, p, t));
        // The effect's light plays over the picture instead of only covering it.
        float light = dot(col, float3(0.2126, 0.7152, 0.0722)) - dot(mid, float3(0.2126, 0.7152, 0.0722)) * 0.6;
        picture = picture * clamp(1.0 + light * 0.9, 0.72, 1.6);
        col = mix(col, picture, clamp(strength, 0.0, 1.0));
    }
    return col;
}
struct StVertex { float4 position [[position]]; float2 uv; };
vertex StVertex st_vertex(uint id [[vertex_id]]) {
    float2 p = float2(float((id << 1) & 2), float(id & 2));
    StVertex result;
    result.position = float4(p.x * 2.0 - 1.0, p.y * 2.0 - 1.0, 0.0, 1.0);
    result.uv = float2(p.x, 1.0 - p.y);
    return result;
}
fragment float4 st_fragment(StVertex input [[stage_in]], constant float4 *u [[buffer(0)]], texture2d<float> before [[texture(0)]], texture2d<float> after [[texture(1)]]) {
    float2 uv = input.uv;
    float aspect = u[0].x;
    float t = u[0].y;
    float e = u[1].x;
    float2 p = float2(uv.x * aspect, uv.y);
    if (aspect < 1.0) { p = float2(uv.x, uv.y / aspect) * 0.62; }
    float2 entry = uv;
    if (u[1].w > 1.5) { entry.x = uv.x - (1.0 - e) * 0.10; }
    else if (u[1].w > 0.5) { entry = (uv - 0.5) * (0.88 + 0.12 * e) + 0.5; }
    float3 col = st_scene(entry, p, aspect, t, u[0].w, u[1].z, u[2].y, after, u[6].xyz, u[7].xyz, u[8].xyz);
    if (e < 0.999) {
        float3 old = st_scene(uv, p, aspect, t, u[0].z, u[1].y, u[2].x, before, u[3].xyz, u[4].xyz, u[5].xyz);
        // The next game soaks in unevenly, like ink in water, rather than as a flat fade.
        float soak = smoothstep(0.0, 1.0, clamp(e * 1.4 - 0.4 * st_noise(p * 1.7 + 11.0), 0.0, 1.0));
        col = mix(old, col, soak);
    }
    float2 v = uv - 0.5;
    col = col * (1.0 - 0.55 * dot(v, v));
    col = col + (st_hash(uv * 911.0 + fract(t)) - 0.5) * 0.012;
    return float4(clamp(col, 0.0, 1.0), 1.0);
}
"""
}

/// What stands behind the selected game in every interface: its effect, picture or video, and the home name.
/// A new game is shown only when all of it is ready, then everything changes in one movement.
struct StrataGameBackdrop: View {
    struct Stage: Equatable {
        let key: String?
        let look: StrataLook
        let colors: [SIMD3<Float>]?
        let image: UIImage?
        let imageID: String
        let video: URL?
        /// Set when the game has no picture and its blurred icon stands in.
        let iconApp: LCAppModel?
        let tint: [Color]?
        var effect: Bool { look.style != .artwork }
        static func == (a: Self, b: Self) -> Bool { a.key == b.key && a.look == b.look && a.colors == b.colors && a.imageID == b.imageID && a.video == b.video && a.tint == b.tint }
    }
    let app: LCAppModel?
    @ObservedObject var artwork: LiveBoardArtworkStore
    let playing: Bool
    /// True while a game starts: its video is let go.
    var releasing = false
    /// Uses the blurred icon when a game has no picture; otherwise the interface's own colours show.
    var usesIcon = false
    var dark = false
    var name: StrataHomeName? = nil
    var showsName = true
    var shade: Double = 0.28
    var changed: ((Stage) -> Void)? = nil
    @ObservedObject private var looks = StrataLooks.shared
    @ObservedObject private var screen = StrataPlayScreen.shared
    @AppStorage(StrataTheme.key, store: LCUtils.appGroupUserDefault) private var themeName = StrataTheme.none.rawValue
    private var theme: StrataTheme { StrataTheme(rawValue: themeName) ?? .none }
    @AppStorage(StrataThemeOptions.key, store: LCUtils.appGroupUserDefault) private var themeOptions = ""
    private var moves: Bool { playing && !screen.busy }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage: Stage?
    /// The picture under everything but an effect; kept while an effect covers or leaves it.
    @State private var picture: (id: String, image: UIImage?, fades: Bool) = ("", nil, false)
    @State private var metal = false
    @State private var covered = false
    @State private var settled: String?

    /// nil while the game's picture is still being read: the one on screen stays.
    private var wanted: Stage? {
        let key = app.map(liveBoardAppKey)
        let video = key.flatMap { artwork.backdropMotion(for: $0) }
        let own = key.flatMap { artwork.backdrop(for: $0) }
        if own == nil, let key, artwork.hasBackdrop(for: key) { return nil }
        let look = looks.backdrop(app, video: video != nil, store: artwork)
        let icon = own == nil && usesIcon && look.style == .artwork ? app.flatMap { LiveBoardIconStore.background($0, dark: dark) } : nil
        let image = own ?? icon
        let id = image.map { (key ?? "") + ":\(ObjectIdentifier($0).hashValue)" } ?? ""
        return Stage(key: key, look: look, colors: look.style == .artwork ? nil : StrataLooks.colors(look, app: app, store: artwork), image: image, imageID: id, video: video,
                     iconApp: icon == nil ? nil : app, tint: name == nil ? nil : StrataLooks.nameTint(look, app: app, store: artwork))
    }
    private var fade: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.7) }
    private var movie: URL? {
        guard let stage, !stage.effect, !reduceMotion, !releasing, settled == stage.key else { return nil }
        return stage.video
    }
    var body: some View {
        Color.clear
            .overlay {
                ZStack {
                    // A theme stands in for the game's picture or effect; the name stays on top.
                    if theme != .none {
                        StrataThemeScene(theme: theme, playing: moves)
                        // The game's own picture over the theme, as strong as chosen.
                        let art = StrataThemeOptions.decode(themeOptions).art
                        if art > 0, let image = wanted?.image { Image(uiImage: image).resizable().scaledToFill().opacity(art) }
                        if let name { StrataNameScene(name: name, tint: stage?.tint, picture: nil, pictureID: "", shade: 0, playing: moves && showsName) }
                    } else if let stage {
                        if metal || stage.effect { effect(stage).opacity(stage.effect || stage.image != nil ? 1 : 0).transition(picture.image == nil ? .opacity : .identity) }
                        LiveBoardCrossfadeImage(image: picture.image, id: picture.id, animated: picture.fades && !reduceMotion)
                            .opacity(stage.effect || stage.image == nil ? 0 : 1)
                        if let movie {
                            // Starts on its own first frame, so it appears at once; it leaves by fading to the next game.
                            StrataMotionView(url: movie, playing: moves, maxPixels: 960).id(movie)
                                .transition(.asymmetric(insertion: .identity, removal: .opacity))
                        }
                        Color.black.opacity(stage.image == nil ? 0 : stage.effect ? shade * 0.6 : shade)
                        if let name {
                            // A video moves under the name, so it can't lend it a figure or a reflection.
                            let still = !stage.effect && stage.video == nil && stage.iconApp == nil
                            StrataNameScene(name: name, tint: stage.tint, picture: still ? picture.image : nil, pictureID: still ? picture.id : "", shade: stage.image == nil ? 0 : shade, playing: moves && showsName)
                        }
                    }
                }
            }
            .clipped().allowsHitTesting(false).accessibilityHidden(true)
            .task(id: wanted) { await arrive(wanted) }
    }
    private func effect(_ stage: Stage) -> some View {
        // A video is never mixed with an effect: that looked like ghosting.
        let shown = stage.video == nil ? stage.image.map { StrataBackdropPicture(id: stage.imageID, image: $0, strength: stage.look.artwork) } : nil
        return StrataBackdropView(look: stage.look, colors: stage.colors, playing: moves && !covered, picture: stage.effect ? shown : nil)
    }
    private func arrive(_ next: Stage?) async {
        guard let next else { return }
        if let stage, stage != next {
            // Lets the row land first, and skips games that are only passed over.
            if stage.key != next.key { try? await Task.sleep(nanoseconds: 170_000_000) }
            guard !Task.isCancelled else { return }
        }
        if stage != next {
            let old = stage, showed = old.map { !$0.effect && $0.image != nil } ?? false
            covered = false
            // An outgoing picture stays in place while it fades away.
            if !next.effect, let image = next.image { picture = (id: next.imageID, image: image, fades: showed && movie == nil) }
            if next.effect { metal = true }
            if old == nil { stage = next } else { withAnimation(fade) { stage = next; settled = nil } }
            changed?(next)
        }
        // Videos wait until the selection settles.
        try? await Task.sleep(nanoseconds: 800_000_000)
        guard !Task.isCancelled else { return }
        settled = next.key
        covered = !next.effect
        if next.effect || next.image == nil { picture = (id: "", image: nil, fades: false) }
    }
}
