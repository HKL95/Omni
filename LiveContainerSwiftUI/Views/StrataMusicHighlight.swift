import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif

/// Finds the part of a track worth hearing: past a quiet opening, where the music gets going.
enum StrataMusicHighlight {
    /// One loudness value for each half second.
    static let step = 0.5

    /// Where to begin, in seconds, so that `length` seconds are as full as possible. An even track begins at its beginning.
    static func start(_ levels: [Float], length: Double) -> Double {
        let values = levels.map { $0.isFinite ? Double(max(0, $0)) : 0 }, count = values.count
        guard let peak = values.max(), peak > 0, let lead = values.firstIndex(where: { $0 > peak * 0.08 }) else { return 0 }
        let window = max(1, Int(length / step))
        // Nothing to choose from: only silence at the beginning is skipped.
        guard count - lead > window + 6 else { return count - lead >= min(window, count) - 6 ? Double(lead) * step : 0 }
        var sums = [0.0]
        for value in values { sums.append(sums[sums.count - 1] + value) }
        func mean(_ from: Int, _ to: Int) -> Double {
            let a = max(0, from), b = min(count, to)
            return b > a ? (sums[b] - sums[a]) / Double(b - a) : 0
        }
        let places = lead...(count - window), fullest = places.map { mean($0, $0 + window) }.max() ?? 1
        guard fullest > 0 else { return 0 }
        var best = lead, score = -Double.infinity
        for place in places {
            let full = mean(place, place + window) / fullest
            // A step up in loudness is usually where a new section begins.
            let rise = place == lead ? 0 : min(1, max(0, (mean(place, place + 8) - mean(place - 8, place)) / peak))
            let now = full + 0.4 * rise - 0.15 * Double(place) / Double(count)
            if now > score + 1e-9 { score = now; best = place }
        }
        // A little earlier, so the fade is over when it begins.
        return Double(best > lead ? max(lead, best - 2) : lead) * step
    }

    /// Where a part that repeats has got to. Close to its end, it is better begun again.
    static func place(from: Double, start: Double, length: Double, elapsed: Double) -> Double {
        let end = start + length, first = max(0, end - from), passed = max(0, elapsed)
        let place = passed < first ? from + passed : length > 0 ? start + (passed - first).truncatingRemainder(dividingBy: length) : start
        return end - place < 6 ? start : place
    }

    #if canImport(AVFoundation)
    /// Reads at most six minutes. Never on the main thread.
    static func levels(_ url: URL) -> [Float] {
        guard let file = try? AVAudioFile(forReading: url) else { return [] }
        let format = file.processingFormat, frames = AVAudioFrameCount(format.sampleRate * step)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return [] }
        var result: [Float] = []
        while result.count < 720, file.framePosition < file.length, !Task.isCancelled {
            guard (try? file.read(into: buffer, frameCount: frames)) != nil, buffer.frameLength > 0, let samples = buffer.floatChannelData?[0] else { break }
            var sum: Float = 0, used: Float = 0
            for index in stride(from: 0, to: Int(buffer.frameLength), by: 8) { sum += samples[index] * samples[index]; used += 1 }
            result.append((sum / max(1, used)).squareRoot())
        }
        return result
    }
    /// The part to play and repeat. Without `seconds` it is the whole track.
    static func part(_ url: URL, seconds: Double?) -> (start: Double, length: Double) {
        let whole = (try? AVAudioPlayer(contentsOf: url))?.duration ?? 30
        guard let seconds else { return (0, whole) }
        let begin = min(start(levels(url), length: seconds), max(0, whole - 5))
        return (begin, min(seconds, whole - begin))
    }
    #endif
}
