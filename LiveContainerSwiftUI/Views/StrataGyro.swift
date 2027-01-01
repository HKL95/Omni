import Foundation

/// Tilt to right stick. Pure; LiveContainer/StrataTouchPad.m does the same inside a game.
enum StrataGyro {
    /// `turn` is rightwards, `nod` downwards, in radians a second. The stick's up is negative.
    static func stick(turn: Double, nod: Double, speed: Double, flip: Bool) -> (x: Double, y: Double) {
        var x = turn * speed / 2.5, y = nod * speed / 2.5 * (flip ? -1 : 1)
        let length = (x * x + y * y).squareRoot()
        // A still hand moves nothing.
        guard length > 0.03 else { return (0, 0) }
        // Games ignore a small push, so it starts a little way out.
        let out = min(1, 0.12 + 0.88 * length)
        x *= out / length; y *= out / length
        return (x, y)
    }
}
