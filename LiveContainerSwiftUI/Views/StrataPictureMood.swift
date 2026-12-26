import Foundation
import CoreGraphics

/// What a picture feels like, in a few numbers from 0 to 1. Drives the Smart background.
struct StrataPictureMood: Equatable {
    enum Effect: String { case flow, water, silk, glass, aurora, dust }
    /// Position on the colour wheel of its most colourful parts.
    var hue: Double
    var saturation: Double
    var brightness: Double
    /// How much neighbouring parts differ: high for busy pictures.
    var detail: Double

    var grey: Bool { saturation < 0.18 }
    var effect: Effect {
        if grey { return brightness > 0.55 ? .glass : .dust }
        switch hue {
        case 0.20..<0.42: return .aurora
        case 0.42..<0.64: return .water
        case 0.64..<0.92: return brightness < 0.28 ? .aurora : .silk
        default: return brightness < 0.25 ? .dust : .flow
        }
    }
    /// How strongly the picture itself should stay visible: busy ones keep their detail, glaring ones step back.
    var strength: Double { min(0.85, max(0.45, 0.6 + detail * 1.2 - max(0, brightness - 0.6) * 0.6)) }

    /// Reads RGBA bytes of a small square picture.
    init?(pixels: [UInt8], side: Int) {
        guard side > 1, pixels.count >= side * side * 4 else { return nil }
        var light: [Double] = [], colours: [(hue: Double, saturation: Double, weight: Double)] = []
        for index in 0..<(side * side) {
            let r = Double(pixels[index * 4]) / 255, g = Double(pixels[index * 4 + 1]) / 255, b = Double(pixels[index * 4 + 2]) / 255
            light.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
            let high = max(r, g, b), spread = high - min(r, g, b)
            guard high > 0, spread > 0 else { colours.append((0, 0, 0)); continue }
            var turn = high == r ? (g - b) / spread : high == g ? 2 + (b - r) / spread : 4 + (r - g) / spread
            if turn < 0 { turn += 6 }
            colours.append((turn / 6, spread / high, spread))
        }
        let vivid = colours.sorted { $0.weight > $1.weight }.prefix(max(1, colours.count / 5))
        // Averaged around the wheel, so reds on both sides of zero don't become cyan.
        var x = 0.0, y = 0.0, strong = 0.0
        for item in vivid { x += cos(item.hue * 2 * .pi) * item.weight; y += sin(item.hue * 2 * .pi) * item.weight; strong += item.saturation * min(1, item.weight * 3) }
        var angle = atan2(y, x) / (2 * .pi); if angle < 0 { angle += 1 }
        var difference = 0.0
        for row in 0..<side { for column in 1..<side { difference += abs(light[row * side + column] - light[row * side + column - 1]) } }
        hue = angle
        saturation = strong / Double(vivid.count)
        brightness = light.reduce(0, +) / Double(light.count)
        detail = min(1, difference / Double(side * (side - 1)))
    }
}
