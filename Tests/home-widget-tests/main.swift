import Foundation
do {
    typealias Countdown = LiveBoardHomeLayout.Countdown
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!
    let count = Countdown("2027-01-01|New | Year", calendar: calendar)!
    precondition(count.name == "New | Year" && count.text(calendar) == "2027-01-01|New | Year")
    let evening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 23))!
    precondition(count.days(evening, calendar) == 4 && count.days(calendar.date(byAdding: .day, value: 10, to: evening)!, calendar) == -6)
    precondition(Countdown(nil) == nil && Countdown("soon") == nil && Countdown("2027-01|x") == nil)
    for kind in LiveBoardHomeLayout.Widget.Kind.allCases { precondition(!kind.designs.isEmpty && kind.sizes.contains(.small)) }
}
func assertValid(_ layout: LiveBoardHomeLayout, keys: [String]) {
    var all: [String] = layout.dock.filter { !$0.hasPrefix("folder:") } + layout.hidden + layout.folders.flatMap(\.apps)
    for p in layout.pages.indices {
        var occupied = Set<Int>()
        for (slot, key) in layout.pages[p].enumerated() {
            guard let key else { continue }
            let cells = layout.cells(for: key, at: slot)
            precondition(!cells.isEmpty && occupied.isDisjoint(with: cells), "Overlapping widget/app")
            occupied.formUnion(cells)
            if !key.hasPrefix("folder:") && !key.hasPrefix("widget:") { all.append(key) }
        }
    }
    precondition(all.count == Set(all).count && Set(all) == Set(keys), "Lost or duplicated guest")
}
let keys = (0..<60).map { "local:app\($0)" }
var layout = LiveBoardHomeLayout()
layout.reconcile(keys, favorites: [])
let legacy = layout.encoded
var object = try JSONSerialization.jsonObject(with: Data(legacy.utf8)) as! [String: Any]
object.removeValue(forKey: "widgets")
let migrated = LiveBoardHomeLayout.decode(String(data: try JSONSerialization.data(withJSONObject: object), encoding: .utf8)!)
precondition(migrated.pages == layout.pages && migrated.dock == layout.dock && migrated.widgets.isEmpty)
let photo = LiveBoardHomeLayout.Widget(kind: .photo, photo: UUID().uuidString + ".jpg")
layout.addWidget(photo, on: 0)
assertValid(layout, keys: keys)
layout.place(photo.id, on: 0, slot: 23) // fit at bottom edge, displacing/reflowing other items
precondition(layout.pages[0][18] == photo.id)
assertValid(layout, keys: keys)
layout.resizeWidget(photo.id, to: .medium)
precondition(layout.pages[0][16] == photo.id)
assertValid(layout, keys: keys)
layout.place(keys[5], on: 0, slot: 17) // drop an app onto the covered half of a widget
assertValid(layout, keys: keys)
layout.reconcile(keys, favorites: [])
assertValid(layout, keys: keys)
precondition(LiveBoardHomeLayout.decode(layout.encoded) == layout)
layout.createFolder(name: "Games", app: keys[10])
let folder = layout.folders.last!
layout.put(keys[11], in: folder.id)
layout.place(folder.id, on: 1, slot: 0)
let clock = LiveBoardHomeLayout.Widget(kind: .clock)
layout.addWidget(clock, on: 1)
layout.place(clock.id, on: 1, slot: 4)
let before = layout
let removedKeys = layout.pages[1].compactMap { $0 }
let removed = layout.removePage(at: 1)
precondition(layout.pages.count == before.pages.count - 1)
precondition(layout.pages[0] == before.pages[0] && layout.dock == before.dock)
precondition(layout.hidden.contains(keys[10]) && layout.hidden.contains(keys[11]))
precondition(!layout.folders.contains { $0.id == folder.id })
for key in removedKeys where key.hasPrefix("widget:") { precondition(removed.contains { $0.id == key }) }
layout.reconcile(keys, favorites: [])
assertValid(layout, keys: keys)
while layout.pages.count > 1 { layout.removePage(at: layout.pages.count - 1) }
let single = layout
layout.removePage(at: 0)
precondition(layout == single)
// Random moves/resizes/reconciliation must never lose an app or overlap occupied cells.
var random = LiveBoardHomeLayout(); random.reconcile(keys, favorites: [])
for kind in LiveBoardHomeLayout.Widget.Kind.allCases { random.addWidget(.init(kind: kind), on: 0) }
for i in 0..<150 {
    if i % 3 == 0, let w = random.widgets.first { random.resizeWidget(w.id, to: i % 2 == 0 ? .medium : .small) }
    else { random.place(keys[i % keys.count], on: (i / 11) % random.pages.count, slot: i % 24) }
    random.reconcile(keys, favorites: [])
    assertValid(random, keys: keys)
}
print("PASS: legacy migration, widget occupancy/reflow/resize, page deletion without uninstalling or losing apps, folder handling, persistence and repeated moves.")

