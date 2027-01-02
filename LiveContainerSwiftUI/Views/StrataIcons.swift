import SwiftUI

/// How game icons are finished: depth, light and material, the same in every interface.
struct StrataIconStyle: Codable, Equatable {
    enum Preset: String, Codable, CaseIterable, Identifiable {
        case flat, soft, glossy, crystal, metal, matte, block
        var id: String { rawValue }
        var title: String {
            switch self {
            case .flat: return "Flat"
            case .soft: return "Soft 3D"
            case .glossy: return "Glossy"
            case .crystal: return "Crystal"
            case .metal: return "Brushed metal"
            case .matte: return "Matte"
            case .block: return "Thick block"
            }
        }
    }
    enum Corners: String, Codable, CaseIterable {
        case interface, square, soft, round, circle
        var title: String {
            switch self {
            case .interface: return "Interface default"
            case .square: return "Square"
            case .soft: return "Slightly rounded"
            case .round: return "Rounded"
            case .circle: return "Circle"
            }
        }
    }
    var preset: Preset = .soft
    var depth: Double = 0.65
    var corners: Corners = .interface
    /// Icons beside the selected one turn towards it, in Cinematic and Big Picture.
    var turned = true

    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        preset = (try? values.decode(Preset.self, forKey: .preset)) ?? .soft
        depth = min(1, max(0, (try? values.decode(Double.self, forKey: .depth)) ?? 0.65))
        corners = (try? values.decode(Corners.self, forKey: .corners)) ?? .interface
        turned = (try? values.decode(Bool.self, forKey: .turned)) ?? true
    }
    func radius(_ own: CGFloat, size: CGFloat) -> CGFloat {
        switch corners {
        case .interface: return own
        case .square: return size * 0.03
        case .soft: return size * 0.1
        case .round: return size * 0.23
        case .circle: return size / 2
        }
    }
}

@MainActor final class StrataIcons: ObservableObject {
    static let shared = StrataIcons()
    private static let key = "StrataIconStyle"
    @Published var style = StrataIconStyle() {
        didSet {
            guard style != oldValue, let data = try? JSONEncoder().encode(style) else { return }
            LCUtils.appGroupUserDefault.set(String(data: data, encoding: .utf8), forKey: Self.key)
        }
    }
    private init() {
        guard let text = LCUtils.appGroupUserDefault.string(forKey: Self.key),
              let saved = try? JSONDecoder().decode(StrataIconStyle.self, from: Data(text.utf8)) else { return }
        style = saved
    }
}

/// Small tiles of grain and brushed lines, drawn once.
private enum StrataIconTexture {
    static let grain = make(streaks: false)
    static let brushed = make(streaks: true)
    private static func make(streaks: Bool) -> UIImage {
        let side = 128
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for y in 0..<side {
            let row = Double.random(in: -1...1)
            for x in 0..<side {
                let value = streaks ? row * 0.8 + Double.random(in: -0.2...0.2) : Double.random(in: -1...1)
                let alpha = UInt8(min(1, abs(value)) * 70), index = (y * side + x) * 4
                let light: UInt8 = value > 0 ? alpha : 0
                pixels[index] = light; pixels[index + 1] = light; pixels[index + 2] = light; pixels[index + 3] = alpha
            }
        }
        let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let image = context?.makeImage() else { return UIImage() }
        return UIImage(cgImage: image, scale: 2, orientation: .up)
    }
}

