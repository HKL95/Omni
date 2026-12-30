import CoreGraphics
import Foundation

func check(_ ok: Bool, _ what: String, line: Int = #line) { if !ok { print("FAIL line \(line): \(what)"); exit(1) } }

// Frames are eight bytes and come back as they went out.
let buttons: UInt32 = 0x8000_0000 | (1 << 0) | (1 << 15) | (1 << 12)
let frame = StrataPadLinkWire.frame(buttons: buttons, left: CGPoint(x: 0.5, y: -1), right: CGPoint(x: 0, y: 1))
check(frame.count == StrataPadLinkWire.frameSize, "frame is eight bytes")
let back = StrataPadLinkWire.decode(frame)
check(back?.buttons == buttons, "buttons come back, high bit included")
check(abs((back?.left.x ?? 9) - 0.5) < 0.01 && (back?.left.y ?? 9) == -1, "left stick comes back")
check(back?.right.x == 0 && back?.right.y == 1, "right stick comes back")

// Values past the edge are held at the edge; not-a-number and infinity read as centre.
let wild = StrataPadLinkWire.frame(buttons: 0, left: CGPoint(x: 7, y: -7), right: CGPoint(x: CGFloat.nan, y: CGFloat.infinity))
let clamped = StrataPadLinkWire.decode(wild)
check(clamped?.left == CGPoint(x: 1, y: -1), "sticks are held at the edge")
check(clamped?.right == CGPoint(x: 0, y: 0), "not-a-number and infinity read as centre")

// Any other length is refused.
check(StrataPadLinkWire.decode(Data(repeating: 0, count: 7)) == nil, "short frame refused")
check(StrataPadLinkWire.decode(Data(repeating: 0, count: 9)) == nil, "long frame refused")

// Every button bit survives.
for bit in 0..<32 {
    let mask = UInt32(1) << UInt32(bit)
    check(StrataPadLinkWire.decode(StrataPadLinkWire.frame(buttons: mask, left: .zero, right: .zero))?.buttons == mask, "bit \(bit)")
}
print("PASS: pad link.")
