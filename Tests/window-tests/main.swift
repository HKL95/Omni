import Foundation
import CoreGraphics
let phone = CGRect(x: 0, y: 59, width: 393, height: 759), side = CGRect(x: 59, y: 0, width: 734, height: 372)
// A window is always all in sight and large enough for its bar.
for room in [phone, side] {
    for others in 0..<9 { precondition(room.contains(StrataWindowPlace.usual(room: room, others: others))) }
    for frame in [CGRect(x: -900, y: 5000, width: 10, height: 10), CGRect(x: 0, y: 0, width: 9000, height: 9000), CGRect(x: CGFloat.nan, y: 0, width: 0, height: 0), CGRect(x: 100, y: 100, width: 300, height: 250)] {
        let fitted = StrataWindowPlace.fit(frame, room: room)
        precondition(room.contains(fitted) && fitted.width >= 220 && fitted.height >= 180)
    }
    for point in [CGPoint.zero, CGPoint(x: 5000, y: 5000), CGPoint(x: 5000, y: 0)] {
        for size in [CGSize(width: 852, height: 393), CGSize(width: 393, height: 852)] {
            let scale = StrataWindowPlace.cornerScale(size, room: room), shown = CGSize(width: size.width * scale, height: size.height * scale)
            let center = StrataWindowPlace.cornerCenter(shown, near: point, room: room)
            precondition(scale < 1 && room.contains(CGRect(x: center.x - shown.width / 2, y: center.y - shown.height / 2, width: shown.width, height: shown.height)))
        }
    }
}
// Omni has no size for a moment while it starts.
precondition(StrataWindowPlace.fit(.zero, room: .zero).width > 100)
// Each game keeps its own size, for each way the iPhone is held.
let name = "omni.window.tests", defaults = UserDefaults(suiteName: name)!, own = UserDefaults(suiteName: name + ".own")!
defaults.removePersistentDomain(forName: name); own.removePersistentDomain(forName: name + ".own")
precondition(StrataWindowPlace.startsFull("a", defaults: defaults, own: own))
own.set(false, forKey: StrataWindowPlace.fullKey)
precondition(!StrataWindowPlace.startsFull("a", defaults: defaults, own: own))
StrataWindowPlace.save(full: true, game: "a", defaults: defaults)
precondition(StrataWindowPlace.startsFull("a", defaults: defaults, own: own) && !StrataWindowPlace.startsFull("b", defaults: defaults, own: own))
let place = CGRect(x: 40, y: 200, width: 300, height: 300)
StrataWindowPlace.save(frame: place, room: phone, game: "a", defaults: defaults)
let back = StrataWindowPlace.frame("a", room: phone, others: 0, defaults: defaults)
precondition(abs(back.minX - 40) < 1.5 && abs(back.minY - 200) < 1.5 && abs(back.width - 300) < 1.5 && abs(back.height - 300) < 1.5)
precondition(StrataWindowPlace.frame("a", room: side, others: 0, defaults: defaults) == StrataWindowPlace.usual(room: side, others: 0))
precondition(StrataWindowPlace.startsFull("a", defaults: defaults, own: own))
defaults.set(false, forKey: StrataWindowPlace.rememberKey)
precondition(!StrataWindowPlace.startsFull("a", defaults: defaults, own: own))
precondition(StrataWindowPlace.frame("a", room: phone, others: 0, defaults: defaults) == StrataWindowPlace.usual(room: phone, others: 0))
defaults.removePersistentDomain(forName: name); own.removePersistentDomain(forName: name + ".own")
print("PASS: Windows stay on screen and each game's size is remembered.")
