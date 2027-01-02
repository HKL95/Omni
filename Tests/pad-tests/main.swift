import CoreGraphics
import Foundation
func check(_ ok: Bool, _ what: String) { if !ok { print("FAILED: " + what); exit(1) } }
typealias Layout = StrataPadLayout
typealias Part = StrataPadLayout.Part
// Detection
check(Layout.detect(["viewDidLoad", "buttonA"]) == nil, "no controller support")
check(Layout.detect(["extendedGamepad", "leftThumbstick", "buttonA", "buttonB", "buttonMenu"]) == [.leftStick, .a, .b, .menu], "only what the game reads")
check(Layout.detect(["physicalInputProfile", "elements"]) == Set(Part.allCases).subtracting([.l3, .r3] + Part.macroButtons), "a whole controller when it can't be told")
// Nothing overlaps or leaves the screen, on small and large iPhones
let all = Set(Part.allCases).subtracting(Part.macroButtons)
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
// Standard layouts: clear of each other, the camera and the home bar on every iPhone
typealias Screen = StrataPadLayout.Screen
let round: Set<Part> = [.leftStick, .rightStick, .dpad, .a, .b, .x, .y, .menu, .options, .l3, .r3]
for screen in [Screen(width: 320, height: 568, top: 20), Screen(width: 375, height: 667, top: 20), Screen(width: 375, height: 812, top: 50, bottom: 34), Screen(width: 390, height: 844, top: 47, bottom: 34), Screen(width: 393, height: 852, top: 59, bottom: 34),
               Screen(width: 402, height: 874, top: 62, bottom: 34), Screen(width: 420, height: 912, top: 68, bottom: 34), Screen(width: 440, height: 956, top: 62, bottom: 34), Screen(width: 820, height: 1180, top: 24, bottom: 20)] {
    for style in Layout.Style.allCases {
        let layout = Layout.standard(style, all, screen), both = Layout.screens(screen)
        for (room, places) in [(both.wide, layout.landscape), (both.tall, layout.portrait)] {
            func box(_ part: Part) -> (x: Double, y: Double, w: Double, h: Double) { let p = places[part]!; return (p.x * room.width, p.y * room.height, part.size.width * p.scale, part.size.height * p.scale) }
            for part in Part.allCases where !part.isMacro {
                let one = box(part), what = "\(style) \(part) on \(room.width)x\(room.height)"
                check(one.x - one.w / 2 >= room.left && one.x + one.w / 2 <= room.width - room.right && one.y - one.h / 2 >= room.top && one.y + one.h / 2 <= room.height - room.bottom, what + " is covered")
                for other in Part.allCases where other.rawValue > part.rawValue && !other.isMacro {
                    let two = box(other), dx = abs(one.x - two.x), dy = abs(one.y - two.y)
                    let apart = round.contains(part) && round.contains(other) ? (dx * dx + dy * dy).squareRoot() >= (one.w + two.w) / 2 : dx >= (one.w + two.w) / 2 || dy >= (one.h + two.h) / 2
                    check(apart, what + " overlaps \(other)")
                }
            }
        }
        check(layout.preset == style && (layout.landscape[.dpad]!.y < layout.landscape[.leftStick]!.y) == (style == .playstation), "the sticks of \(style)")
        check(abs(layout.landscape[.leftStick]!.y - layout.landscape[.rightStick]!.y) < 1e-9 || style != .playstation, "even sticks")
    }
}
var kept = Layout.automatic([.a, .dpad]); kept.apply(.xbox, on: Screen(width: 390, height: 844, top: 47, bottom: 34)); check(kept.shows(.a) && !kept.shows(.y), "hidden stays hidden")
// The file
var mine = Layout.automatic([.a, .leftStick]); mine.on = true; mine.landscape[.a]!.x = 0.5; mine.show(.b, true); mine.opacity = 0.8
let back = Layout(try! mine.data(defaults: .automatic(all)))
check(back == mine && back!.custom && back!.shows(.b) && !back!.shows(.x), "round trip")
check(Layout(Data("junk".utf8)) == nil, "a damaged file is not used")
check(Layout.fileName("shared:com.a.b_1.app/é") == "shared_com.a.b_1.app__.plist", "file name")
// Older files, and everything new
var full = mine; full.style = .playstation; full.tell = false; full.colors = true; full.linked = false; full.sense = 1.5; full.turbo = 20; full.sends = [.a: .b]; full.modes = [.x: .turbo]; full.pictures = [.y: "a.png"]; full.cross = .separate; full.labels = [.a: "#bolt.fill", .b: "JUMP"]; full.preset = .xbox; full.also = [.r1: .a]; full.floating = true; full.dead = 0.2; full.diagonals = false; full.fades = true; full.apart = false
check(Layout(try! full.data(defaults: .automatic(all))) == full, "round trip of everything")
// Shapes, sizes and sticks
var shaped = Layout.automatic(all); shaped.outlines = [.a: .square, .l1: .circle]; shaped.widths = [.l2: 1.5, .a: 2]; shaped.heights = [.l2: 0.6]; shaped.alphas = [.b: 0.4]; shaped.hues = [.x: "red"]
shaped.stickLooks = [.leftStick: .knob]; shaped.knobs = [.leftStick: 0.7]; shaped.wholePicture = [.rightStick]; shaped.linkedShoulders = true; shaped.on = true; shaped.custom = true
check(Layout(try! shaped.data(defaults: .automatic(all))) == shaped, "shapes round trip")
check(shaped.size(.a).width == 108 && shaped.size(.a).height == 108 && shaped.size(.l1).width == 40 && shaped.size(.l2).width == 102 && shaped.size(.l2).height == 24 && shaped.size(.leftStick).width == 124, "sizes")
var apartness = Layout.automatic(all); let stays = apartness.landscape[.l2]!
apartness.move(.l1, x: 0.3, y: 0.5, wide: true, room: (width: 844, height: 390)); check(apartness.landscape[.l2]! == stays, "shoulders are free")
apartness.arrangeShoulders(stacked: true, wide: true, room: (width: 844, height: 390))
check(abs(apartness.landscape[.l1]!.x - apartness.landscape[.l2]!.x) < 1e-9 && apartness.landscape[.l2]!.y < apartness.landscape[.l1]!.y, "stacked")
apartness.plain(.l1); check(apartness.outlines[.l1] == nil, "plain again")
// Macro buttons and groups
var extra = Layout.automatic(all); check(Part.macroButtons.allSatisfy { extra.landscape[$0]?.hidden == true }, "macro buttons wait to be added")
extra.show(.m1, true); extra.arrange(all); check(extra.shows(.m1) && !extra.shows(.m2), "an added one stays")
check(Layout.bit(.m1) == 24 && Layout.bit(.m6) == 29, "macro bits")
extra.join(.menu, .options); check(extra.mates(.menu) == [.menu, .options] && extra.mates(.a).count == 4, "joined")
extra.leave(.a); check(extra.mates(.a) == [.a] && extra.mates(.b).count == 3, "left")
extra.on = true; check(Layout(try! extra.data(defaults: .automatic(all))) == extra, "groups round trip")
// Arranging
let room: Layout.Room = (width: 844, height: 390)
func gap(_ layout: Layout, _ one: Layout.Part, _ two: Layout.Part) -> (Double, Double) { ((layout.landscape[one]!.x - layout.landscape[two]!.x) * room.width, (layout.landscape[one]!.y - layout.landscape[two]!.y) * room.height) }
var pad = Layout.automatic(all); pad.move(.a, x: 0.5, y: 0.6, wide: true, room: room)
check(abs(pad.landscape[.a]!.x - 0.5) < 1e-9 && abs(gap(pad, .a, .y).0 - gap(.automatic(all), .a, .y).0) < 1e-6 && abs(gap(pad, .a, .y).1 - gap(.automatic(all), .a, .y).1) < 1e-6, "the four move as one")
pad.move(.a, x: 5, y: 5, wide: true, room: room)
check(pad.landscape[.b]!.x * room.width <= room.width - 27 + 0.001 && abs(gap(pad, .a, .y).1 - gap(.automatic(all), .a, .y).1) < 1e-6, "stopped at the edge in shape")
pad.linked = false; let before = pad.landscape[.b]!; pad.move(.a, x: 0.4, y: 0.4, wide: true, room: room); check(pad.landscape[.b]! == before, "alone")
pad.align(wide: true, room: room)
let up = gap(pad, .a, .y), across = gap(pad, .b, .x)
check(abs(up.0) < 1e-6 && abs(across.1) < 1e-6 && abs(up.1 - across.0) < 1e-6 && up.1 > 54, "an even diamond \(up) \(across)")
pad.linked = true; pad.resize(.a, to: 1.5, wide: true)
check(Layout.faces.allSatisfy { abs(pad.landscape[$0]!.scale - 1.5) < 1e-9 } && abs(gap(pad, .a, .y).1 - up.1 * 1.5) < 1e-6, "grown in shape")
pad.landscape[.l1] = .init(x: 0.2, y: 0.3, scale: 1.2); pad.mirror(.l1, wide: true)
check(abs(pad.landscape[.r1]!.x - 0.8) < 1e-9 && pad.landscape[.r1]!.scale == 1.2 && Layout.twin(.r1) == .l1 && Layout.twin(.a) == nil, "mirror")
let line = pad.snap(.r3, x: 0.503, y: 0.305, wide: true, room: room); check(line.x == 0.5 && abs(line.y! - 0.3) < 1e-9, "snap")
check(pad.snap(.r3, x: 0.47, y: 0.7, wide: true, room: room, near: 1).x == nil, "no line near")
check(Layout.face(.a, .nintendo) == "B" && Layout.name(.a, .playstation) == "Cross" && Layout.name(.l1, .xbox) == "LB", "names")
check(full.face(.b) == "JUMP" && full.face(.x) == "#square", "own signs")
// Taken from another game, and buttons on each other
var game = Layout.automatic([.a]); game.on = true; game.pictures = [.b: "mine.png"]; game.take(full)
check(game.on && game.pictures == [.b: "mine.png"] && game.also == full.also && game.landscape == full.landscape && game.custom, "another layout, own pictures")
var crowd = Layout.automatic(all.subtracting([.l3, .r3])); check(crowd.overlaps(wide: true, room: room).isEmpty, "nothing overlaps \(crowd.overlaps(wide: true, room: room))")
crowd.linked = false; crowd.move(.menu, x: crowd.landscape[.a]!.x, y: crowd.landscape[.a]!.y, wide: true, room: room)
check(crowd.overlaps(wide: true, room: room) == [.menu, .a], "two on each other")
crowd.change(true, .menu) { $0.hidden = true }; check(crowd.overlaps(wide: true, room: room).isEmpty, "a hidden one is in nobody's way")
// What it covers, for the handle that must not lie under it
var covers = Layout.automatic([.a, .leftStick]); check(covers.covered(width: 852, height: 393, top: 0, left: 59, right: 59, bottom: 21).isEmpty, "off covers nothing")
covers.on = true; let hidden = covers.covered(width: 852, height: 393, top: 0, left: 59, right: 59, bottom: 21)
check(hidden.count == 3 && hidden.contains(CGRect(x: 402, y: 6, width: 48, height: 28)) && hidden.allSatisfy { CGRect(x: 0, y: 0, width: 852, height: 393).contains($0) }, "two parts and its own button")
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

