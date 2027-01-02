import SwiftUI

/// Where you are with each game: a status, up to five stars and a note.
struct StrataJournal: Codable, Equatable {
    enum Status: String, Codable, CaseIterable {
        case none, backlog, playing, finished, completed, paused, dropped
        var title: String {
            switch self {
            case .none: return "No status"
            case .backlog: return "Want to play"
            case .playing: return "Playing"
            case .finished: return "Finished"
            case .completed: return "100% done"
            case .paused: return "Paused"
            case .dropped: return "Dropped"
            }
        }
    }
    var status = Status.none
    var stars = 0
    var note = ""
    static let key = "StrataJournal"
    var isEmpty: Bool { status == .none && stars == 0 && note.isEmpty }
    /// In a few words, for a line under a name.
    var summary: String {
        [status == .none ? "" : status.title, stars > 0 ? String(repeating: "★", count: stars) : ""].filter { !$0.isEmpty }.joined(separator: " ")
    }
    static func all() -> [String: StrataJournal] {
        guard let data = LCUtils.appGroupUserDefault.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: StrataJournal].self, from: data)) ?? [:]
    }
    static func entry(_ game: String) -> StrataJournal { all()[game] ?? .init() }
    static func save(_ entry: StrataJournal, for game: String) {
        var map = all()
        map[game] = entry.isEmpty ? nil : entry
        if let data = try? JSONEncoder().encode(map) { LCUtils.appGroupUserDefault.set(data, forKey: key) }
    }
}

/// In Game Config: the status, the stars and the note of one game.
struct StrataJournalCard: View {
    let game: String
    @State private var entry = StrataJournal()
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Status").font(.subheadline.weight(.semibold))
                Spacer()
                Picker("Status", selection: Binding(get: { entry.status }, set: { entry.status = $0; keep() })) {
                    ForEach(StrataJournal.Status.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.menu)
            }
            HStack(spacing: 6) {
                Text("Rating").font(.subheadline.weight(.semibold))
                Spacer()
                ForEach(1...5, id: \.self) { star in
                    Button { entry.stars = entry.stars == star ? 0 : star; keep() } label: {
                        Image(systemName: star <= entry.stars ? "star.fill" : "star").font(.title3).foregroundStyle(.yellow).frame(width: 30, height: 36).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("\(star) stars")
                }
            }
            TextField("Note, such as where you stopped", text: Binding(get: { entry.note }, set: { entry.note = String($0.prefix(200)); keep() }))
                .submitLabel(.done).padding(10).background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(14).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onAppear { entry = StrataJournal.entry(game) }
    }
    private func keep() { StrataJournal.save(entry, for: game) }
}
