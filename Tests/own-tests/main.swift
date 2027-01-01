import Foundation

func check(_ value: Bool, _ name: String) { if !value { print("failed: " + name); exit(1) } }
typealias Block = StrataOwnDesign.Block

for design in StrataOwnDesign.templates {
    for wide in [true, false] {
        let list = design.blocks(wide)
        check(list.contains { $0.kind.games } && list.contains { $0.kind == .buttons }, design.name + " has games and buttons")
        check(Set(list.map(\.id)).count == list.count, design.name + " ids")
        for one in list { for two in list where one.id != two.id && one.kind != .panel && two.kind != .panel {
            var a = one; a.width -= 0.001; a.height -= 0.001
            check(!a.covers(two), "\(design.name) \(wide): \(one.kind) covers \(two.kind)")
        } }
    }
}
// Kept as saved, and unknown parts are left out alone.
var all = StrataOwnInterfaces.decode("")
check(all.designs.isEmpty && all.current(false) == StrataOwnInterfaces.decode("").current(true), "a stable first design")
let templates = StrataOwnDesign.templates
let one = all.fresh(templates[0]); all.save(one)
let two = all.fresh(templates[0]); all.save(two)
let three = all.fresh(templates[1]); all.save(three)
check(all.designs.map(\.name) == ["Showcase", "Showcase 2", "Handheld"] && all.active.isEmpty && all.activeWide == nil, "making one uses none")
all.use(one.id, false); all.use(one.id, true)
all.use(two.id, false); check(all.current(false).id == two.id && all.current(true).id == one.id, "portrait only")
all.use(three.id, true); check(all.current(false).id == two.id && all.current(true).id == three.id, "landscape only")
var older = StrataOwnInterfaces(); older.save(one); older.save(two); older.active = one.id
older.use(two.id, false); check(older.current(true).id == one.id, "the first version had one for both")
check(StrataOwnInterfaces.decode(all.encoded) == all, "round trip")
let strange = StrataOwnInterfaces.decode(all.encoded.replacingOccurrences(of: "\"status\"", with: "\"hologram\""))
check(strange.designs.count == 3 && strange.current(false).portrait.count == all.current(false).portrait.count - 1, "unknown part")
let bare = StrataOwnInterfaces.decode(#"{"active":"a","designs":[{"id":"a","name":"A","portrait":[{"kind":"row"}],"landscape":[]}]}"#).current(false)
check(bare.portrait.contains { $0.kind == .buttons } && bare.landscape.count == 2, "repaired")
all.remove(three.id); check(all.designs.count == 2 && all.current(true).id == two.id, "remove")
for _ in 0..<20 { all.save(all.fresh(templates[1])) }
check(all.designs.count == StrataOwnInterfaces.most && !all.save(all.fresh(templates[2])), "limit")
var renamed = all.designs[0]; renamed.name = "Mine"; check(all.save(renamed) && all.designs[0].name == "Mine", "a full list still takes changes")
// Sharing
var gift = templates[3]; gift.name = "../A/B: \u{1F3AE}"
check(!gift.fileName.contains("/") && !gift.fileName.contains(":") && gift.fileName.hasSuffix(".omnilayout"), "file name")
let back = StrataOwnDesign.read(gift.file!)!
check(back.name == gift.name && back.id != gift.id && back.portrait.map(\.kind) == gift.portrait.map(\.kind) && back.landscape.map(\.x) == gift.landscape.map(\.x), "comes back the same")
check(StrataOwnDesign.read(Data("{}".utf8)) == nil && StrataOwnDesign.read(Data(all.encoded.utf8)) == nil && StrataOwnDesign.read(Data([0, 1, 2])) == nil, "other files are refused")
var crowd = gift; crowd.portrait = (0..<500).map { _ in Block(.text, 0, 0, 0.5, 0.1) }
let few = StrataOwnDesign.read(crowd.file!)!
check(few.portrait.count == 42 && few.portrait.contains { $0.kind.games } && Set(few.portrait.map(\.id)).count == 42, "a crowded file is cut, and works")

var fancy = Block(.shape, 0, 0, 0.5, 0.2); fancy.color = .pink; fancy.form = .circle; fancy.round = 7; fancy.clamp()
var holder = templates[0]; holder.portrait.append(fancy)
let again = StrataOwnDesign.read(holder.file!)!.portrait.last!
check(again.kind == .shape && again.color == .pink && again.form == .circle && again.round == 1, "new parts and options come back")
var design = StrataOwnDesign.templates[0]
let row = design.portrait.first { $0.kind == .row }!, buttons = design.portrait.first { $0.kind == .buttons }!
design.remove(row.id, false); design.remove(buttons.id, false)
check(design.portrait.contains(row) && design.portrait.contains(buttons), "needed parts stay")
let grid = design.add(.grid, false)
design.remove(row.id, false)
check(!design.portrait.contains(row) && design.portrait.contains { $0.id == grid } && !design.canRemove(grid, false), "the other games may go")
let panel = design.add(.panel, true)
check(design.landscape.first?.id == panel, "a panel is behind")
design.reorder(panel, front: true, true); check(design.landscape.last?.id == panel, "to the front")
var far = design.landscape[0]; far.x = 9; far.width = .nan; design.replace(far, true)
check(design.landscape.first { $0.id == far.id }!.width == 0.08 && design.landscape.first { $0.id == far.id }!.x <= 0.92, "clamped")

let still = Block(.title, 0.1, 0.5, 0.3, 0.1)
let moved = StrataOwnDesign.snap(Block(.facts, 0.11, 0.2, 0.4, 0.05), to: [still], resizing: false, reach: (0.02, 0.02))
check(abs(moved.block.x - 0.1) < 1e-9 && moved.x == 0.1 && moved.y == nil, "snaps to another part")
let sized = StrataOwnDesign.snap(Block(.facts, 0.2, 0.2, 0.31, 0.05), to: [], resizing: true, reach: (0.02, 0.02))
check(abs(sized.block.width - 0.3) < 1e-9 && sized.block.x == 0.2, "resizing keeps the corner")
print("PASS own")
