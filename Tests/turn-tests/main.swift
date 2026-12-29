import Foundation
typealias Side = StrataTurn.Side
func turn(_ screen: Side, held: Side?, before: (Side, Side?)? = (.portrait, .portrait), allowed: Set<Side> = [.portrait, .left, .right]) -> Side? {
    StrataTurn.target(now: .init(screen: screen, held: held), before: before.map { .init(screen: $0.0, held: $0.1) }, allowed: allowed)
}
// A landscape game leaves and the iPhone is upright, or the other way round.
precondition(turn(.right, held: .portrait) == .portrait)
precondition(turn(.portrait, held: .left, before: (.left, .left)) == .left)
// Already right.
precondition(turn(.portrait, held: .portrait) == nil && turn(.right, held: .right, before: (.right, .right)) == nil)
// Lying flat: as it was before the game.
precondition(turn(.right, held: nil) == .portrait && turn(.right, held: nil, before: (.right, nil)) == nil)
precondition(turn(.right, held: nil, before: nil) == nil)
// Turned during the game: follows the iPhone.
precondition(turn(.portrait, held: .right) == .right)
// The orientation lock was on: Omni stood upright in an iPhone held sideways.
precondition(turn(.right, held: .right, before: (.portrait, .right)) == .portrait)
precondition(turn(.portrait, held: .left, before: (.portrait, .left)) == nil)
// Omni's own setting always wins.
precondition(turn(.right, held: .right, allowed: [.portrait]) == .portrait)
precondition(turn(.portrait, held: .portrait, allowed: [.left, .right]) == .right)
precondition(turn(.left, held: .portrait, allowed: [.left, .right]) == nil)
precondition(turn(.portrait, held: .left, before: (.portrait, .left), allowed: [.left, .right]) == .left)
print("The screen turns the right way.")