// Each way of holding it has its own look
var both = Layout.standard(.xbox, Set(Part.allCases), Screen(width: 390, height: 844, top: 47, bottom: 34))
check(both.tall == nil && both.oriented(false).style == .xbox, "one look at first")
both.editLook(wide: false) { $0.opacity = 0.9; $0.style = .nintendo }
check(both.oriented(true).style == .xbox && both.oriented(false).style == .nintendo && both.oriented(false).opacity == 0.9, "upright has its own")
both.editLook(wide: true) { $0.opacity = 0.3 }
check(both.look(false).opacity == 0.9 && both.look(true).opacity == 0.3, "the side doesn't change the upright one")
let held = both.portrait
both.apply(.playstation, on: Screen(width: 390, height: 844, top: 47, bottom: 34), wide: true)
check(both.portrait == held && both.oriented(false).style == .nintendo && both.oriented(true).style == .playstation, "a standard layout for one way only")
// Macros and following are kept in the file, within limits
both.macros = [.a: [.init(mask: 0x1001, ms: 5000), .init(mask: 2, ms: 1)]]
both.follows = true
let again = Layout(try! both.data(defaults: both))!
check(again.macros[.a] == [.init(mask: 0x1001, ms: 2000), .init(mask: 2, ms: 30)] && again.follows && again.tall == both.tall, "macro, following and upright look survive")
check(again.same(as: both) == false && again.job(.a) == "Macro: 2 steps", "limits change the macro")
check(Layout.bit(.a) == 0 && Layout.bit(.options) == 11 && Layout.bit(.dpad) == nil && Layout.macroKeys.count == 16, "bits")
// A shared file
let shared = StrataPadPackage(name: "Racing/..", author: "x", layout: again, pictures: [.a: Data([0x89, 0x50, 0x4e, 0x47, 1]), .b: Data("no".utf8)])
let read = StrataPadPackage(try! shared.data())!
check(read.name == "Racing---" && !read.layout.follows && read.layout.pictures.isEmpty && Array(read.pictures.keys) == [.a], "only pictures that are pictures")
check(StrataPadPackage(Data("{}".utf8)) == nil && StrataPadPackage(Data(count: 4_000_000)) == nil, "nothing else is read")
print("PASS: looks, macros and packages.")
