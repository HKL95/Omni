import SwiftUI

/// What is known about the selected game, as one line: its category, playtime, when it was last played and its version.
struct StrataGameFacts: View {
    let app: LCAppModel
    let category: String
    let favorite: Bool
    /// Narrow places leave out this week and the version.
    var short = false
    @ObservedObject private var playtime = StrataPlaytime.shared
    private var key: String { liveBoardAppKey(app) }
    private var last: Date? {
        if let time = playtime.log.last[key] { return Date(timeIntervalSince1970: time) }
        return app.appInfo.lastLaunched as Date?
    }
    var body: some View {
        HStack(spacing: 10) {
            Text(category.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.5)
                .padding(.horizontal, 8).padding(.vertical, 4).background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
            if favorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow).accessibilityLabel("Favorite") }
            StrataPlaytimeLabel(key: key)
            if !short, week >= 60 { fact("calendar", StrataPlaytimeLog.text(week) + " this week") }
            if let last { fact("clock.arrow.circlepath", Self.ago(last), spoken: "Last played " + Self.ago(last)) }
            if !short, let version = app.appInfo.version(), !version.isEmpty { fact("number", version, spoken: "Version " + version) }
        }.lineLimit(1).fixedSize(horizontal: true, vertical: false)
    }
    private var week: Double { playtime.log.week(key).reduce(0) { $0 + $1.seconds } }
    private func fact(_ symbol: String, _ text: String, spoken: String? = nil) -> some View {
        HStack(spacing: 4) { Image(systemName: symbol); Text(text) }
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
            .accessibilityElement(children: .ignore).accessibilityLabel((spoken ?? text).ui)
    }
    static func ago(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 1 { return "Yesterday" }
        if days < 14 { return "\(days) days ago" }
        return days < 60 ? "\(days / 7) weeks ago" : "\(days / 30) months ago"
    }
}

/// The facts and the small signs together, on one line that scrolls if it has to.
struct StrataGameLine: View {
    let app: LCAppModel
    let category: String
    let favorite: Bool
    var align = Alignment.leading
    /// Without what it uses, for tight places.
    var short = false
    /// The width it may use, for a line that sits in the middle or on the right.
    var width: CGFloat?
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                StrataGameFacts(app: app, category: category, favorite: favorite, short: short)
                if short { StrataPerformanceIcons(app: app) } else { StrataGameTags(app: app) }
            }.padding(.trailing, 20).frame(minWidth: width, alignment: align)
        }.frame(height: 24).strataFade(trailing: 20)
    }
}

/// The selected game in one bar: its name, what is known about it, and Play.
struct StrataGameBar<Actions: View>: View {
    let app: LCAppModel
    let name: String
    let category: String
    let favorite: Bool
    var place: String?
    var size: CGFloat = 20
    @ViewBuilder let actions: () -> Actions
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(name).font(.system(size: size, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                        .shadow(color: .black.opacity(0.4), radius: 8).accessibilityIdentifier("selected.title")
                    if let place { Text(place).font(.caption).foregroundStyle(.white.opacity(0.6)).fixedSize() }
                }
                StrataGameLine(app: app, category: category, favorite: favorite)
            }.frame(maxWidth: .infinity, alignment: .leading)
            actions()
        }
    }
}

// MARK: Soft edges

extension View {
    /// Fades what scrolls out of sight, instead of cutting it off.
    func strataFade(top: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0) -> some View {
        mask {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if top > 0 { LinearGradient(stops: StrataFade.stops, startPoint: .top, endPoint: .bottom).frame(height: top) }
                    Color.black
                    if bottom > 0 { LinearGradient(stops: StrataFade.stops, startPoint: .bottom, endPoint: .top).frame(height: bottom) }
                }
                if trailing > 0 { LinearGradient(stops: StrataFade.stops, startPoint: .trailing, endPoint: .leading).frame(width: trailing) }
            }.ignoresSafeArea(.container, edges: bottom > 0 || trailing > 0 ? [] : .bottom)
        }
    }
}
private enum StrataFade {
    /// Slow at both ends, so that no line shows where the fade begins.
    static let stops: [Gradient.Stop] = [.init(color: .clear, location: 0), .init(color: .black.opacity(0.16), location: 0.25), .init(color: .black.opacity(0.5), location: 0.5),
                                         .init(color: .black.opacity(0.84), location: 0.75), .init(color: .black, location: 1)]
}

