import Foundation
// Tiles never overlap or leave the grid, whatever their order.
for seed in 0..<500 {
    let all = StrataQuickTile.Size.allCases
    let sizes = (0..<(seed % 14)).map { (index: Int) -> StrataQuickTile.Size in
        let pick: Int = index * 7 + seed * 3 + index * index
        return all[pick % all.count]
    }
    let plan = StrataQuickLayout.places(sizes)
    precondition(plan.origins.count == sizes.count)
    var taken = Set<Int>()
    for (size, origin) in zip(sizes, plan.origins) {
        precondition(origin.column + size.columns <= StrataQuickLayout.columns && origin.row + size.rows <= plan.rows)
        for y in 0..<size.rows { for x in 0..<size.columns { precondition(taken.insert((origin.row + y) * 4 + origin.column + x).inserted) } }
    }
}
var layout = StrataQuickLayout.standard
let ids = layout.tiles.map(\.id)
layout.move(ids[0], to: ids[3]); precondition(layout.tiles.map(\.id).prefix(4) == [ids[1], ids[2], ids[3], ids[0]])
layout.move(ids[0], to: ids[1]); precondition(layout.tiles.map(\.id) == ids)
layout.shift(ids[0], by: -1); precondition(layout.tiles.map(\.id) == ids)
precondition(StrataQuickLayout.decode(layout.encoded) == layout)
precondition(StrataQuickLayout.places(layout.tiles.map(\.size)).rows == 6 && Set(layout.tiles.map(\.item)).count == layout.tiles.count)
precondition(!StrataQuickLayout.decode("broken").tiles.isEmpty)
print("PASS: Quick Settings tiles are placed, moved and saved.")
