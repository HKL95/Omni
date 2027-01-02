import SwiftUI
import UIKit

/// Remembers where the controls are, so the name in the background can stay clear of them.
@MainActor enum StrataOccupied {
    private static let views = NSHashTable<UIView>.weakObjects()
    static func add(_ view: UIView) { views.add(view) }
    /// Where the large title is, in the window, while it shows.
    static var title: CGRect?
    static func rects(in window: UIWindow) -> [CGRect] {
        views.allObjects.filter { $0.window === window && $0.bounds.width > 1 }.map { $0.convert($0.bounds, to: nil) }
    }
}
private struct StrataOccupiedMarker: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { let view = UIView(); view.isUserInteractionEnabled = false; StrataOccupied.add(view); return view }
    func updateUIView(_ view: UIView, context: Context) {}
}
extension View {
    /// Keeps the background name away from this part of the screen.
    func strataOccupied() -> some View { background(StrataOccupiedMarker()) }
}

/// The home name as part of the background: several at once, near and far, at different angles, each
/// arriving, drifting and leaving in its own way. New ones prefer the emptiest part of the screen, and one
/// leaves early if something moves over it.
struct StrataAmbientName: View {
    let name: StrataHomeName
    /// Colours of the background behind it, for the "Match background" finish.
    var tint: [Color]? = nil
    var playing = true
    /// Off in previews, where the launcher's own controls don't matter.
    var avoidsControls = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: [Appearance] = []
    @State private var recent: [CGPoint] = []
    @State private var probe = StrataProbe()

    /// How letters arrive and leave.
    private enum Entrance: CaseIterable { case scatter, sweep, bloom, rise, spread }
    private struct Appearance: Identifiable, Equatable {
        let id = UUID()
        let center: CGPoint
        let size: CGFloat
        let angle: Double
        /// Where it slowly travels, in points per second.
        let drift: CGSize
        /// 0 is far away and faint, 1 is close and clear.
        let near: Double
        let entrance: Entrance
        let rect: CGRect
        let start: Date
        var leave: Date
        /// Seconds to fade in and, later, out.
        var fade = 2.6
    }
    private static let entering = 2.6, leaving = 2.8
    private struct Trigger: Equatable { let name: StrataHomeName; let playing: Bool }