var legacyWidgets = try JSONSerialization.jsonObject(with: Data(layout.encoded.utf8)) as! [String: Any]
legacyWidgets["widgets"] = [["id": "widget:legacy", "kind": "clock", "size": "small"]]
let upgraded = LiveBoardHomeLayout.decode(String(data: try JSONSerialization.data(withJSONObject: legacyWidgets), encoding: .utf8)!)
precondition(upgraded.widgets.count == 1 && upgraded.widgets[0].appearance == .gradient)
var glass = upgraded; glass.widgets[0].appearance = .glass
precondition(LiveBoardHomeLayout.decode(glass.encoded).widgets[0].appearance == .glass)
print("PASS: existing widgets migrate without loss; gradient/glass preference persists.")

// Dropping beside another app moves the ones in between and loses nothing, whatever is on the page.
for i in 0..<400 {
    let page = (i / 7) % random.pages.count
    if i % 9 == 0, let w = random.widgets.randomElement() { random.resizeWidget(w.id, to: LiveBoardHomeLayout.Widget.Size.allCases[i % LiveBoardHomeLayout.Widget.Size.allCases.count]) }
    else if i % 13 == 0 { random.putInDock(keys[(i * 5) % keys.count], at: i % 5, overflow: page) }
    else { random.insert(keys[(i * 7) % keys.count], on: page, beside: (i * 11) % 24, after: i % 2 == 0) }
    precondition(random.dock.count <= 4)
    assertValid(random, keys: keys)
}
var row = LiveBoardHomeLayout(); row.initialized = true
let few = ["a", "b", "c", "d"]; row.reconcile(few, favorites: [])
row.insert("a", on: 0, beside: 2, after: true)
precondition(Array(row.pages[0].prefix(4)) == ["b", "c", "a", "d"])
row.insert("d", on: 0, beside: 0, after: false)
precondition(Array(row.pages[0].prefix(4)) == ["d", "b", "c", "a"])
print("PASS: inserting beside apps, all widget sizes, a full dock.")

// A removed app and a removed widget can always come back, and an unknown widget doesn't take the others with it.
row.hide("b"); row.reconcile(few, favorites: []); precondition(!row.shows("b"))
row.place("b", on: 0); row.reconcile(few, favorites: []); precondition(row.shows("b")); assertValid(row, keys: few)
for kind in LiveBoardHomeLayout.Widget.Kind.allCases {
    for _ in 0..<2 {
        let widget = LiveBoardHomeLayout.Widget(kind: kind, size: .medium, design: kind.designs.last)
        row.addWidget(widget, on: 0); precondition(row.pages.contains { $0.contains(widget.id) })
        row.removeWidget(widget.id); precondition(!row.widgets.contains(widget))
    }
}
var future = try JSONSerialization.jsonObject(with: Data(row.encoded.utf8)) as! [String: Any]
future["widgets"] = [["id": "widget:new", "kind": "hologram"], ["id": "widget:old", "kind": "clock", "size": "giant"]]
let read = LiveBoardHomeLayout.decode(String(data: try JSONSerialization.data(withJSONObject: future), encoding: .utf8)!)
precondition(read.widgets.map(\.id) == ["widget:old"] && read.pages == row.pages)
print("PASS: removed items return, unknown widgets are skipped.")

// The left page holds the same widgets, in order, and survives saving, reconciling and moving.
var left = LiveBoardHomeLayout(); left.initialized = true; left.reconcile(few, favorites: [])
let trio = (0..<3).map { _ in LiveBoardHomeLayout.Widget(kind: .clock, size: .small) }
for widget in trio { left.addSide(widget) }
left.reconcile(few, favorites: [])
precondition(left.side == trio.map(\.id) && !left.pages.joined().contains { $0?.hasPrefix("widget:") == true })
left.placeSide(trio[0].id, before: trio[2].id); precondition(left.side == [trio[1].id, trio[2].id, trio[0].id])
left.placeSide(trio[0].id, before: trio[1].id); precondition(left.side == [trio[0].id, trio[1].id, trio[2].id])
left.resizeWidget(trio[1].id, to: .large); precondition(left.side.count == 3 && !left.pages.joined().contains(trio[1].id))
precondition(LiveBoardHomeLayout.decode(left.encoded) == left)
left.place(trio[0].id, on: 0); precondition(!left.side.contains(trio[0].id) && left.pages[0].contains(trio[0].id))
left.placeSide(trio[0].id); precondition(left.side.last == trio[0].id && !left.pages[0].contains(trio[0].id))
left.removeWidget(trio[1].id); left.reconcile(few, favorites: [])
precondition(left.side == [trio[2].id, trio[0].id]); assertValid(left, keys: few)
for sizes in [[.small, .medium, .small], [.large, .small, .extraLarge, .small], []] as [[LiveBoardHomeLayout.Widget.Size]] {
    let plan = LiveBoardHomeLayout.flow(sizes)
    var cells = Set<Int>()
    for (size, origin) in zip(sizes, plan.origins) {
        precondition(origin.column + size.columns <= 4 && origin.row + size.rows <= plan.rows)
        for y in 0..<size.rows { for x in 0..<size.columns { precondition(cells.insert((origin.row + y) * 4 + origin.column + x).inserted) } }
    }
}
print("PASS: the left page.")

