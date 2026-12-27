import Foundation

/// What two Omnis tell each other. One JSON message per line.
struct StrataPlayMessage: Codable, Equatable {
    enum Kind: String, Codable { case hello, invite, accept, decline }
    struct Game: Codable, Hashable { var bundle: String; var name: String }
    var kind: Kind
    var id = ""
    var name = ""
    var address: String?
    var games: [Game] = []
    var game: Game?

    static let limit = 200_000
    var line: Data? { (try? JSONEncoder().encode(self)).map { $0 + Data([10]) } }
    /// Takes the complete messages out of `buffer`. Anything unreadable is skipped, and all text is kept short.
    static func take(from buffer: inout Data) -> [StrataPlayMessage] {
        var result: [StrataPlayMessage] = []
        while let end = buffer.firstIndex(of: 10) {
            let line = Data(buffer[buffer.startIndex..<end])
            buffer = Data(buffer[buffer.index(after: end)...])
            guard var message = try? JSONDecoder().decode(StrataPlayMessage.self, from: line) else { continue }
            message.name = String(message.name.prefix(24))
            message.address = message.address.map { String($0.prefix(45)) }
            message.games = message.games.prefix(500).map { Game(bundle: String($0.bundle.prefix(200)), name: String($0.name.prefix(80))) }
            result.append(message)
        }
        return result
    }
    /// The same game, even if it was signed under another identifier.
    static func same(_ a: Game, _ b: Game) -> Bool {
        if a.bundle == b.bundle { return true }
        func plain(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
        return !plain(a.name).isEmpty && plain(a.name) == plain(b.name)
    }
}