/// Play, and the button for everything else about a game.
struct StrataPlayPair: View {
    let title: String
    var compact = false
    var busy = false
    let play: () -> Void
    let more: () -> Void
    var body: some View {
        let height: CGFloat = compact ? 38 : 46
        HStack(spacing: 10) {
            Button(action: play) {
                Label(title, systemImage: "play.fill")
                    .font(.system(size: compact ? 15 : 17, weight: .semibold)).lineLimit(1).padding(.horizontal, compact ? 16 : 22).frame(height: height)
                    .background(Capsule().fill(Color.white)).foregroundStyle(.black).contentShape(Capsule())
            }.disabled(busy).accessibilityIdentifier("gallery.play")
            Button(action: more) {
                Image(systemName: "ellipsis").font(.system(size: 18, weight: .bold)).frame(width: height, height: height)
                    .background(Circle().fill(Color.white.opacity(0.18))).contentShape(Circle())
            }.accessibilityLabel("Options").accessibilityIdentifier("gallery.options")
        }.buttonStyle(.plain).fixedSize()
    }
}

// MARK: Categories and visibility

/// The one place for categories and hidden games. Every interface shares what is set here.
struct StrataCategoriesView: View {
    let apps: [LCAppModel]
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    @AppStorage("LiveBoardModeLibraries", store: LCUtils.appGroupUserDefault) private var saved = "{}"
    @State private var newCategory = ""
    // Any interface gives the same shared library.
    private static let mode = "cinematic"
    private var library: LiveBoardModeLibrary { LiveBoardSharedCategories.library(LiveBoardLibraryCache.decode(saved), mode: Self.mode) }
    private func update(_ change: (inout LiveBoardModeLibrary) -> Void) {
        var all = LiveBoardLibraryCache.decode(saved), state = library
        change(&state); LiveBoardSharedCategories.store(state, mode: Self.mode, into: &all)
        if let data = try? JSONEncoder().encode(all), let text = String(data: data, encoding: .utf8) { saved = text }
    }
    var body: some View {
        let state = library
        Form {
            Section("Categories") {
                HStack {
                    TextField("New category", text: $newCategory).submitLabel(.done).accessibilityIdentifier("categories.name")
                    Button("Add") { update { _ = $0.addCategory(newCategory) }; newCategory = "" }
                        .disabled(newCategory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("categories.add")
                }
                ForEach(state.categories, id: \.self) { name in
                    HStack {
                        Text(name)
                        Spacer(minLength: 8)
                        Button(role: .destructive) { update { $0.removeCategory(name) } } label: { Image(systemName: "trash").foregroundStyle(.red) }
                            .buttonStyle(.strataPlain).accessibilityLabel(("Remove " + name).ui)
                    }
                }
            }
            Section("Games") { ForEach(apps, id: \.self) { app in row(app, state) } }
        }.navigationTitle("Categories & visibility").navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ app: LCAppModel, _ state: LiveBoardModeLibrary) -> some View {
        let key = liveBoardAppKey(app)
        return VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { !state.hidden.contains(key) }, set: { show in update { if show { $0.hidden.remove(key) } else { $0.hidden.insert(key) } } })) {
                HStack(spacing: 10) {
                    LiveBoardIconImage(app: app, dark: false).frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    Text(verbatim: names.name(app)).lineLimit(1)
                }
            }
            StrataPicker("Category", selection: Binding(get: { state.assignments[key] ?? "" }, set: { name in update { $0.assignments[key] = name.isEmpty ? nil : name } }),
                         options: [""] + state.categories) { $0.isEmpty ? "None" : $0 }
        }
    }
}

/// The same page as a window of its own, for the Layout menu.
struct StrataCategoriesSheet: View {
    let apps: [LCAppModel]
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            StrataCategoriesView(apps: apps).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.navigationViewStyle(.stack).preferredColorScheme(.dark).strataControllerPanel()
    }
}