// One-cell widgets sit beside apps, and the left page packs them without moving what was there.
typealias Size = LiveBoardHomeLayout.Widget.Size
for size in Size.allCases {
    var one = LiveBoardHomeLayout(); one.initialized = true; one.reconcile(few, favorites: [])
    let widget = LiveBoardHomeLayout.Widget(kind: .clock, size: size); one.addWidget(widget, on: 0)
    precondition(one.cells(for: widget.id, at: one.pages.compactMap { $0.firstIndex(of: widget.id) }[0]).count == size.columns * size.rows)
    precondition(LiveBoardHomeLayout.decode(one.encoded) == one); assertValid(one, keys: few)
}
for kind in LiveBoardHomeLayout.Widget.Kind.allCases { precondition(!kind.sizes.isEmpty && Set(kind.sizes).count == kind.sizes.count) }
let packed = LiveBoardHomeLayout.flow([.small, .mini, .wide, .medium, .mini])
precondition(packed.origins.map { [$0.column, $0.row] } == [[0, 0], [2, 0], [2, 1], [0, 2], [3, 0]] && packed.rows == 4)
let usual = LiveBoardHomeLayout.flow([.medium, .small, .small, .large, .small])
precondition(usual.origins.map { [$0.column, $0.row] } == [[0, 0], [0, 2], [2, 2], [0, 4], [0, 8]] && usual.rows == 10)
print("PASS: little widgets.")

// Several apps move together: in order, around widgets, over the end of a page, out of folders and the dock.
var many = LiveBoardHomeLayout(); many.reconcile(keys, favorites: [])
let block = LiveBoardHomeLayout.Widget(kind: .clock, size: .medium); many.addWidget(block, on: 1)
many.createFolder(name: "F", app: keys[20]); many.put(keys[21], in: many.folders[0].id)
let chosen = Set([keys[30], keys[20], keys[6], many.dock[0], keys[7]])
let inOrder = many.ordered(chosen); precondition(Set(inOrder) == chosen && inOrder.count == 5 && inOrder.last == many.dock[0])
many.pages.append(Array(repeating: nil, count: 24)); let last = many.pages.count - 1
many.gather(inOrder, on: last, from: 5)
precondition(Array(many.pages[last][5..<10]) == inOrder.map { Optional($0) } && many.dock.count == 3); assertValid(many, keys: keys)
many.gather(inOrder, on: last, from: 22)
precondition(many.pages[last].compactMap { $0 }.count == 5 && many.pages[last][22] == inOrder[0] && many.pages[last][0] == inOrder[2]); assertValid(many, keys: keys)
many.gather(Array(keys.prefix(30)), on: 0); many.reconcile(keys, favorites: []); assertValid(many, keys: keys)
let made = many.createFolder(of: Array(keys.prefix(4)) + [block.id], on: 0)!; many.reconcile(keys, favorites: [])
precondition(many.folders.first { $0.id == made }?.apps == Array(keys.prefix(4))); assertValid(many, keys: keys)
precondition(many.createFolder(of: [block.id], on: 0) == nil)
for start in 0...4 {
    var row = many; let some = Array(keys[40..<(41 + start % 4)])
    row.putInDock(some, at: start, overflow: 0); row.reconcile(keys, favorites: [])
    precondition(row.dock.count <= 4 && row.dock.filter { some.contains($0) } == some); assertValid(row, keys: keys)
}
print("PASS: moving several apps together.")

// Folders in the dock stay there, open to more apps, and go when they are empty.
var shelf = LiveBoardHomeLayout(); shelf.reconcile(keys, favorites: [])
let docked = shelf.createFolder(of: [keys[10], keys[11]], on: 0)!
shelf.putInDock(docked, at: 1); shelf.reconcile(keys, favorites: [])
precondition(shelf.dock.count == 4 && shelf.dock[1] == docked && !shelf.pages.joined().contains(docked)); assertValid(shelf, keys: keys)
shelf = LiveBoardHomeLayout.decode(shelf.encoded); shelf.reconcile(keys, favorites: []); precondition(shelf.dock[1] == docked)
shelf.put(keys[12], in: docked); precondition(shelf.ordered([keys[12], shelf.dock[0]]) == [shelf.dock[0], keys[12]])
shelf.place(docked, on: 0); shelf.reconcile(keys, favorites: []); precondition(!shelf.dock.contains(docked) && shelf.pages[0].contains(docked)); assertValid(shelf, keys: keys)
shelf.putInDock([docked, keys[13]], at: 0, overflow: 0); precondition(Array(shelf.dock.prefix(2)) == [docked, keys[13]] && shelf.dock.count == 4)
shelf.dissolveFolder(docked); shelf.reconcile(keys, favorites: []); precondition(!shelf.dock.contains(docked)); assertValid(shelf, keys: keys)
