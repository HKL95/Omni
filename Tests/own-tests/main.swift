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
check(all.designs.count == 1 && all == StrataOwnInterfaces.decode(""), "a stable first design")
all.add(StrataOwnDesign.templates[0]); all.add(StrataOwnDesign.templates[0])
check(all.designs.map(\.name) == ["Showcase", "Showcase 2", "Showcase 3"] && all.active == all.designs[2].id, "names")
check(StrataOwnInterfaces.decode(all.encoded) == all, "round trip")
let strange = StrataOwnInterfaces.decode(all.encoded.replacingOccurrences(of: "\"status\"", with: "\"hologram\""))
check(strange.designs.count == 3 && strange.current.portrait.count == all.current.portrait.count - 1, "unknown part")
let bare = StrataOwnInterfaces.decode(#"{"active":"a","designs":[{"id":"a","name":"A","portrait":[{"kind":"row"}],"landscape":[]}]}"#).current
check(bare.portrait.contains { $0.kind == .buttons } && bare.landscape.count == 2, "repaired")
all.remove(all.active); check(all.designs.count == 2 && all.current.name == "Showcase", "remove")
for _ in 0..<20 { all.add(StrataOwnDesign.templates[1]) }
check(all.designs.count == StrataOwnInterfaces.most, "limit")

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
