import Foundation

func check(_ ok: Bool, _ what: String, line: Int = #line) { if !ok { print("FAIL line \(line): \(what)"); exit(1) } }

check(StrataControllerOrder.ids(["DualSense", "Xbox", "DualSense"]) == ["DualSense#1", "Xbox#1", "DualSense#2"], "two of a kind are told apart")
check(StrataControllerOrder.ids([]).isEmpty, "none")
let one = StrataControllerOrder.assign(1, to: "A#1", in: [:])
check(one == ["A#1": 1], "first number")
let two = StrataControllerOrder.assign(2, to: "B#1", in: one)
let swapped = StrataControllerOrder.assign(1, to: "B#1", in: two)
check(swapped == ["A#1": 2, "B#1": 1], "taking a taken number swaps them")
check(StrataControllerOrder.assign(1, to: "B#1", in: one) == ["B#1": 1], "the old holder loses it when the taker had none")
check(StrataControllerOrder.assign(nil, to: "A#1", in: two) == ["B#1": 2], "a number can be taken away")
print("PASS: controller order.")