    var body: some View {
        ZStack {
            StrataProbeView(probe: probe)
            if playing, !shown.isEmpty {
                TimelineView(.animation(minimumInterval: name.motion.mood ? 1 / 20 : 1 / 30)) { context in
                    ZStack { ForEach(shown) { item in ZStack { letters(item, now: context.date) }.position(item.center) } }
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: Trigger(name: name, playing: playing)) { await run() }
    }

    // MARK: When and where
    private func run() async {
        shown = []; recent = []
        guard playing, !name.text.isEmpty else { return }
        let mood = name.motion.mood
        await pause(avoidsControls && !mood ? 1.2 : 0.2)
        let most = mood ? (name.motion == .breathe ? 1 : 2) : avoidsControls ? name.frequency.most : min(4, name.frequency.most)
        let gap = mood ? 7.0...12.0 : avoidsControls ? name.frequency.gap : 0.5...1.4
        var next = Date()
        while !Task.isCancelled {
            // A mood name is part of the scenery: it stays where it is, behind whatever comes.
            let now = Date(), blocked = mood ? [] : occupied()
            for index in shown.indices where now < shown[index].leave && blocked.contains(where: { $0.intersects(shown[index].rect) }) { shown[index].leave = now }
            func over(_ item: Appearance) -> Bool { now > item.leave.addingTimeInterval(max(Self.leaving, item.fade)) }
            if shown.contains(where: over) { shown.removeAll(where: over) }
            if shown.count < most, now >= next {
                if let item = mood ? makeMood() : make(blocked) {
                    shown.append(item)
                    recent = Array((recent + [item.center]).suffix(6))
                }
                next = now.addingTimeInterval(Double.random(in: gap))
            }
            await pause(0.3)
        }
    }
    private func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
    private func occupied() -> [CGRect] {
        guard avoidsControls, let view = probe.view, let window = view.window else { return [] }
        return (StrataOccupied.rects(in: window) + [name.titled ? StrataOccupied.title : nil].compactMap { $0 }).map { view.convert($0, from: nil) }
    }
    private func randomAngle() -> Double {
        guard !reduceMotion else { return 0 }
        let sign: Double = Bool.random() ? 1 : -1
        switch name.tilt {
        case .straight: return 0
        case .slight: return sign * Double.random(in: 0...9)
        case .free: return Int.random(in: 0..<8) == 0 ? sign * 90 : sign * Double.random(in: 4...38)
        }
    }
    private func make(_ blocked: [CGRect]) -> Appearance? {
        guard let view = probe.view, let window = view.window, view.bounds.width > 40 else { return nil }
        let safe = avoidsControls ? window.safeAreaInsets : .zero
        let area = view.bounds.inset(by: safe).insetBy(dx: 10, dy: 10)
        let taken = blocked + shown.map(\.rect)
        let short = min(view.bounds.width, view.bounds.height)
        // One large name leads; the others are smaller and further away.
        let hasLarge = shown.contains { $0.near > 0.75 }
        var near = hasLarge ? Double.random(in: 0...0.65) : Double.random(in: 0.6...1)
        for _ in 0..<5 {
            let size = min(150, max(13, short * CGFloat(0.045 + 0.135 * near * near) * CGFloat(name.size)))
            let angle = randomAngle(), turn = abs(angle) * Double.pi / 180
            let width = name.width(size) + spacing(size) * CGFloat(name.pieces.count) + 16, height = size * 1.6
            let need = CGSize(width: width * CGFloat(cos(turn)) + height * CGFloat(sin(turn)) + 22, height: width * CGFloat(sin(turn)) + height * CGFloat(cos(turn)) + 22)
            if need.width < area.width, need.height < area.height, let rect = emptiest(need, area: area, taken: taken) {
                let way = Double.random(in: 0...(2 * Double.pi)), speed = reduceMotion ? 0 : 0.4 + 0.9 * near
                let start = Date()
                return Appearance(center: CGPoint(x: rect.midX, y: rect.midY), size: size, angle: angle,
                                  drift: CGSize(width: cos(way) * speed, height: sin(way) * speed), near: near,
                                  entrance: Entrance.allCases.randomElement() ?? .scatter, rect: rect,
                                  start: start, leave: start.addingTimeInterval(Self.entering + Double.random(in: 4...9)))
            }
            near *= 0.65
        }
        return nil
    }
    /// Large, slow and few. It may run past the edges: the feeling matters, not reading it.
    private func makeMood() -> Appearance? {
        guard let view = probe.view, view.window != nil, view.bounds.width > 40 else { return nil }
        let bounds = view.bounds, short = min(bounds.width, bounds.height), start = Date(), scale = CGFloat(name.size)
        // The second name takes the other half of the screen.
        let upper = shown.last.map { $0.center.y > bounds.midY } ?? Bool.random()
        var size: CGFloat, center: CGPoint, drift = CGSize.zero, life: Double, angle = 0.0, near = 0.9, fade = 6.0
        func fitting(_ share: CGFloat) -> CGFloat { bounds.width * share / max(1, name.width(100) / 100 + spacing(1) * CGFloat(name.pieces.count)) }
        switch name.motion {
        case .drift:
            size = min(340, short * CGFloat.random(in: 0.34...0.6) * scale)
            life = Double.random(in: 24...36); near = 0.45; angle = randomAngle() * 0.4
            let speed = reduceMotion ? 0 : Double.random(in: 5...9) * (Bool.random() ? 1 : -1)
            drift = CGSize(width: speed, height: reduceMotion ? 0 : Double.random(in: -1...1))
            // Passes its chosen spot half way through.
            center = CGPoint(x: bounds.width * CGFloat.random(in: 0.3...0.7) - drift.width * life / 2, y: bounds.height * CGFloat.random(in: upper ? 0.14...0.4 : 0.6...0.86))
        case .mist:
            size = min(150, max(28, fitting(CGFloat.random(in: 0.7...1.05)) * scale))
            life = Double.random(in: 18...26); angle = randomAngle() * 0.5
            drift = CGSize(width: 0, height: reduceMotion ? 0 : -1.6)
            center = CGPoint(x: bounds.width * CGFloat.random(in: 0.4...0.6), y: bounds.height * CGFloat.random(in: upper ? 0.2...0.4 : 0.6...0.8))
        default:
            size = min(130, max(28, fitting(0.72) * scale))
            life = Double.random(in: 32...48); fade = 5
            center = CGPoint(x: bounds.width / 2, y: bounds.height * CGFloat.random(in: 0.36...0.64))
        }
        let rect = CGRect(x: center.x - name.width(size) / 2, y: center.y - size * 0.8, width: name.width(size), height: size * 1.6)
        return Appearance(center: center, size: size, angle: angle, drift: drift, near: near, entrance: .bloom, rect: rect,
                          start: start, leave: start.addingTimeInterval(life - fade), fade: fade)
    }
    /// Of many free spots, the one furthest from every name that is, or just was, on screen.
    private func emptiest(_ need: CGSize, area: CGRect, taken: [CGRect]) -> CGRect? {
        let others = shown.map(\.center) + recent
        var best: CGRect?, distance: CGFloat = -1
        for _ in 0..<48 {
            let x = CGFloat.random(in: area.minX...(area.maxX - need.width)), y = CGFloat.random(in: area.minY...(area.maxY - need.height))
            let rect = CGRect(origin: CGPoint(x: x, y: y), size: need)
            if taken.contains(where: { $0.intersects(rect) }) { continue }
            let closest = others.map { hypot($0.x - rect.midX, $0.y - rect.midY) }.min() ?? CGFloat.random(in: 0...100)
            if closest > distance { best = rect; distance = closest }
        }
        return best
    }

    // MARK: Drawing
    private func smooth(_ value: Double) -> Double { let x = min(1, max(0, value)); return x * x * (3 - 2 * x) }
    private func spacing(_ size: CGFloat) -> CGFloat { name.pieces.count > 1 ? size * CGFloat(name.spacing) : 0 }
    /// Each layer meets the background on its own: grouping them first would blend them with each other instead.
    @ViewBuilder private func letters(_ item: Appearance, now: Date) -> some View {
        let time = now.timeIntervalSince(item.start), left = now.timeIntervalSince(item.leave)
        let row = word(item, time: time, left: left)
        let depth = (0.5 + 0.5 * item.near) * name.strength
        switch name.blend {
        case .natural:
            // Overlay takes its light and texture from the picture; a thin layer of colour keeps it readable on plain areas.
            place(row.foregroundStyle(name.finish == .black ? Color.black : Color.white), item, time, left, opacity: min(1, 0.95 * depth)).blendMode(.overlay)
            place(row.foregroundStyle(fill), item, time, left, opacity: min(1, 0.34 * depth))
        case .frosted:
            place(row.foregroundStyle(.ultraThinMaterial).environment(\.colorScheme, .light), item, time, left, opacity: min(1, 0.9 * depth))
        case .solid:
            place(row.foregroundStyle(fill).shadow(color: .black.opacity(name.finish == .black ? 0 : 0.28), radius: item.size * 0.1, y: item.size * 0.03), item, time, left, opacity: min(1, 0.85 * depth))
        case .glow:
            if item.near > 0.6 { place(row.foregroundStyle(fill).blur(radius: item.size * 0.22), item, time, left, opacity: min(1, 0.5 * depth)).blendMode(.plusLighter) }
            place(row.foregroundStyle(fill), item, time, left, opacity: min(1, 0.6 * depth)).blendMode(.plusLighter)
        }
    }
    private var fill: LinearGradient { LinearGradient(colors: name.colors(tint), startPoint: .top, endPoint: .bottom) }
    private func place<Content: View>(_ content: Content, _ item: Appearance, _ time: Double, _ left: Double, opacity: Double) -> some View {
        let come = smooth(time / item.fade), go = smooth(left / max(Self.leaving, item.fade))
        var grow = item.entrance == .bloom ? 0.9 + 0.1 * come + 0.05 * go : 1
        var pulse = name.motion == .glow && !reduceMotion ? 0.8 + 0.2 * sin(time * 1.3) : 1
        // About six slow breaths a minute.
        if name.motion == .breathe, !reduceMotion { let breath = sin(time * 2 * Double.pi / 10); grow = 1 + 0.028 * breath; pulse = 0.82 + 0.18 * breath }
        // Faint, so that something this large stays in the background.
        if name.motion == .drift { pulse = 0.5; grow = 0.96 + 0.04 * come + 0.04 * go }
        return content
            .opacity(opacity * pulse)
            .scaleEffect(reduceMotion ? 1 : CGFloat(grow))
            .rotationEffect(.degrees(item.angle))
            .offset(x: item.drift.width * CGFloat(time), y: item.drift.height * CGFloat(time))
    }
    private func word(_ item: Appearance, time: Double, left: Double) -> some View {
        let pieces = name.pieces, count = pieces.count
        return HStack(spacing: spacing(item.size)) {
            ForEach(pieces.indices, id: \.self) { index in
                Text(pieces[index]).font(name.uiFont(item.size))
                    .opacity(opacity(item, index, count, time: time, left: left))
                    .offset(shift(item, index, count, time: time, left: left))
                    .blur(radius: name.motion == .mist && !reduceMotion ? item.size * CGFloat(0.11 * (1 - surfaced(index, time))) : 0)
            }
        }.fixedSize()
    }
    /// In mist each letter comes up and sinks again in its own time, from 0 to 1.
    private func surfaced(_ index: Int, _ time: Double) -> Double { 0.5 + 0.5 * sin(time * 0.42 + Double(index) * 2.4) }
    /// When a letter takes its turn, from 0 to 1.
    private func moment(_ entrance: Entrance, _ index: Int, _ count: Int) -> Double {
        let place = Double(index) / Double(max(1, count - 1))
        switch entrance {
        case .scatter: return (Double(index + 1) * 0.618).truncatingRemainder(dividingBy: 1)
        case .sweep, .rise: return place
        case .spread: return abs(place - 0.5) * 2
        case .bloom: return 0
        }
    }
    private func arrived(_ item: Appearance, _ index: Int, _ count: Int, _ time: Double) -> Double { smooth((time - moment(item.entrance, index, count) * 1.2) / 1.4) }
    private func gone(_ item: Appearance, _ index: Int, _ count: Int, _ left: Double) -> Double { smooth((left - moment(item.entrance, index, count) * 1.2) / 1.6) }
    private func opacity(_ item: Appearance, _ index: Int, _ count: Int, time: Double, left: Double) -> Double {
        if name.motion.mood {
            let whole = smooth(time / item.fade) * (1 - smooth(left / item.fade))
            return name.motion == .mist && !reduceMotion ? whole * (0.15 + 0.85 * surfaced(index, time)) : whole
        }
        var strength = 1.0
        if name.motion == .shimmer, !reduceMotion {
            let sweep = (time / 5).truncatingRemainder(dividingBy: 1) * 1.8 - 0.4
            let distance = Double(index) / Double(max(1, count - 1)) - sweep
            strength = 0.62 + 0.38 * exp(-distance * distance * 22)
        }
        return strength * arrived(item, index, count, time) * (1 - gone(item, index, count, left))
    }
    private func shift(_ item: Appearance, _ index: Int, _ count: Int, time: Double, left: Double) -> CGSize {
        guard !reduceMotion, name.motion != .breathe else { return .zero }
        if name.motion.mood { return CGSize(width: 0, height: item.size * CGFloat(0.035 * sin(time * 0.35 + Double(index) * 0.8))) }
        let coming = 1 - arrived(item, index, count, time), going = gone(item, index, count, left)
        var x = 0.0, y = name.motion == .wave ? sin(time * 1.1 - Double(index) * 0.55) * 0.07 : 0
        switch item.entrance {
        case .rise: y += coming * 0.5 - going * 0.4
        case .sweep: x += going * 0.35 - coming * 0.45
        case .spread: x -= (Double(index) - Double(count - 1) / 2) * coming * 0.22
        case .scatter: y += (index % 2 == 0 ? 0.16 : -0.16) * (coming + going)
        case .bloom: break
        }
        return CGSize(width: item.size * CGFloat(x), height: item.size * CGFloat(y))
    }
}
private final class StrataProbe { weak var view: UIView? }
private struct StrataProbeView: UIViewRepresentable {
    let probe: StrataProbe
    func makeUIView(context: Context) -> UIView { let view = UIView(); view.isUserInteractionEnabled = false; probe.view = view; return view }
    func updateUIView(_ view: UIView, context: Context) { probe.view = view }
}
