import Foundation

typealias Order = StrataInterfaceOrder
func check(_ value: Bool, _ name: String) { if !value { print("failed: " + name); exit(1) } }
let all = ["ios", "cinematic", "shelf", "own:a", "own:b"]
check(Order.sorted(all, saved: "") == all, "never sorted")
check(Order.sorted(all, saved: "own:b,ios,gone,ios") == ["own:b", "ios", "cinematic", "shelf", "own:a"], "sorted, with one that is gone and one twice")
// Landscape doesn't show iOS Home: moving past it takes one step there.
let wide = ["cinematic", "shelf", "own:a", "own:b"]
let next = Order.moved("shelf", by: -1, shown: wide, all: all, saved: "cinematic,ios,shelf")!
check(Order.sorted(wide, saved: next) == ["shelf", "cinematic", "own:a", "own:b"] && Order.sorted(all, saved: next) == ["shelf", "cinematic", "ios", "own:a", "own:b"], "earlier")
check(Order.moved("ios", by: 1, shown: all, all: all, saved: "") == "cinematic,ios,shelf,own:a,own:b", "later")
check(Order.moved("ios", by: -1, shown: all, all: all, saved: "") == nil && Order.moved("own:b", by: 1, shown: all, all: all, saved: "") == nil && Order.moved("x", by: 1, shown: all, all: all, saved: "") == nil, "ends")
var saved = ""
for step in 0..<200 {
    let id = all[(step * 7) % 5]
    saved = Order.moved(id, by: step % 3 == 0 ? 1 : -1, shown: Order.sorted(all, saved: saved), all: all, saved: saved) ?? saved
    check(Order.sorted(all, saved: saved).sorted() == all.sorted(), "nothing gets lost")
}
print("PASS interface order")
