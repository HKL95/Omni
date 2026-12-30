import CoreGraphics
import Foundation

/// The bytes between the two phones. Pure (no app types), so a test can compile it alone: Tests/pad-link-tests.
/// Each link starts with the four-digit code as ASCII, the host answers with one byte 1, then one eight-byte frame
/// per change, repeated about four times a second.
enum StrataPadLinkWire {
    static let type = "_omnipad._tcp"
    static let codeSize = 4, frameSize = 8

    /// Eight bytes: the buttons (little endian), then the sticks' x and y as signed bytes.
    static func frame(buttons: UInt32, left: CGPoint, right: CGPoint) -> Data {
        var data = Data()
        data.append(UInt8(buttons & 0xff))
        data.append(UInt8((buttons >> 8) & 0xff))
        data.append(UInt8((buttons >> 16) & 0xff))
        data.append(UInt8(buttons >> 24))
        for value in [left.x, left.y, right.x, right.y] {
            data.append(UInt8(bitPattern: axis(value)))
        }
        return data
    }

    static func decode(_ data: Data) -> (buttons: UInt32, left: CGPoint, right: CGPoint)? {
        guard data.count == frameSize else { return nil }
        let bytes = [UInt8](data)
        let buttons = UInt32(bytes[0]) | (UInt32(bytes[1]) << 8) | (UInt32(bytes[2]) << 16) | (UInt32(bytes[3]) << 24)
        return (buttons, CGPoint(x: point(bytes[4]), y: point(bytes[5])), CGPoint(x: point(bytes[6]), y: point(bytes[7])))
    }

    /// Sticks are -1 to 1 on screen; a value outside that, or not a number, is held at the edge or the middle.
    static func axis(_ value: CGFloat) -> Int8 {
        guard value.isFinite else { return 0 }
        return Int8((max(-1, min(1, Double(value))) * 127).rounded())
    }
    static func point(_ byte: UInt8) -> CGFloat {
        max(-1, min(1, CGFloat(Int8(bitPattern: byte)) / 127))
    }
}
