import Foundation
import CoreGraphics

/// Where a game's window was, kept as parts of the screen so that it fits whichever way the iPhone is held.
@objcMembers final class StrataWindowPlace: NSObject {
    static let key = "StrataWindowPlaces", rememberKey = "StrataWindowRemember", fullKey = "LCLaunchMultitaskMaximized"
    static let handleKey = "StrataWindowHandle"

    /// A size and place for a new window: large, in the middle, and a little lower for each one already open.
    static func usual(room: CGRect, others: Int) -> CGRect {
        let step = CGFloat(26 * (others % 4)), bar: CGFloat = 44
        var size = CGSize.zero
        if room.width > room.height {
            size.height = min(room.height - 12, 320 + bar)
            size.width = min(room.width - 40, (size.height - bar) * 1.6)
        } else {
            size.width = min(room.width - 32, 380)
            size.height = min(room.height - 40, size.width * 1.4 + bar)
        }
        let frame = CGRect(x: room.midX - size.width / 2 + step, y: room.midY - size.height / 2 + step, width: size.width, height: size.height)
        return fit(frame, room: room)
    }
    /// Never smaller than its bar with a name and three buttons, never larger than the screen, and all of it in sight.
    static func fit(_ frame: CGRect, room: CGRect) -> CGRect {
        guard sound(room) else { return CGRect(x: 0, y: 0, width: 320, height: 320) }
        guard sound(frame) else { return usual(room: room, others: 0) }
        let width = min(room.width, max(220, frame.width)).rounded(.down), height = min(room.height, max(180, frame.height)).rounded(.down)
        let x = min(room.maxX - width, max(room.minX, frame.minX)), y = min(room.maxY - height, max(room.minY, frame.minY))
        return CGRect(x: x, y: y, width: width, height: height)
    }
    private static func sound(_ frame: CGRect) -> Bool {
        [frame.origin.x, frame.origin.y, frame.size.width, frame.size.height].allSatisfy { $0.isFinite } && frame.size.width > 1 && frame.size.height > 1
    }
    /// The small picture of a game in a corner: how much it shrinks, and where its middle goes.
    static func cornerScale(_ size: CGSize, room: CGRect) -> CGFloat {
        guard size.width > 1, size.height > 1, sound(room) else { return 0.3 }
        let wide = size.width > size.height
        let side = min(room.width, room.height)
        return min(1, side * (wide ? 0.52 : 0.62) / max(size.width, size.height))
    }
    /// The corner nearest to where it was dropped.
    static func cornerCenter(_ shown: CGSize, near point: CGPoint, room: CGRect) -> CGPoint {
        let x = point.x < room.midX ? room.minX + 12 + shown.width / 2 : room.maxX - 12 - shown.width / 2
        let y = point.y < room.midY ? room.minY + 12 + shown.height / 2 : room.maxY - 12 - shown.height / 2
        return CGPoint(x: x, y: y)
    }

    // MARK: Remembered for each game
    private static func all(_ defaults: UserDefaults) -> [String: [String: Any]] { defaults.dictionary(forKey: key) as? [String: [String: Any]] ?? [:] }
    private static func remembers(_ defaults: UserDefaults) -> Bool { defaults.object(forKey: rememberKey) as? Bool ?? true }
    private static func side(_ room: CGRect) -> String { room.width > room.height ? "wide" : "tall" }

    static func startsFull(_ game: String, defaults: UserDefaults, own: UserDefaults) -> Bool {
        if remembers(defaults), let full = all(defaults)[game]?["full"] as? Bool { return full }
        return own.object(forKey: fullKey) as? Bool ?? true
    }
    static func save(full: Bool, game: String, defaults: UserDefaults) {
        var places = all(defaults)
        guard places[game]?["full"] as? Bool != full else { return }
        places[game, default: [:]]["full"] = full
        defaults.set(places, forKey: key)
    }
    static func save(frame: CGRect, room: CGRect, game: String, defaults: UserDefaults) {
        guard sound(frame), sound(room) else { return }
        var places = all(defaults)
        places[game, default: [:]][side(room)] = [(frame.minX - room.minX) / room.width, (frame.minY - room.minY) / room.height, frame.width / room.width, frame.height / room.height].map { Double($0) }
        defaults.set(places, forKey: key)
    }
    /// Where this game's window goes now.
    static func frame(_ game: String, room: CGRect, others: Int, defaults: UserDefaults) -> CGRect {
        guard remembers(defaults), let part = all(defaults)[game]?[side(room)] as? [Double], part.count == 4 else { return usual(room: room, others: others) }
        let frame = CGRect(x: room.minX + CGFloat(part[0]) * room.width, y: room.minY + CGFloat(part[1]) * room.height, width: CGFloat(part[2]) * room.width, height: CGFloat(part[3]) * room.height)
        return fit(frame, room: room)
    }
}