/// Light and material on top of an icon. Only gradients and small textures, so it stays cheap to draw.
private struct StrataIconLight: View {
    let style: StrataIconStyle
    let radius: CGFloat
    let size: CGFloat
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
    private var depth: Double { style.depth }
    private var edge: CGFloat { max(0.8, size * 0.014) }
    var body: some View {
        ZStack {
            material
            if style.preset != .flat { rim }
        }.clipShape(shape).allowsHitTesting(false)
    }
    @ViewBuilder private var material: some View {
        switch style.preset {
        case .flat: EmptyView()
        case .soft, .block: shade(0.24, 0.42)
        case .glossy: shade(0.12, 0.40); gloss
        case .crystal: shade(0.18, 0.28); beam
        case .metal:
            Image(uiImage: StrataIconTexture.brushed).resizable(resizingMode: .tile).opacity(depth)
            sweep
        case .matte:
            Image(uiImage: StrataIconTexture.grain).resizable(resizingMode: .tile).opacity(depth * 0.8)
            shade(0.10, 0.32)
        }
    }
    private func shade(_ light: Double, _ dark: Double) -> some View {
        LinearGradient(stops: [.init(color: .white.opacity(light * depth), location: 0), .init(color: .clear, location: 0.42), .init(color: .black.opacity(dark * depth), location: 1)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    private var gloss: some View {
        // An overlay, because the highlight is wider than the icon and must not widen the shape that cuts it.
        Color.clear.overlay {
            Ellipse().fill(LinearGradient(colors: [.white.opacity(0.5 * depth), .white.opacity(0.06 * depth)], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 1.6, height: size).offset(y: -size * 0.55)
        }
    }
    private var beam: some View {
        let strong = Color.white.opacity(0.36 * depth), faint = Color.white.opacity(0.14 * depth)
        return LinearGradient(stops: [.init(color: .clear, location: 0.22), .init(color: strong, location: 0.23), .init(color: faint, location: 0.38), .init(color: .clear, location: 0.39),
                                      .init(color: .clear, location: 0.44), .init(color: faint, location: 0.45), .init(color: .clear, location: 0.5)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    private var sweep: some View {
        let light = Color.white.opacity(0.26 * depth), dark = Color.black.opacity(0.24 * depth)
        return LinearGradient(colors: [light, dark, light, dark], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    private var rim: some View {
        let strong = style.preset == .crystal || style.preset == .metal ? 0.9 : 0.6
        let colors = [Color.white.opacity(strong * depth), Color.white.opacity(0.12 * depth), Color.black.opacity(0.45 * depth)]
        let width = style.preset == .crystal ? edge * 2 : edge
        return shape.strokeBorder(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom), lineWidth: width)
    }
}
/// What lies under an icon: its shadow, and the side of a thick block.
private struct StrataIconBase: View {
    let style: StrataIconStyle
    let radius: CGFloat
    let size: CGFloat
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if style.preset != .flat {
            let thick = style.preset == .block ? size * 0.06 * CGFloat(style.depth) : 0
            ZStack {
                shape.fill(Color.black.opacity(0.6 * style.depth)).padding(size * 0.02)
                    .blur(radius: size * 0.045).offset(y: size * 0.045 + thick)
                if thick > 0 { shape.fill(LinearGradient(colors: [Color(white: 0.42), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)).offset(y: thick) }
            }.allowsHitTesting(false)
        }
    }
}
private struct StrataIconFinish: ViewModifier {
    let radius: CGFloat
    let size: CGFloat
    let fixed: StrataIconStyle?
    @ObservedObject private var icons = StrataIcons.shared
    func body(content: Content) -> some View {
        let style = fixed ?? icons.style, corner = style.radius(radius, size: size)
        content.clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay { StrataIconLight(style: style, radius: corner, size: size) }
            .background { StrataIconBase(style: style, radius: corner, size: size) }
    }
}
extension View {
    /// Shapes a square icon and gives it the chosen finish.
    func strataIcon(radius: CGFloat, size: CGFloat, style: StrataIconStyle? = nil) -> some View {
        modifier(StrataIconFinish(radius: radius, size: size, fixed: style))
    }
}

/// Customize › Icons.
struct StrataIconEditor: View {
    let app: LCAppModel?
    var turns = false
    @ObservedObject private var icons = StrataIcons.shared
    @AppStorage("darkModeIcon", store: LCUtils.appGroupUserDefault) private var darkIcons = false
    var body: some View {
        Form {
            Section { preview.frame(maxWidth: .infinity).frame(height: 190).listRowInsets(EdgeInsets()) }
            Section("Style") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 16) {
                    ForEach(StrataIconStyle.Preset.allCases) { preset in tile(preset) }
                }.padding(.vertical, 8)
            }
            if icons.style.preset != .flat {
                Section { Slider(value: $icons.style.depth, in: 0.2...1) } header: { Text("Depth and shine") }
            }
            Section {
                StrataPicker("Corners", selection: $icons.style.corners, options: StrataIconStyle.Corners.allCases) { $0.title }
                if turns { Toggle("Turn side icons in 3D", isOn: $icons.style.turned) }
                Toggle("Dark app icons", isOn: $darkIcons)
            }
        }.navigationTitle("Icons").navigationBarTitleDisplayMode(.inline)
    }
    @ViewBuilder private var sample: some View {
        if let app { LiveBoardIconImage(app: app, dark: false) }
        else {
            ZStack {
                LinearGradient(colors: [Color(red: 0.35, green: 0.45, blue: 1), Color(red: 0.75, green: 0.3, blue: 0.85)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "gamecontroller.fill").resizable().scaledToFit().padding(12).foregroundStyle(.white)
            }.aspectRatio(1, contentMode: .fit)
        }
    }
    private func icon(_ side: CGFloat, _ style: StrataIconStyle) -> some View {
        sample.frame(width: side, height: side).strataIcon(radius: side * 0.17, size: side, style: style)
    }
    private var preview: some View {
        let turn = turns && icons.style.turned ? 16.0 : 0
        return ZStack {
            LinearGradient(colors: [Color(white: 0.3), Color(white: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: 20) {
                icon(78, icons.style).rotation3DEffect(.degrees(turn), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                icon(116, icons.style)
                icon(78, icons.style).rotation3DEffect(.degrees(-turn), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            }
        }
    }
    private func tile(_ preset: StrataIconStyle.Preset) -> some View {
        var style = icons.style; style.preset = preset
        let active = icons.style.preset == preset
        return Button { icons.style.preset = preset } label: {
            VStack(spacing: 9) {
                icon(58, style).padding(5)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white, lineWidth: active ? 2.5 : 0))
                Text(preset.title).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityAddTraits(active ? .isSelected : [])
    }
}
