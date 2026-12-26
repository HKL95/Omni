import SwiftUI
import UIKit

/// Remembers where the controls are, so the name in the background can stay clear of them.
@MainActor enum StrataOccupied {
    private static let views = NSHashTable<UIView>.weakObjects()
    static func add(_ view: UIView) { views.add(view) }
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

/// The home name as light inside the background: it surfaces softly in a free spot, brightens and fades in
/// places as if something moved in front of it, dissolves, and later returns somewhere else.
/// If something moves over it, it leaves early.
struct StrataAmbientName: View {
    let name: StrataHomeName
    /// Colours of the background behind it, for the "Match background" finish.
    var tint: [Color]? = nil
    var playing = true
    /// Off in previews, where the launcher's own controls don't matter.
    var avoidsControls = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Appearance?
    @State private var probe = StrataProbe()

    private struct Appearance: Equatable { let center: CGPoint; let size: CGFloat; let start: Date; var leave: Date }
    private static let entering = 3.6, leaving = 3.8
    private struct Trigger: Equatable { let name: StrataHomeName; let playing: Bool }

    var body: some View {
        ZStack {
            StrataProbeView(probe: probe)
            if let shown, playing {
                TimelineView(.animation(minimumInterval: 1 / 30)) { context in letters(shown, now: context.date) }
                    .position(shown.center)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: Trigger(name: name, playing: playing)) { await run() }
    }

    // MARK: When and where
    private func run() async {
        shown = nil
        guard playing, !name.text.isEmpty else { return }
        await pause(avoidsControls ? 2 : 0.2)
        while !Task.isCancelled {
            guard let spot = findSpot() else { await pause(2); continue }
            let start = Date()
            shown = Appearance(center: spot.center, size: spot.size, start: start, leave: start.addingTimeInterval(Self.entering + Double.random(in: 5...10)))
            while !Task.isCancelled, let current = shown, Date() < current.leave.addingTimeInterval(Self.leaving) {
                if Date() < current.leave, covered(spot.rect) { shown?.leave = Date() }
                await pause(0.3)
            }
            shown = nil
            await pause(avoidsControls ? Double.random(in: name.frequency.pause) : 0.6)
        }
    }
    private func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
    private func occupied() -> [CGRect] {
        guard avoidsControls, let view = probe.view, let window = view.window else { return [] }
        return StrataOccupied.rects(in: window).map { view.convert($0, from: nil) }
    }
    private func covered(_ rect: CGRect) -> Bool { occupied().contains { $0.intersects(rect) } }
    private func findSpot() -> (center: CGPoint, size: CGFloat, rect: CGRect)? {
        guard let view = probe.view, let window = view.window, view.bounds.width > 40 else { return nil }
        let safe = avoidsControls ? window.safeAreaInsets : .zero
        let area = view.bounds.inset(by: safe).insetBy(dx: 14, dy: 14)
        let blocked = occupied()
        // Large first, then smaller until it fits somewhere free.
        for factor in [0.12, 0.09, 0.07, 0.05] as [CGFloat] {
            let size = min(84, max(20, view.bounds.width * factor))
            // Room for the drift, the wave and the glow.
            let need = CGSize(width: name.width(size) + spacing(size) * CGFloat(name.pieces.count) + 32, height: size * 1.9)
            guard need.width < area.width, need.height < area.height else { continue }
            for _ in 0..<40 {
                let x = CGFloat.random(in: area.minX...(area.maxX - need.width)), y = CGFloat.random(in: area.minY...(area.maxY - need.height))
                let rect = CGRect(x: x, y: y, width: need.width, height: need.height)
                if !blocked.contains(where: { $0.intersects(rect) }) { return (CGPoint(x: rect.midX, y: rect.midY), size, rect) }
            }
        }
        return nil
    }

    // MARK: Drawing
    private func smooth(_ value: Double) -> Double { let x = min(1, max(0, value)); return x * x * (3 - 2 * x) }
    private func spacing(_ size: CGFloat) -> CGFloat { name.pieces.count > 1 ? size * 0.07 : 0 }
    private func letters(_ item: Appearance, now: Date) -> some View {
        let time = now.timeIntervalSince(item.start), left = now.timeIntervalSince(item.leave)
        let haze = max(1 - smooth(time / 3.2), smooth(left / 3.4))
        let pulse = name.motion == .glow ? 0.6 + 0.4 * sin(time * 1.3) : 0.6
        let colors = name.colors(tint)
        let row = word(item, time: time, left: left)
        return ZStack {
            // Light the letters give to what is around them.
            row.foregroundStyle(colors[colors.count - 1]).blur(radius: item.size * 0.3).opacity(pulse)
            row.foregroundStyle(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
                .mask(light(time).padding(-item.size))
                .blur(radius: 0.4 + CGFloat(haze) * item.size * 0.2)
        }
        .compositingGroup()
        .scaleEffect(reduceMotion ? 1 : 0.985 + 0.03 * smooth(time / 14))
        .offset(x: reduceMotion ? 0 : CGFloat(sin(time * 0.21) * 7), y: reduceMotion ? 0 : CGFloat(sin(time * 0.33 + 1) * 3))
        // Adds light to the background instead of covering it.
        .blendMode(.plusLighter)
    }
    private func word(_ item: Appearance, time: Double, left: Double) -> some View {
        let pieces = name.pieces
        return HStack(spacing: spacing(item.size)) {
            ForEach(pieces.indices, id: \.self) { index in
                Text(pieces[index]).font(name.uiFont(item.size))
                    .opacity(opacity(index, pieces.count, time: time, left: left))
                    .offset(y: lift(index, time: time, left: left, size: item.size))
            }
        }.fixedSize()
    }
    /// Slow, uneven brightness across the word, like light through water or cloth.
    private func light(_ time: Double) -> LinearGradient {
        let t = reduceMotion ? 0 : time
        let stops = (0...10).map { step -> Gradient.Stop in
            let x = Double(step) / 10
            let wave = sin(x * 5.2 - t * 0.55) * 0.6 + sin(x * 9.1 + t * 0.37 + 2) * 0.4
            return Gradient.Stop(color: .white.opacity(0.62 + 0.38 * wave), location: CGFloat(x))
        }
        return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }
    /// Each letter has its own moment to arrive and leave, in no particular order.
    private func moment(_ index: Int) -> Double { (Double(index + 1) * 0.618).truncatingRemainder(dividingBy: 1) }
    private func opacity(_ index: Int, _ count: Int, time: Double, left: Double) -> Double {
        let arrived = smooth((time - moment(index) * 1.3) / 2.2)
        let gone = smooth((left - moment(index + 3) * 1.2) / 2.3)
        var strength = 0.5
        if name.motion == .shimmer, !reduceMotion {
            let sweep = (time / 5.5).truncatingRemainder(dividingBy: 1) * 1.8 - 0.4
            let distance = Double(index) / Double(max(1, count - 1)) - sweep
            strength += 0.32 * exp(-distance * distance * 22)
        }
        return strength * arrived * (1 - gone)
    }
    private func lift(_ index: Int, time: Double, left: Double, size: CGFloat) -> CGFloat {
        guard !reduceMotion else { return 0 }
        let rise = (1 - smooth((time - moment(index) * 1.1) / 2.8)) * 0.1
        let float = smooth((left - moment(index + 3)) / 3) * -0.08
        let wave = name.motion == .wave ? sin(time * 1.1 - Double(index) * 0.55) * 0.07 : 0
        return size * CGFloat(rise + float + wave)
    }
}
private final class StrataProbe { weak var view: UIView? }
private struct StrataProbeView: UIViewRepresentable {
    let probe: StrataProbe
    func makeUIView(context: Context) -> UIView { let view = UIView(); view.isUserInteractionEnabled = false; probe.view = view; return view }
    func updateUIView(_ view: UIView, context: Context) { probe.view = view }
}
