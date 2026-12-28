import Foundation

/// How far every point is from the edge of the letters: what lets the home name have bevels, walls and light.
enum StrataNameField {
    /// Distances in pixels, positive inside, from a picture of the letters (0 to 255). Exact, in time that only grows with the size.
    static func distances(_ cover: [UInt8], width: Int, height: Int) -> [Float] {
        guard width > 0, height > 0, cover.count >= width * height else { return [] }
        let count = width * height, far: Float = 1e12
        // To the nearest letter from outside, and to the nearest gap from inside.
        let out = squared((0..<count).map { cover[$0] > 127 ? 0 : far }, width, height)
        let inside = squared((0..<count).map { cover[$0] > 127 ? far : 0 }, width, height)
        return (0..<count).map { index in
            let filled = cover[index] > 127, away = (filled ? inside[index] : out[index]).squareRoot() - 0.5
            // On the edge the cover knows it better than whole pixels do.
            if away < 1 { return Float(cover[index]) / 255 - 0.5 }
            return filled ? min(away, 10_000) : -min(away, 10_000)
        }
    }
    /// Squared distance to the nearest 0, first down the columns, then along the rows (Felzenszwalb and Huttenlocher).
    private static func squared(_ start: [Float], _ width: Int, _ height: Int) -> [Float] {
        var values = start
        let most = max(width, height)
        var line = [Float](repeating: 0, count: most), done = line
        var place = [Int](repeating: 0, count: most), edge = [Float](repeating: 0, count: most + 1)
        values.withUnsafeMutableBufferPointer { values in
            func pass(_ first: Int, _ step: Int, _ count: Int) {
                for index in 0..<count { line[index] = values[first + index * step] }
                var last = 0
                place[0] = 0; edge[0] = -.infinity; edge[1] = .infinity
                for index in stride(from: 1, to: count, by: 1) {
                    func meet(_ other: Int) -> Float { ((line[index] + Float(index * index)) - (line[other] + Float(other * other))) / Float(2 * (index - other)) }
                    var cross = meet(place[last])
                    while last > 0, cross <= edge[last] { last -= 1; cross = meet(place[last]) }
                    last += 1
                    place[last] = index; edge[last] = cross; edge[last + 1] = .infinity
                }
                var part = 0
                for index in 0..<count {
                    while edge[part + 1] < Float(index) { part += 1 }
                    let away = Float(index - place[part])
                    done[index] = away * away + line[place[part]]
                }
                for index in 0..<count { values[first + index * step] = done[index] }
            }
            for column in 0..<width { pass(column, width, height) }
            for row in 0..<height { pass(row * width, 1, width) }
        }
        return values
    }
}
