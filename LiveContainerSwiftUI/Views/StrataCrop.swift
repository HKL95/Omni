import Foundation
import CoreGraphics

/// Which part of a picture fills a frame. Everything is relative, so it doesn't depend on the screen.
struct StrataCrop: Equatable {
    static let closest: CGFloat = 8
    var zoom: CGFloat = 1
    var center = CGPoint(x: 0.5, y: 0.5)

    /// The visible part, from 0 to 1, for a frame `ratio` times as wide as it is tall.
    func rect(image: CGSize, ratio: CGFloat) -> CGRect {
        guard image.width > 0, image.height > 0, ratio > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let own = image.width / image.height
        let scale = min(Self.closest, max(1, zoom))
        let width = min(1, ratio / own) / scale, height = min(1, own / ratio) / scale
        let x = min(1 - width / 2, max(width / 2, center.x)), y = min(1 - height / 2, max(height / 2, center.y))
        return CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
    }
    /// The part to save so that its middle fills this frame exactly as chosen, and reaches as far as the picture allows for frames of `others`.
    func rect(image: CGSize, ratio: CGFloat, others: [CGFloat]) -> CGRect {
        let own = rect(image: image, ratio: ratio)
        // The same distance on both sides, or the middle would move.
        let roomX = 2 * min(own.midX, 1 - own.midX), roomY = 2 * min(own.midY, 1 - own.midY)
        var width = own.width, height = own.height
        for other in others {
            let wanted = rect(image: image, ratio: other)
            width = max(width, min(wanted.width, roomX)); height = max(height, min(wanted.height, roomY))
        }
        return CGRect(x: own.midX - width / 2, y: own.midY - height / 2, width: width, height: height)
    }
    /// Moves the frame itself across a picture shown whole at this size.
    mutating func slide(by distance: CGSize, picture: CGSize, image: CGSize, ratio: CGFloat) {
        guard picture.width > 0, picture.height > 0 else { return }
        let now = rect(image: image, ratio: ratio)
        center = CGPoint(x: now.midX + distance.width / picture.width, y: now.midY + distance.height / picture.height)
        settle(image: image, ratio: ratio)
    }
    /// Zooms while the spot under the fingers stays where it is. `anchor` runs from 0 to 1 across the frame.
    mutating func magnify(by factor: CGFloat, at anchor: CGPoint = CGPoint(x: 0.5, y: 0.5), image: CGSize, ratio: CGFloat) {
        guard factor.isFinite, factor > 0 else { return }
        let before = rect(image: image, ratio: ratio)
        let spot = CGPoint(x: before.minX + anchor.x * before.width, y: before.minY + anchor.y * before.height)
        zoom = min(Self.closest, max(1, zoom * factor))
        let size = rect(image: image, ratio: ratio).size
        center = CGPoint(x: spot.x + (0.5 - anchor.x) * size.width, y: spot.y + (0.5 - anchor.y) * size.height)
        settle(image: image, ratio: ratio)
    }
    private mutating func settle(image: CGSize, ratio: CGFloat) {
        let now = rect(image: image, ratio: ratio)
        center = CGPoint(x: now.midX, y: now.midY)
    }
    /// Whole pixels inside a picture of this size.
    static func pixels(_ rect: CGRect, in size: CGSize) -> CGRect {
        let x = min(size.width - 1, max(0, (rect.minX * size.width).rounded())), y = min(size.height - 1, max(0, (rect.minY * size.height).rounded()))
        return CGRect(x: x, y: y, width: max(1, min(size.width - x, (rect.width * size.width).rounded())), height: max(1, min(size.height - y, (rect.height * size.height).rounded())))
    }
    /// A video size: even numbers, no longer than `longest`.
    static func videoSize(_ size: CGSize, longest: CGFloat = 1920) -> CGSize {
        let scale = min(1, longest / max(size.width, size.height, 1))
        func even(_ value: CGFloat) -> CGFloat { max(2, (value * scale / 2).rounded() * 2) }
        return CGSize(width: even(size.width), height: even(size.height))
    }
}
