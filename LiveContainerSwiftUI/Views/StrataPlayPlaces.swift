import CoreGraphics
import Foundation

/// Sizes and places of what sits over a game: the corner picture, the handle and the guide.
enum StrataPlaces {
    enum Edge: String { case top, left, right, bottom }
    struct Insets { var top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0 }

    /// A small copy of a window, in the corner of `room` nearest to `point`. The game's shape stays.
    static func corner(_ size: CGSize, near point: CGPoint, in room: CGRect) -> CGRect {
        let longest = max(size.width, size.height, 1), scale = min(1, 0.31 * max(room.width, room.height) / longest)
        let width = size.width * scale, height = size.height * scale, gap: CGFloat = 12
        let x = point.x < room.midX ? room.minX + gap : room.maxX - gap - width
        let y = point.y < room.midY ? room.minY + gap : room.maxY - gap - height
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Where the handle listens: much larger than what is seen of it. Its short side lies across the edge.
    static let reach = CGSize(width: 92, height: 44)

    /// The handle sits on one edge, `part` of the way along it, and gives way to what is in `blocked`.
    static func handle(_ saved: String, size: CGSize, insets: Insets, blocked: [CGRect] = []) -> (edge: Edge, center: CGPoint) {
        let words = saved.split(separator: ":"), edge = words.first.flatMap { Edge(rawValue: String($0)) } ?? .top
        let number = words.count > 1 ? Double(words[1]) ?? 0.5 : 0.5
        let part = CGFloat(min(0.94, max(0.06, number.isFinite ? number : 0.5)))
        // Beside the camera or the Home indicator, not under it.
        func away(_ inset: CGFloat) -> CGFloat { inset > 24 ? inset + 2 : inset + 15 }
        func spot(_ edge: Edge, _ part: CGFloat) -> CGPoint {
            switch edge {
            case .top: return CGPoint(x: size.width * part, y: away(insets.top))
            case .bottom: return CGPoint(x: size.width * part, y: size.height - insets.bottom - 15)
            case .left: return CGPoint(x: away(insets.left), y: size.height * part)
            case .right: return CGPoint(x: size.width - away(insets.right), y: size.height * part)
            }
        }
        func free(_ edge: Edge, _ point: CGPoint) -> Bool {
            let upright = edge == .left || edge == .right, wide = upright ? reach.height : reach.width, high = upright ? reach.width : reach.height
            let own = CGRect(x: point.x - wide / 2, y: point.y - high / 2, width: wide, height: high)
            return !blocked.contains { $0.intersects(own) }
        }
        guard !blocked.isEmpty, !free(edge, spot(edge, part)) else { return (edge, spot(edge, part)) }
        // The nearest free place on its own edge, then on another one.
        for next in [edge] + [Edge.top, .left, .right, .bottom].filter({ $0 != edge }) {
            let start = next == edge ? part : 0.5
            for step in 1...44 {
                for way in [CGFloat(step), -CGFloat(step)] {
                    let place = start + way * 0.02
                    if (0.06...0.94).contains(place), free(next, spot(next, place)) { return (next, spot(next, place)) }
                }
            }
        }
        return (edge, spot(edge, part))
    }
    /// What a window becomes when it is let go at an edge of the screen: 0 and 1 are the halves, 2 is full size, -1 nothing.
    static func zone(_ point: CGPoint, in room: CGRect, from start: CGPoint) -> Int {
        // Only a finger that went toward an edge means it. A window that already stands there can be moved along it.
        let found = zone(point, in: room), dx = point.x - start.x, dy = point.y - start.y, far: CGFloat = 30
        switch found {
        case 2: return dy < -far ? found : -1
        case 0: return dx < -far ? found : -1
        case 1: return (room.width > room.height ? dx : dy) > far ? found : -1
        default: return -1
        }
    }
    static func zone(_ point: CGPoint, in room: CGRect) -> Int {
        if point.y < room.minY + 8 { return 2 }
        if room.width > room.height { return point.x < room.minX + 22 ? 0 : point.x > room.maxX - 22 ? 1 : -1 }
        return point.y > room.maxY - 26 ? 1 : -1
    }
    static func snap(_ point: CGPoint, size: CGSize) -> String {
        guard size.width > 1, size.height > 1 else { return "top:0.5" }
        let ways: [(Edge, CGFloat)] = [(.top, point.y), (.left, point.x), (.right, size.width - point.x), (.bottom, size.height - point.y)]
        let edge = ways.min { $0.1 < $1.1 }?.0 ?? .top
        let part = edge == .top || edge == .bottom ? point.x / size.width : point.y / size.height
        return edge.rawValue + ":" + String(format: "%.3f", Double(min(0.94, max(0.06, part))))
    }

    /// The guide: beside the game in landscape, in the lower part in portrait.
    static func panel(_ saved: [Double]?, in room: CGRect) -> CGRect {
        var frame: CGRect
        if let saved, saved.count == 4, saved.allSatisfy(\.isFinite) {
            frame = CGRect(x: room.minX + CGFloat(saved[0]) * room.width, y: room.minY + CGFloat(saved[1]) * room.height, width: CGFloat(saved[2]) * room.width, height: CGFloat(saved[3]) * room.height)
        } else if room.width > room.height {
            let width = min(420, max(280, room.width * 0.4))
            frame = CGRect(x: room.maxX - width, y: room.minY, width: width, height: room.height)
        } else {
            let height = room.height * 0.44
            frame = CGRect(x: room.minX, y: room.maxY - height, width: room.width, height: height)
        }
        return keep(frame, in: room)
    }
    /// Never smaller than its own buttons, nor off the screen.
    static func keep(_ frame: CGRect, in room: CGRect) -> CGRect {
        let width = min(room.width, max(260, frame.width)), height = min(room.height, max(170, frame.height))
        return CGRect(x: min(room.maxX - width, max(room.minX, frame.minX)), y: min(room.maxY - height, max(room.minY, frame.minY)), width: width, height: height)
    }
    /// Where a place on the screen is after the iPhone turned, so that it stays on the same spot of the glass at the same size.
    /// The ways are UIInterfaceOrientation's numbers: 1 upright, 2 upside down, 3 home bar right, 4 home bar left.
    static func turn(_ rect: CGRect, from: Int, to: Int, screen: CGSize) -> CGRect {
        let short = min(screen.width, screen.height), long = max(screen.width, screen.height)
        let glass: CGRect
        switch from {
        case 2: glass = CGRect(x: short - rect.maxX, y: long - rect.maxY, width: rect.width, height: rect.height)
        case 3: glass = CGRect(x: short - rect.maxY, y: rect.minX, width: rect.height, height: rect.width)
        case 4: glass = CGRect(x: rect.minY, y: long - rect.maxX, width: rect.height, height: rect.width)
        default: glass = rect
        }
        switch to {
        case 2: return CGRect(x: short - glass.maxX, y: long - glass.maxY, width: glass.width, height: glass.height)
        case 3: return CGRect(x: glass.minY, y: short - glass.maxX, width: glass.height, height: glass.width)
        case 4: return CGRect(x: long - glass.maxY, y: glass.minX, width: glass.height, height: glass.width)
        default: return glass
        }
    }
    static func part(_ frame: CGRect, of room: CGRect) -> [Double] {
        guard room.width > 1, room.height > 1 else { return [] }
        return [Double((frame.minX - room.minX) / room.width), Double((frame.minY - room.minY) / room.height), Double(frame.width / room.width), Double(frame.height / room.height)]
    }

    /// What was typed: an address, or words to search for.
    static func address(_ typed: String) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return URL(string: text) }
        let host = text.split(separator: "/").first.map(String.init) ?? text
        if !text.contains(" "), host.contains("."), !host.hasPrefix("."), !host.hasSuffix("."), let last = host.split(separator: ".").last, last.count > 1, last.allSatisfy(\.isLetter) { return URL(string: "https://" + text) }
        return search(text)
    }
    static func search(_ words: String, videos: Bool = false) -> URL? {
        var link = URLComponents(string: videos ? "https://m.youtube.com/results" : "https://duckduckgo.com/")
        link?.queryItems = [URLQueryItem(name: videos ? "search_query" : "q", value: words)]
        return link?.url
    }
}
