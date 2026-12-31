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
// The hello: four digits, then the phone's own token. Anything else is refused.
let token = (0..<16).map { UInt8($0 * 7) }
let hello = StrataPadLinkWire.hello(code: "0427", token: token)
check(hello?.count == StrataPadLinkWire.helloSize, "hello is twenty bytes")
let parsed = hello.flatMap(StrataPadLinkWire.parseHello)
check(parsed?.code == "0427" && parsed?.token == token, "code and token come back")
check(StrataPadLinkWire.hello(code: "12a4", token: token) == nil, "letters are not a code")
check(StrataPadLinkWire.hello(code: "123", token: token) == nil, "three digits are not a code")
check(StrataPadLinkWire.hello(code: "1234", token: [1, 2]) == nil, "a short token is refused")
check(StrataPadLinkWire.parseHello(Data(repeating: 0, count: 19)) == nil, "a short hello is refused")

// The name: one length byte, then the name, cut to the limit.
let field = StrataPadLinkWire.nameField("Kin’s iPhone")
check(Int(field[0]) == field.count - 1 && StrataPadLinkWire.name(field.dropFirst()) == "Kin’s iPhone", "name comes back")
let long = StrataPadLinkWire.nameField(String(repeating: "a", count: 200))
check(long[0] == UInt8(StrataPadLinkWire.nameLimit) && long.count == StrataPadLinkWire.nameLimit + 1, "long names are cut")
check(StrataPadLinkWire.nameField("").count == 1, "an empty name is a zero length")

// Reconnecting: connect when found, give up on a stuck try, notice a silent game phone, search again when lost.
func act(_ wanted: Bool = true, linked: Bool = false, connecting: Double? = nil, quiet: Double = 0, retry: Double = 0, found: Bool = true, searching: Double = 0) -> StrataPadLinkPolicy.Action {
    StrataPadLinkPolicy.next(.init(wanted: wanted, linked: linked, connectingFor: connecting, quietFor: quiet, retryIn: retry, found: found, searchingFor: searching))
}
check(act() == .connect, "a saved game phone that is found is joined")
check(act(false) == .nothing, "nothing happens once the controller is closed")
check(act(retry: 1) == .nothing, "waits before the next try")
check(act(connecting: 2) == .nothing, "a try in progress is left alone")
check(act(connecting: 7) == .giveUp, "a stuck try is given up, so another can follow")
check(act(linked: true, quiet: 1) == .nothing, "a live link is kept")
check(act(linked: true, quiet: 5) == .lost, "a silent game phone counts as gone")
check(act(found: false, searching: 2) == .nothing, "keeps looking")
check(act(found: false, searching: 11) == .searchAgain, "a stale search starts over")
let replies = [StrataPadLinkWire.refused, StrataPadLinkWire.accepted, StrataPadLinkWire.playing, StrataPadLinkWire.waiting, StrataPadLinkWire.busy]
check(Set(replies).count == replies.count, "every reply byte is different")

print("PASS: pad link.")
