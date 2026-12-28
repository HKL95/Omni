import Foundation
func check(_ ok: Bool, _ what: String) { if !ok { print("FAILED: " + what); exit(1) } }
typealias Layout = StrataPadLayout
typealias Part = StrataPadLayout.Part
// Detection
check(Layout.detect(["viewDidLoad", "buttonA"]) == nil, "no controller support")
check(Layout.detect(["extendedGamepad", "leftThumbstick", "buttonA", "buttonB", "buttonMenu"]) == [.leftStick, .a, .b, .menu], "only what the game reads")
check(Layout.detect(["physicalInputProfile", "elements"]) == Set(Part.allCases).subtracting([.l3, .r3]), "a whole controller when it can't be told")
// Nothing overlaps or leaves the screen, on small and large iPhones
let all = Set(Part.allCases)
for (width, height, tall) in [(667.0, 375.0, false), (844, 390, false), (956, 440, false), (1180, 820, false), (375, 667, true), (390, 844, true), (440, 956, true)] {
    let layout = Layout.automatic(all.subtracting([.l3, .r3])), places = (tall ? layout.portrait : layout.landscape).filter { !$0.value.hidden }
    check(places.count == 13, "every part has a place")
    let round: Set<Part> = [.leftStick, .rightStick, .dpad, .a, .b, .x, .y, .menu, .options]
    for (part, place) in places {
        let x = place.x * width, y = place.y * height, size = part.size
        check(x - size.width / 2 >= 0 && x + size.width / 2 <= width && y - size.height / 2 >= -1 && y + size.height / 2 <= height + 14, "\(part) leaves \(width)x\(height)")
        for (other, there) in places where other.rawValue > part.rawValue {
            let dx = abs(x - there.x * width), dy = abs(y - there.y * height)
            let wide = (size.width + other.size.width) / 2 - 8, high = (size.height + other.size.height) / 2 - 8
            let circles = round.contains(part) && round.contains(other)
            let apart: Bool = circles ? (dx * dx + dy * dy).squareRoot() >= wide : (dx >= wide || dy >= high)
            check(apart, "\(part) and \(other) overlap on \(width)x\(height)")
        }
    }
}
// The file
var mine = Layout.automatic([.a, .leftStick]); mine.on = true; mine.landscape[.a]!.x = 0.5; mine.show(.b, true); mine.opacity = 0.8
let back = Layout(try! mine.data(defaults: .automatic(all)))
check(back == mine && back!.custom && back!.shows(.b) && !back!.shows(.x), "round trip")
check(Layout(Data("junk".utf8)) == nil, "a damaged file is not used")
check(Layout.fileName("shared:com.a.b_1.app/é") == "shared_com.a.b_1.app__.plist", "file name")
// A small program with one section of names
func le(_ value: Int) -> [UInt8] { var bytes: [UInt8] = []; for step in 0..<4 { bytes.append(UInt8((value >> (step * 8)) & 255)) }; return bytes }
func text(_ value: String) -> [UInt8] { var bytes = Array(value.utf8); while bytes.count < 16 { bytes.append(0) }; return bytes }
func zeros(_ count: Int) -> [UInt8] { [UInt8](repeating: 0, count: count) }
let names = Array("extendedGamepad\0dpad\0buttonA\0".utf8)
var program: [UInt8] = []
for value in [0xfeedfacf, 0x0100000c, 0, 6, 1, 152, 0, 0, 0x19, 152] { program += le(value) }
program += text("__TEXT"); program += zeros(40); program += le(1); program += le(0)
program += text("__objc_methname"); program += text("__TEXT")
for value in [0, 0, names.count, 0, 184] { program += le(value) }
program += zeros(28)
check(program.count == 184, "header")
program += names
check(StrataMethodNames.read(Data(program)) == ["extendedGamepad", "dpad", "buttonA"], "names in a program")
check(StrataMethodNames.read(Data(program.prefix(190))).isEmpty && StrataMethodNames.read(Data(program.prefix(100))).isEmpty, "a cut-off file is harmless")
if CommandLine.arguments.count > 1 { let found = StrataMethodNames.read(try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))); print(found.count, found.contains("extendedGamepad")) }
print("PASS: pad.")
