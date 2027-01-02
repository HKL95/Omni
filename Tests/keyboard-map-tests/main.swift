import Foundation

func check(_ ok: Bool, _ what: String, line: Int = #line) { if !ok { print("FAIL line \(line): \(what)"); exit(1) } }

check(StrataKeyboardMap.buttons(keys: ["upArrow"], mouse: []) == StrataKeyboardMap.Bit.up.mask, "up arrow is up")
check(StrataKeyboardMap.buttons(keys: ["w"], mouse: []) == StrataKeyboardMap.Bit.moveUp.mask, "W walks up")
check(StrataKeyboardMap.sticks(StrataKeyboardMap.Bit.moveUp.mask).left.y == -1 && StrataKeyboardMap.sticks(StrataKeyboardMap.Bit.lookRight.mask).right.x == 1, "stick ways")
let slant = StrataKeyboardMap.sticks(StrataKeyboardMap.Bit.moveUp.mask | StrataKeyboardMap.Bit.moveRight.mask).left
check(abs(slant.x * slant.x + slant.y * slant.y - 1) < 1e-9, "a slant stays in the circle")
check(StrataKeyboardMap.aim(dx: 0, dy: 0, speed: 1) == (0, 0), "a still mouse aims nowhere")
check(StrataKeyboardMap.aim(dx: 100, dy: 0, speed: 1) == (1, 0) && StrataKeyboardMap.aim(dx: 0, dy: 1, speed: 1).y < -0.18, "mouse to stick")
check(StrataKeyboardMap.buttons(keys: ["z", "j"], mouse: []) == StrataKeyboardMap.Bit.a.mask, "two keys for A are one bit")
check(StrataKeyboardMap.buttons(keys: ["x"], mouse: []) == StrataKeyboardMap.Bit.b.mask, "X is B")
check(StrataKeyboardMap.buttons(keys: ["returnOrEnter"], mouse: []) == StrataKeyboardMap.Bit.menu.mask, "return is Start")
check(StrataKeyboardMap.buttons(keys: ["keypadEnter"], mouse: []) == StrataKeyboardMap.Bit.menu.mask, "keypad enter is Start too")
check(StrataKeyboardMap.buttons(keys: ["delete"], mouse: []) == StrataKeyboardMap.Bit.options.mask, "delete is Select")
check(Set(StrataKeyboardMap.codes.values).count == StrataKeyboardMap.codes.count, "every key has its own number")
check(StrataKeyboardMap.keys.keys.allSatisfy { StrataKeyboardMap.codes[$0] != nil }, "every usual key can be read")
check(StrataKeyboardMap.codes["a"] == 4 && StrataKeyboardMap.codes["z"] == 29 && StrataKeyboardMap.codes["1"] == 30 && StrataKeyboardMap.codes["0"] == 39, "USB numbers")
check(StrataKeyboardMap.buttons(keys: ["escape"], mouse: []) == StrataKeyboardMap.Bit.menu.mask, "escape pauses")
let both = StrataKeyboardMap.buttons(keys: ["upArrow", "z"], mouse: ["right"])
check(both == (StrataKeyboardMap.Bit.up.mask | StrataKeyboardMap.Bit.a.mask | StrataKeyboardMap.Bit.b.mask), "keys and mouse together")
check(StrataKeyboardMap.buttons(keys: ["unknown"], mouse: ["middle"]) == 0, "unmapped keys do nothing")
check(StrataKeyboardMap.buttons(keys: [], mouse: []) == 0, "nothing held is nothing pressed")
check(StrataInputChoice.automatic.keyboardPlays(controllerConnected: false, keyboardUsedLast: false), "automatic with no controller plays the keyboard")
check(!StrataInputChoice.automatic.keyboardPlays(controllerConnected: true, keyboardUsedLast: false), "controller used last: the controller plays")
check(StrataInputChoice.automatic.keyboardPlays(controllerConnected: true, keyboardUsedLast: true), "keyboard used last: the keyboard plays")
check(StrataInputChoice.keyboard.keyboardPlays(controllerConnected: true, keyboardUsedLast: false), "keyboard choice always plays")
check(!StrataInputChoice.controller.keyboardPlays(controllerConnected: false, keyboardUsedLast: true), "controller choice never plays the keyboard")
// Own keys.
let own = StrataKeyboardMap.bind("p", to: .a, in: StrataKeyboardMap.keys)
check(own["p"] == .a && own["z"] == nil && own["j"] == nil && own["x"] == .b, "a bound key replaces that button's keys only")
check(StrataKeyboardMap.buttons(keys: ["p"], mouse: [], map: own) == StrataKeyboardMap.Bit.a.mask, "the new key presses it")
check(StrataKeyboardMap.map(saved: [:]) == StrataKeyboardMap.keys, "nothing saved is the usual keys")
check(StrataKeyboardMap.map(saved: own.mapValues { Int($0.rawValue) }) == own, "saved keys come back")
check(StrataKeyboardMap.map(saved: ["p": 99, "o": -1]).isEmpty, "bad saved values are dropped")
typealias P = StrataKeyProfiles
for profile in P.all {
    check(profile.keys.keys.allSatisfy { StrataKeyboardMap.codes[$0] != nil }, "\(profile.id) uses readable keys")
    check(profile.keys.values.contains(.menu), "\(profile.id) can pause")
}
for (name, kind) in [("Call of Duty®: Mobile", "shooter"), ("Grand Theft Auto: San Andreas", "action"), ("ELDEN RING", "souls"), ("Minecraft", "sandbox"), ("Hollow Knight", "platformer"),
                     ("Street Fighter 6", "fighting"), ("Mario Kart 8 Deluxe", "racing"), ("EA SPORTS FC 26", "sports"), ("Persona 5 Royal", "rpg"), ("Sid Meier's Civilization VI", "strategy"),
                     ("The Legend of Zelda: Tears of the Kingdom", "zelda"), ("Super Mario Odyssey", "mario"), ("Pokémon Scarlet", "pokemon"), ("Paper Mario", "rpg")] {
    check(P.detect(name)?.profile.id == kind, "\(name) is \(kind), not \(P.detect(name)?.profile.id ?? "unknown")")
}
check(P.detect("Notes") == nil && P.detect("Calculator") == nil, "not every app is a game")
print("PASS: keyboard map.")
