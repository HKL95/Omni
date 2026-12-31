import Foundation

func check(_ ok: Bool, _ what: String, line: Int = #line) { if !ok { print("FAIL line \(line): \(what)"); exit(1) } }

check(StrataKeyboardMap.buttons(keys: ["upArrow"], mouse: []) == StrataKeyboardMap.Bit.up.mask, "up arrow is up")
check(StrataKeyboardMap.buttons(keys: ["w"], mouse: []) == StrataKeyboardMap.Bit.up.mask, "W is up")
check(StrataKeyboardMap.buttons(keys: ["z", "j"], mouse: []) == StrataKeyboardMap.Bit.a.mask, "two keys for A are one bit")
check(StrataKeyboardMap.buttons(keys: ["x"], mouse: []) == StrataKeyboardMap.Bit.b.mask, "X is B")
check(StrataKeyboardMap.buttons(keys: ["returnOrEnter"], mouse: []) == StrataKeyboardMap.Bit.options.mask, "enter is options")
check(StrataKeyboardMap.buttons(keys: ["escape"], mouse: []) == StrataKeyboardMap.Bit.menu.mask, "escape is menu")
let both = StrataKeyboardMap.buttons(keys: ["upArrow", "z"], mouse: ["right"])
check(both == (StrataKeyboardMap.Bit.up.mask | StrataKeyboardMap.Bit.a.mask | StrataKeyboardMap.Bit.b.mask), "keys and mouse together")
check(StrataKeyboardMap.buttons(keys: ["unknown"], mouse: ["middle"]) == 0, "unmapped keys do nothing")
check(StrataKeyboardMap.buttons(keys: [], mouse: []) == 0, "nothing held is nothing pressed")
check(StrataInputChoice.automatic.keyboardPlays(controllerConnected: false, keyboardUsedLast: false), "automatic with no controller plays the keyboard")
check(!StrataInputChoice.automatic.keyboardPlays(controllerConnected: true, keyboardUsedLast: false), "controller used last: the controller plays")
check(StrataInputChoice.automatic.keyboardPlays(controllerConnected: true, keyboardUsedLast: true), "keyboard used last: the keyboard plays")
check(StrataInputChoice.keyboard.keyboardPlays(controllerConnected: true, keyboardUsedLast: false), "keyboard choice always plays")
check(!StrataInputChoice.controller.keyboardPlays(controllerConnected: false, keyboardUsedLast: true), "controller choice never plays the keyboard")
print("PASS: keyboard map.")
