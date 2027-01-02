import SwiftUI

/// The home name over the background, where its design and place put it.
struct StrataNameScene: View {
    let name: StrataHomeName
    var tint: [Color]? = nil
    var playing = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size, text = name.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                let short = min(size.width, size.height)
                let wide = min(size.width * 0.86, short * 0.95 * CGFloat(name.size)), tall = min(size.height * 0.34, short * 0.28 * CGFloat(name.size))
                let spot = name.place.spot
                StrataNameArt(name: name, text: text, tint: tint, moving: playing && name.moves && !reduceMotion)
                    .frame(width: wide, height: tall)
                    .position(x: min(max(size.width * CGFloat(spot.x), wide / 2 + 14), size.width - wide / 2 - 14),
                              y: min(max(size.height * CGFloat(spot.y), tall / 2 + 24), size.height - tall / 2 - 16))
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The name drawn into a given space.
struct StrataNameArt: View {
    let name: StrataHomeName
    let text: String
    var tint: [Color]? = nil
    var moving = true
    private var fill: LinearGradient { LinearGradient(colors: name.colors(tint), startPoint: .topLeading, endPoint: .bottomTrailing) }
    private var glow: Color { name.colors(tint).first ?? .white }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !moving)) { context in
            GeometryReader { geometry in
                let time = moving ? context.date.timeIntervalSinceReferenceDate : 0
                // One slow breath, from 0 to 1, about every ten seconds.
                let breath = moving ? 0.5 + 0.5 * sin(time * 2 * Double.pi / 10) : 0.5
                ZStack {
                    art(geometry.size, breath: breath)
                    // A soft light passes over the letters now and then.
                    if moving { light(geometry.size, time: time).mask(art(geometry.size, breath: breath)) }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .opacity(min(1, 0.72 * name.strength))
            }
        }
    }
    private func light(_ size: CGSize, time: Double) -> some View {
        let pass = (time.truncatingRemainder(dividingBy: 12)) / 4
        return LinearGradient(colors: [.clear, .white.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing)
            .frame(width: size.width * 0.3)
            .offset(x: size.width * CGFloat(min(1.4, pass) - 0.7))
            .opacity(pass < 1.4 ? 1 : 0)
    }
    private func line(_ text: Text, _ width: CGFloat) -> some View { text.lineLimit(1).minimumScaleFactor(0.25).frame(maxWidth: width) }
    private func rule(_ width: CGFloat) -> some View {
        LinearGradient(colors: [glow.opacity(0), glow.opacity(0.8), glow.opacity(0)], startPoint: .leading, endPoint: .trailing).frame(width: width, height: 1)
    }
    @ViewBuilder private func art(_ size: CGSize, breath: Double) -> some View {
        let w = size.width, h = size.height
        switch name.design {
        case .signature:
            VStack(spacing: -h * 0.06) {
                line(Text(text).font(.custom(StrataFonts.named("AlexBrush-Regular"), fixedSize: h * 0.66)), w)
                StrataFlourish().stroke(fill, style: StrokeStyle(lineWidth: max(1, h * 0.014), lineCap: .round)).frame(width: w * 0.7, height: h * 0.2)
            }
            .foregroundStyle(fill).rotationEffect(.degrees(-4)).shadow(color: .black.opacity(0.35), radius: 5, y: 2)
        case .horizon:
            VStack(spacing: h * 0.12) {
                line(Text(text.uppercased()).font(.system(size: h * 0.26, weight: .thin)).tracking(h * 0.13), w)
                rule(w * CGFloat(0.8 + 0.12 * breath))
            }
            .foregroundStyle(fill).shadow(color: .black.opacity(0.4), radius: 4, y: 1)
        case .gallery:
            VStack(spacing: h * 0.07) {
                rule(w * 0.24)
                line(Text(text).font(.custom("Didot", fixedSize: h * 0.38)), w)
                line(Text(verbatim: "EST. \(Calendar(identifier: .gregorian).component(.year, from: Date()))").font(.system(size: h * 0.12, weight: .medium)).tracking(h * 0.09), w)
                    .opacity(0.65)
                rule(w * 0.24)
            }
            .foregroundStyle(fill).shadow(color: .black.opacity(0.4), radius: 4, y: 1)
        case .monogram:
            ZStack {
                Text(String(text.prefix(1)).uppercased()).font(.custom(StrataFonts.named("CinzelDecorative-Bold"), fixedSize: h * 0.98))
                    .opacity(0.16 + 0.07 * breath)
                line(Text(text.uppercased()).font(.system(size: h * 0.17, weight: .regular, design: .serif)).tracking(h * 0.08), w)
                    .offset(y: h * 0.16)
            }
            .foregroundStyle(fill).shadow(color: .black.opacity(0.3), radius: 4, y: 1)
        case .aura:
            ZStack {
                Ellipse().fill(RadialGradient(colors: [glow.opacity(0.28 + 0.14 * breath), glow.opacity(0)], center: .center, startRadius: 0, endRadius: w * 0.42))
                    .frame(width: w, height: h * CGFloat(0.85 + 0.15 * breath))
                line(Text(text).font(.system(size: h * 0.34, weight: .light, design: .rounded)).tracking(h * 0.03), w * 0.94)
                    .foregroundStyle(fill).shadow(color: glow.opacity(0.7), radius: h * CGFloat(0.05 + 0.06 * breath))
            }
        }
    }
}

/// One stroke under a signature.
private struct StrataFlourish: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control1: CGPoint(x: rect.width * 0.3, y: rect.maxY * 1.1), control2: CGPoint(x: rect.width * 0.68, y: rect.minY))
        return path
    }
}
