import CoreGraphics
import Foundation

/// The bytes between the two phones. Pure (no app types), so a test can compile it alone: Tests/pad-link-tests.
/// A link starts with a hello: the four-digit code as ASCII, then the controller phone's own 16-byte token.
/// Then the controller's name (one length byte, then the name). The game phone answers with one byte 1 when it
/// accepts. After that, one eight-byte frame per change, repeated about four times a second.
/// A phone whose token the game phone already trusts needs no code, so it can reconnect by itself.
enum StrataPadLinkWire {
    static let type = "_omnipad._tcp"
    static let codeSize = 4, tokenSize = 16, frameSize = 8, nameLimit = 64
    static let helloSize = codeSize + tokenSize

    /// The first bytes of a link. Nil unless the code is four digits and the token is sixteen bytes.
    static func hello(code: String, token: [UInt8]) -> Data? {
        guard code.count == codeSize, code.allSatisfy({ $0.isASCII && $0.isNumber }), token.count == tokenSize else { return nil }
        return Data(code.utf8) + Data(token)
    }
    /// The code and the token of a hello, or nil when it is the wrong size.
    static func parseHello(_ data: Data) -> (code: String, token: [UInt8])? {
        guard data.count == helloSize, let code = String(data: data.prefix(codeSize), encoding: .ascii) else { return nil }
        return (code, [UInt8](data.suffix(tokenSize)))
    }
    /// A name as sent after the hello: one length byte, then the UTF-8 name, cut to `nameLimit` bytes.
    static func nameField(_ name: String) -> Data {
        let bytes = Array(name.utf8.prefix(nameLimit))
        return Data([UInt8(bytes.count)] + bytes)
    }
    /// The name's length byte, then how many bytes it says.
    static func nameLength(_ byte: UInt8) -> Int { Int(byte) }
    static func name(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }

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
