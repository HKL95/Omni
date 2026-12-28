import Foundation
// Against the plain, slow way.
var seed: UInt64 = 7
func random(_ most: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(most)) }
for _ in 0..<40 {
    let width = 1 + random(24), height = 1 + random(18)
    var cover = [UInt8](repeating: 0, count: width * height)
    for _ in 0..<random(5) {
        let x = random(width), y = random(height), right = min(width, x + 1 + random(9)), bottom = min(height, y + 1 + random(9))
        for row in y..<bottom { for column in x..<right { cover[row * width + column] = 255 } }
    }
    let found = StrataNameField.distances(cover, width: width, height: height)
    precondition(found.count == cover.count)
    for index in cover.indices {
        let filled = cover[index] > 127
        var nearest = Float.infinity
        for other in cover.indices where (cover[other] > 127) != filled {
            let x = Float(index % width - other % width), y = Float(index / width - other / width)
            nearest = min(nearest, (x * x + y * y).squareRoot())
        }
        precondition((found[index] > 0) == filled)
        if nearest == .infinity { precondition(abs(found[index]) >= 9_999) }
        else if nearest >= 1.5 { precondition(abs(abs(found[index]) - (nearest - 0.5)) < 0.01, "\(found[index]) \(nearest)") }
        else { precondition(abs(found[index]) == 0.5) }
    }
}
precondition(StrataNameField.distances([], width: 0, height: 4).isEmpty)
// A half covered pixel is the edge itself.
precondition(abs(StrataNameField.distances([0, 128, 255], width: 3, height: 1)[1]) < 0.01)
print("The letters know their edges.")
