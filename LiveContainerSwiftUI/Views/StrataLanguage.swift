import Foundation

/// Puts text that is built while Omni runs into the language chosen in Omni. Plain labels are looked up by
/// SwiftUI itself; this covers messages with names and numbers already filled in, such as "Backed up 3 games".
/// A text without a translation is returned as it is.
final class StrataLanguage: @unchecked Sendable {
    private struct Pattern { let pieces: [String]; let words: [String]; let length: Int }
    private let table: [String: String]
    private var patterns: [Pattern] = []
    private var known: [String: String] = [:]
    private let lock = NSLock()

    private static let gate = NSLock()
    private static var chosen: StrataLanguage?
    /// nil in English and in languages that only have LiveContainer's own texts.
    static var current: StrataLanguage? {
        get { gate.lock(); defer { gate.unlock() }; return chosen }
        set { gate.lock(); chosen = newValue; gate.unlock() }
    }
    static func load(_ name: String?) -> StrataLanguage? {
        guard let name, name.hasPrefix("zh"),
              let url = Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: name),
              let table = NSDictionary(contentsOf: url) as? [String: String] else { return nil }
        return StrataLanguage(table: table)
    }
    static func translate(_ text: String) -> String { current?.translate(text) ?? text }

    init(table: [String: String]) {
        self.table = table
        var seen = Set<[String]>()
        for (key, value) in table where key.contains("%") && !key.hasPrefix("lc.") {
            let pieces = Self.split(key), words = Self.split(value)
            guard pieces.count > 1, pieces.count == words.count, seen.insert(pieces).inserted else { continue }
            let length = pieces.reduce(0) { $0 + $1.filter(\.isLetter).count }
            if length > 0 { patterns.append(Pattern(pieces: pieces, words: words, length: length)) }
        }
        // The most specific sentence first, then a fixed order, so the same text always reads the same.
        patterns.sort { $0.length != $1.length ? $0.length > $1.length : $0.pieces.joined(separator: "%") < $1.pieces.joined(separator: "%") }
    }

    /// The fixed parts around each %@ and %lld.
    private static func split(_ text: String) -> [String] {
        text.replacingOccurrences(of: "%lld", with: "%@").components(separatedBy: "%@").map { $0.replacingOccurrences(of: "%%", with: "%") }
    }

    func translate(_ text: String) -> String {
        guard text.count > 1, text.count < 1500, text.unicodeScalars.contains(where: { ("a"..."z").contains($0) || ("A"..."Z").contains($0) }) else { return text }
        lock.lock(); defer { lock.unlock() }
        if let done = known[text] { return done }
        let result = whole(text) ?? parts(text) ?? whole(text, joined: true) ?? text
        if known.count > 1500 { known.removeAll() }
        known[text] = result
        return result
    }

    /// `joined` also accepts a blank that spans several texts; otherwise "Backed up · 3 games" would be read as
    /// "… games" with "Backed up · 3" as the number.
    private func whole(_ text: String, depth: Int = 0, joined: Bool = false) -> String? {
        if let exact = table[text] { return exact }
        guard depth < 2 else { return nil }
        for pattern in patterns {
            guard let values = Self.match(text, pattern.pieces),
                  // With so few letters, as in "3 h", only numbers may stand in the blanks: a name could look the same.
                  pattern.length >= 4 || !values.contains(where: { $0.contains(where: \.isLetter) }),
                  joined || !values.contains(where: { $0.contains(" · ") || $0.contains("\n") }) else { continue }
            var result = pattern.words[0]
            for (index, value) in values.enumerated() { result += (whole(value, depth: depth + 1) ?? value) + pattern.words[index + 1] }
            return result
        }
        return nil
    }
    /// "Backed up · 3 games" and texts of several lines are made of texts that each have their own translation.
    private func parts(_ text: String) -> String? {
        for mark in ["\n", " · ", ", "] where text.contains(mark) {
            let old = text.components(separatedBy: mark)
            let new = old.map { part in part.isEmpty ? part : whole(part) ?? (mark == "\n" ? parts(part) : nil) ?? part }
            // A comma also separates words inside a name, so there every part must be known.
            if mark == ", " ? zip(old, new).allSatisfy({ $0 != $1 }) : new != old { return new.joined(separator: mark) }
        }
        return nil
    }
    static func match(_ text: String, _ pieces: [String]) -> [String]? {
        guard let first = pieces.first, let last = pieces.last, text.hasPrefix(first), text.hasSuffix(last), text.count > first.count + last.count else { return nil }
        var rest = text.dropFirst(first.count).dropLast(last.count), values: [String] = []
        for piece in pieces.dropFirst().dropLast() {
            if piece.isEmpty { return nil }
            guard let range = rest.range(of: piece), range.lowerBound > rest.startIndex else { return nil }
            values.append(String(rest[..<range.lowerBound])); rest = rest[range.upperBound...]
        }
        guard !rest.isEmpty else { return nil }
        return values + [String(rest)]
    }
}

extension String {
    /// This text in the language of Omni's own screens. Never use it for the name of a game, a file or a person.
    var ui: String { StrataLanguage.translate(self) }
}
