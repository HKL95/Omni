import SwiftUI
import UIKit
import ImageIO

/// Widget photos are owned copies, not links into the user's Photos library.
@MainActor final class LiveBoardWidgetPhotos: ObservableObject {
    static let shared = LiveBoardWidgetPhotos()
    private let cache = NSCache<NSString, UIImage>()
    init() { cache.countLimit = 12; cache.totalCostLimit = 32 * 1024 * 1024 }
    var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Strata/Widgets", isDirectory: true)
    }
    private func url(_ name: String) -> URL? {
        let file = URL(fileURLWithPath: name)
        guard name == file.lastPathComponent, (["jpg"] + Self.moving).contains(file.pathExtension.lowercased()), UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil else { return nil }
        return directory.appendingPathComponent(name)
    }
    private static let moving = ["gif", "mp4", "mov", "m4v"]
    /// The GIF or video itself, when that is what was chosen.
    func motion(_ name: String?) -> URL? {
        guard let name, let file = url(name), Self.moving.contains(file.pathExtension.lowercased()) else { return nil }
        return file
    }
    func save(motion source: URL) throws -> String {
        let kind = source.pathExtension.lowercased()
        guard Self.moving.contains(kind) else { throw CocoaError(.fileReadUnsupportedScheme) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = UUID().uuidString + "." + kind
        try FileManager.default.copyItem(at: source, to: directory.appendingPathComponent(name))
        return name
    }
    /// Files of widgets that are gone. Done at the next start, so Undo can still bring a widget back.
    func purge(keeping names: Set<String>) {
        for file in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [] where !names.contains(file) { remove(file) }
    }
    func image(_ name: String?) -> UIImage? {
        guard let name, let file = url(name) else { return nil }
        if let image = cache.object(forKey: name as NSString) { return image }
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1024] as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cg)
        cache.setObject(image, forKey: name as NSString, cost: cg.bytesPerRow * cg.height)
        return image
    }
    func save(_ image: UIImage) throws -> String {
        guard image.size.width > 0, image.size.height > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let factor = min(1, 2000 / max(image.size.width, image.size.height))
        let size = CGSize(width: max(1, image.size.width * factor), height: max(1, image.size.height * factor))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let copy = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = copy.jpegData(compressionQuality: 0.9) else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".jpg"
        try data.write(to: directory.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        // Decode only a display-sized thumbnail when this photo first appears.
        cache.removeObject(forKey: name as NSString)
        return name
    }
    func remove(_ name: String?) {
        guard let name, let file = url(name) else { return }
        try? FileManager.default.removeItem(at: file); cache.removeObject(forKey: name as NSString)
    }
}

extension LiveBoardHomeLayout.Widget.Kind {
    var title: String {
        switch self {
        case .photo: return "Photo"
        case .motion: return "GIF & Video"
        case .clock: return "Clock"
        case .calendar: return "Calendar"
        case .battery: return "Battery"
        case .interface: return "Interface"
        case .game: return "Game"
        case .recent: return "Recently Played"
        case .favorites: return "Favorites"
        case .tool: return "Tool"
        case .search: return "Search"
        case .name: return "Name"
        case .note: return "Note"
        case .refresh: return "Refresh"
        case .storage: return "Storage"
        case .memory: return "Memory"
        case .status: return "Omni"
        case .today: return "Today"
        case .hub: return "Game Hub"
        case .playtime: return "Playtime"
        case .surprise: return "Surprise Me"
        case .saves: return "Game Saves"
        case .toggle: return "Switch"
        case .controls: return "Control Panel"
        case .vpn: return "VPN"
        case .renew: return "Refresh Now"
        case .music: return "Game Music"
        case .countdown: return "Countdown"
        case .world: return "World Clock"
        case .streak: return "Streak"
        case .pad: return "Controller"
        case .fresh: return "New Games"
        case .forgotten: return "Play Again"
        case .shelf: return "Category"
        }
    }
    var symbol: String {
        switch self {
        case .photo: return "photo.on.rectangle"
        case .motion: return "play.rectangle.on.rectangle"
        case .clock: return "clock"
        case .calendar: return "calendar"
        case .battery: return "battery.100"
        case .interface: return "square.grid.3x3.fill"
        case .game: return "gamecontroller.fill"
        case .recent: return "clock.arrow.circlepath"
        case .favorites: return "star.fill"
        case .tool: return "wrench.and.screwdriver.fill"
        case .search: return "magnifyingglass"
        case .name: return "textformat"
        case .note: return "note.text"
        case .refresh: return "arrow.triangle.2.circlepath"
        case .storage: return "internaldrive"
        case .memory: return "memorychip"
        case .status: return "circle.grid.2x2.fill"
        case .today: return "sun.max.fill"
        case .hub: return "gamecontroller.fill"
        case .playtime: return "clock.fill"
        case .surprise: return "dice.fill"
        case .saves: return "icloud.fill"
        case .toggle: return "switch.2"
        case .controls: return "slider.horizontal.3"
        case .vpn: return "shield.fill"
        case .renew: return "arrow.triangle.2.circlepath.circle.fill"
        case .music: return "music.note"
        case .countdown: return "hourglass"
        case .world: return "globe"
        case .streak: return "flame.fill"
        case .pad: return "gamecontroller.fill"
        case .fresh: return "sparkles"
        case .forgotten: return "arrow.counterclockwise"
        case .shelf: return "tag.fill"
        }
    }
    var detail: String {
        switch self {
        case .photo: return "Your picture"
        case .motion: return "Loops silently"
        case .clock: return "Three faces"
        case .calendar: return "Day or month"
        case .battery: return "Charge"
        case .interface: return "Switch interface"
        case .game: return "One game"
        case .recent: return "Last opened"
        case .favorites: return "Starred games"
        case .tool: return "Any tool"
        case .search: return "Find a game"
        case .name: return "Your Home name"
        case .note: return "Your words"
        case .refresh: return "Time left"
        case .storage: return "Free space"
        case .memory: return "Free for games"
        case .status: return "Version, refresh, memory, storage"
        case .today: return "Time, date, battery, refresh"
        case .hub: return "Last game, recent, storage"
        case .playtime: return "Hours played"
        case .surprise: return "Opens any game"
        case .saves: return "Backed up or not"
        case .toggle: return "One tap"
        case .controls: return "Your switches together"
        case .vpn: return "Tap to connect"
        case .renew: return "Refreshes with one tap"
        case .music: return "What plays, on and off"
        case .countdown: return "Days to a date"
        case .world: return "Time in another city"
        case .streak: return "Days played in a row"
        case .pad: return "Its battery"
        case .fresh: return "Added last"
        case .forgotten: return "Not opened for a while"
        case .shelf: return "One of your categories"
        }
    }
    static let picks: [Self] = [.photo, .motion]
}

extension LiveBoardHomeLayout.Widget.Size {
    var radius: CGFloat { little ? 16 : 26 }
}

/// What widgets show and do, supplied by the Home Screen.
struct StrataWidgetContext {
    var apps: [String: LCAppModel] = [:]
    var recent: [LCAppModel] = []
    var favorites: [LCAppModel] = []
    var tools: [StrataToolsPage.Tool] = []
    var artwork: LiveBoardArtworkStore? = nil
    var dark = false
    var active = true
    /// The user's categories with their games.
    var categories: () -> [(String, [LCAppModel])] = { [] }
    var launch: (LCAppModel) -> Void = { _ in }
    var openInterface: () -> Void = {}
    var search: () -> Void = {}
}

@MainActor enum StrataWidgetGames {
    private static func games(_ context: StrataWidgetContext) -> [LCAppModel] {
        context.apps.values.filter { !($0.appInfo is StrataSettingsAppInfo) && !($0.appInfo is BuiltInSideStoreAppInfo) }
    }
    static func fresh(_ context: StrataWidgetContext) -> [LCAppModel] {
        games(context).compactMap { app in (app.appInfo.installationDate as Date?).map { (app, $0) } }.sorted { $0.1 > $1.1 }.prefix(12).map { $0.0 }
    }
    /// Played before, but not in the last week; the longest ago first.
    static func forgotten(_ context: StrataWidgetContext) -> [LCAppModel] {
        let week = Date().addingTimeInterval(-7 * 86_400)
        return games(context).compactMap { app in (app.appInfo.lastLaunched as Date?).map { (app, $0) } }.filter { $0.1 < week }.sorted { $0.1 < $1.1 }.prefix(12).map { $0.0 }
    }
    static func shelf(_ name: String?, _ context: StrataWidgetContext) -> (name: String, games: [LCAppModel]) {
        let all = context.categories()
        let found = all.first { $0.0 == name } ?? all.first
        return (found?.0 ?? "Category", found?.1 ?? [])
    }
}

struct LiveBoardHomeWidgetCard: View {
    typealias Widget = LiveBoardHomeLayout.Widget
    let widget: Widget
    var context = StrataWidgetContext()
    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(.white)
            .modifier(LiveBoardWidgetBackground(appearance: widget.appearance, palette: palette, active: context.active, radius: widget.size.radius))
            .clipShape(RoundedRectangle(cornerRadius: widget.size.radius, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(widget.kind.title + " widget")
    }
    private var palette: StrataLook.Palette { widget.tint.flatMap { StrataLook.Palette(rawValue: $0) } ?? .midnight }
    private var design: String { widget.shownDesign }
    private var small: Bool { widget.size == .small }

    @ViewBuilder private var content: some View {
        if widget.kind == .toggle { StrataSwitchWidget(id: widget.option, size: widget.size) }
        else if widget.size.little && !LiveBoardHomeLayout.Widget.Kind.picks.contains(widget.kind) { StrataLittleWidget(widget: widget, context: context) } else { full }
    }
    @ViewBuilder private var full: some View {
        switch widget.kind {
        case .surprise, .saves, .vpn, .renew, .music, .countdown, .world, .streak, .pad: StrataLittleWidget(widget: widget, context: context)
        case .toggle: StrataSwitchWidget(id: widget.option, size: widget.size)
        case .controls: StrataControlsWidget(option: widget.option, names: design == "Names", size: widget.size)
        case .fresh: games(StrataWidgetGames.fresh(context), "Games you add appear here")
        case .forgotten: games(StrataWidgetGames.forgotten(context), "Nothing is waiting")
        case .shelf:
            let shelf = StrataWidgetGames.shelf(widget.option, context)
            games(shelf.games, "No games in it", title: shelf.name)
        case .photo, .motion: StrataPhotoWidget(widget: widget, active: context.active)
        case .clock: StrataClockWidget(design: design, small: small)
        case .calendar: StrataCalendarWidget(month: design == "Month", small: small)
        case .battery, .storage, .memory, .refresh: StrataGaugeWidget(kind: widget.kind, design: design, small: small)
        case .interface: StrataInterfaceWidget(buttons: design == "Buttons", size: widget.size, open: context.openInterface)
        case .game: StrataGameWidget(app: widget.option.flatMap { context.apps[$0] } ?? context.recent.first, poster: design == "Poster", context: context)
        case .recent: StrataGamesWidget(title: "Recently Played", symbol: "clock.arrow.circlepath", apps: context.recent, empty: "Games you play appear here", list: design == "List", size: widget.size, context: context)
        case .favorites: StrataGamesWidget(title: "Favorites", symbol: "star.fill", apps: context.favorites, empty: "Star a game to see it here", list: design == "List", size: widget.size, context: context)
        case .tool: toolCard
        case .search:
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: small ? 24 : 22, weight: .semibold))
                Text(small ? "Search" : "Search games").font(.system(size: 18, weight: .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                if !small { Spacer(minLength: 0) }
            }.padding(18)
        case .name: StrataNameWidget(corner: design == "Corner", small: small)
        case .note: noteCard
        case .status: StrataStatusWidget(design: design, size: widget.size)
        case .today: StrataTodayWidget(month: design == "Calendar", size: widget.size)
        case .hub: StrataHubWidget(poster: design == "Poster", size: widget.size, context: context)
        case .playtime: StrataPlaytimeWidget(week: design == "Week", size: widget.size, context: context)
        }
    }
    private func games(_ apps: [LCAppModel], _ empty: String, title: String? = nil) -> some View {
        StrataGamesWidget(title: title ?? widget.kind.title, symbol: widget.kind.symbol, apps: apps, empty: empty, list: design == "List", size: widget.size, context: context)
    }
    @ViewBuilder private var toolCard: some View {
        let tool = context.tools.first { $0.id == widget.option }
        if design == "Icon" {
            Image(systemName: tool?.symbol ?? "wrench.and.screwdriver.fill").font(.system(size: 54, weight: .medium))
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: tool?.symbol ?? "wrench.and.screwdriver.fill").font(.system(size: 26))
                Spacer(minLength: 0)
                Text(tool?.title ?? "Choose a tool").font(.system(size: 17, weight: .semibold)).lineLimit(2)
                Text(tool?.detail ?? "Hold to edit").font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(3)
            }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
    private var noteCard: some View {
        let text = widget.option ?? ""
        let quote = design == "Quote"
        return VStack(alignment: quote ? .center : .leading, spacing: 6) {
            if quote { Image(systemName: "quote.opening").font(.title2).foregroundStyle(.white.opacity(0.5)) }
            Text(text.isEmpty ? "Your note" : text)
                .font(.system(size: small ? 17 : 21, weight: quote ? .regular : .semibold, design: quote ? .serif : .rounded))
                .multilineTextAlignment(quote ? .center : .leading).minimumScaleFactor(0.5)
                .opacity(text.isEmpty ? 0.5 : 1)
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: quote ? .center : .topLeading)
    }
}

private struct StrataPhotoWidget: View {
    let widget: LiveBoardHomeLayout.Widget
    let active: Bool
    @ObservedObject private var photos = LiveBoardWidgetPhotos.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        switch widget.size.little ? "Full" : widget.shownDesign {
        case "Framed":
            media.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)).padding(10)
        case "Caption":
            media.overlay(alignment: .bottomLeading) {
                Text((widget.option ?? "").isEmpty ? "Caption" : widget.option ?? "").font(.system(size: 17, weight: .semibold)).lineLimit(2)
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom))
            }
        default: media
        }
    }
    @ViewBuilder private var media: some View {
        if let url = photos.motion(widget.photo) {
            StrataMotionView(url: url, playing: active && !reduceMotion, maxPixels: widget.size.little ? 240 : widget.size == .small ? 420 : 720)
        } else if let image = photos.image(widget.photo) {
            Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped()
        } else {
            VStack(spacing: 10) {
                Image(systemName: widget.kind.symbol).font(widget.size.little ? .title2 : .largeTitle)
                if !widget.size.little { Text(widget.kind == .motion ? "Choose GIF or video" : "Choose photo").font(.caption) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct StrataClockWidget: View {
    let design: String
    let small: Bool
    var body: some View {
        TimelineView(.everyMinute) { timeline in face(timeline.date) }
    }
    @ViewBuilder private func face(_ date: Date) -> some View {
        switch design {
        case "Digital":
            VStack(alignment: .leading, spacing: 4) {
                Text(date, format: .dateTime.weekday(.wide)).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                Text(date, style: .time).font(.system(size: small ? 36 : 60, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
                Text(date, format: .dateTime.day().month(.wide)).font(.subheadline).foregroundStyle(.white.opacity(0.7))
            }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case "Big":
            Text(date, style: .time).font(.system(size: 130, weight: .thin, design: .rounded)).lineLimit(1).minimumScaleFactor(0.2).padding(12)
        default:
            HStack(spacing: 14) {
                analog(date).aspectRatio(1, contentMode: .fit)
                if !small {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(date, style: .time).font(.system(size: 30, weight: .light, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(date, format: .dateTime.weekday(.wide)).font(.subheadline).foregroundStyle(.white.opacity(0.7))
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(14)
        }
    }
    private func analog(_ date: Date) -> some View {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        let minute = Double(parts.minute ?? 0), hour = Double((parts.hour ?? 0) % 12)
        return GeometryReader { g in
            let radius = min(g.size.width, g.size.height) / 2
            ZStack {
                Circle().fill(.white)
                ForEach(1...12, id: \.self) { n in number(n, radius: radius) }
                Capsule().fill(.black).frame(width: 4, height: radius * 0.46).offset(y: -radius * 0.23).rotationEffect(.degrees(hour * 30 + minute * 0.5))
                Capsule().fill(.black).frame(width: 3, height: radius * 0.66).offset(y: -radius * 0.33).rotationEffect(.degrees(minute * 6))
                Circle().fill(.black).frame(width: 7, height: 7)
            }.frame(width: radius * 2, height: radius * 2).frame(width: g.size.width, height: g.size.height)
        }
    }
    private func number(_ n: Int, radius: CGFloat) -> some View {
        let angle = Double(n) * .pi / 6, reach = Double(radius) * 0.78
        return Text("\(n)").font(.system(size: max(9, radius * 0.23), weight: .medium, design: .rounded)).foregroundStyle(.black)
            .offset(x: CGFloat(sin(angle) * reach), y: CGFloat(-cos(angle) * reach))
    }
}

private struct StrataCalendarWidget: View {
    let month: Bool
    let small: Bool
    var body: some View {
        TimelineView(.periodic(from: Calendar.current.startOfDay(for: Date()), by: 3600)) { timeline in
            if month { grid(timeline.date) } else { day(timeline.date) }
        }
    }
    private func day(_ date: Date) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(date, format: .dateTime.weekday(.wide)).textCase(.uppercase).font(.system(size: 12, weight: .semibold)).foregroundStyle(.red)
                Text(date, format: .dateTime.day()).font(.system(size: 58, weight: .light, design: .rounded))
                Text(date, format: .dateTime.month(.wide)).font(.system(size: 14, weight: .medium))
            }
            Spacer(minLength: 0)
            if !small { Text(date, format: .dateTime.year()).font(.system(size: 26, weight: .light, design: .rounded)).foregroundStyle(.white.opacity(0.6)) }
        }.padding(18)
    }
    private func grid(_ date: Date) -> some View {
        let calendar = Calendar.current
        let first = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
        let count = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let today = calendar.component(.day, from: date)
        let cells: [Int] = Array(repeating: 0, count: lead) + Array(1...count)
        let size: CGFloat = small ? 9 : 12
        return VStack(alignment: .leading, spacing: 3) {
            Text(date, format: .dateTime.month(.wide)).font(.system(size: size + 2, weight: .bold)).foregroundStyle(.red)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: small ? 2 : 3) {
                ForEach(cells.indices, id: \.self) { index in
                    let value = cells[index]
                    Text(value == 0 ? " " : "\(value)").font(.system(size: size, weight: value == today ? .bold : .medium, design: .rounded))
                        .frame(width: size * 1.7, height: size * 1.5)
                        .background { if value == today { Circle().fill(.red) } }
                }
            }
        }.padding(small ? 11 : 14).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Battery, storage, memory and refresh share the same three layouts.
private struct StrataGaugeWidget: View {
    let kind: LiveBoardHomeLayout.Widget.Kind
    let design: String
    let small: Bool
    typealias Reading = StrataReading
    @State private var reading = Reading()
    private var color: Color { reading.warns ? .orange : .green }
    var body: some View {
        layout
            .task(id: kind) {
                UIDevice.current.isBatteryMonitoringEnabled = true
                while !Task.isCancelled {
                    reading = StrataReading.read(kind)
                    try? await Task.sleep(nanoseconds: kind == .memory ? 5_000_000_000 : 60_000_000_000)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in if kind == .battery { reading = StrataReading.read(kind) } }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in if kind == .battery { reading = StrataReading.read(kind) } }
    }
    private var heading: some View {
        HStack(spacing: 6) {
            Image(systemName: reading.symbol.isEmpty ? kind.symbol : reading.symbol).font(.system(size: 18, weight: .semibold))
            Text(kind.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 0)
        }.foregroundStyle(.white.opacity(0.8))
    }
    @ViewBuilder private var layout: some View {
        switch design {
        case "Ring":
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(.white.opacity(0.18), lineWidth: 10)
                    Circle().trim(from: 0, to: CGFloat(reading.part)).stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        Image(systemName: reading.symbol.isEmpty ? kind.symbol : reading.symbol).font(.system(size: 15))
                        Text(reading.value).font(.system(size: 18, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
                    }.padding(14)
                }.aspectRatio(1, contentMode: .fit)
                if !small {
                    VStack(alignment: .leading, spacing: 4) { Text(kind.title).font(.headline); Text(reading.detail).font(.caption).foregroundStyle(.white.opacity(0.7)) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(18)
        case "Number":
            VStack(alignment: .leading, spacing: 2) {
                Text(reading.value).font(.system(size: small ? 48 : 68, weight: .semibold, design: .rounded)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.4)
                Text(reading.detail).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
            }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 8) {
                heading
                Spacer(minLength: 0)
                Text(reading.value).font(.system(size: 34, weight: .medium, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2))
                        Capsule().fill(color).frame(width: geometry.size.width * CGFloat(reading.part))
                    }
                }.frame(height: 6)
                Text(reading.detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }.padding(16)
        }
    }
}

/// One live value: how full it is, in words, and whether it needs attention.
struct StrataReading {
    var part = 0.0, value = "—", detail = "", warns = false, symbol = ""
    @MainActor static func read(_ kind: LiveBoardHomeLayout.Widget.Kind) -> StrataReading {
        switch kind {
        case .battery:
            let level = Double(UIDevice.current.batteryLevel), state = UIDevice.current.batteryState
            let charging = state == .charging || state == .full
            guard level >= 0 else { return StrataReading(detail: "Not available") }
            return StrataReading(part: level, value: "\(Int((level * 100).rounded()))%", detail: charging ? "Charging" : "On battery", warns: level < 0.2 && !charging, symbol: charging ? "bolt.fill" : "")
        case .storage:
            let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
            guard let values = try? LCPath.docPath.resourceValues(forKeys: keys), let total = values.volumeTotalCapacity, total > 0, let free = values.volumeAvailableCapacityForImportantUsage else { return StrataReading(detail: "Not available") }
            let used = min(1, max(0, 1 - Double(free) / Double(total)))
            return StrataReading(part: used, value: ByteCountFormatter.string(fromByteCount: free, countStyle: .file), detail: "free of " + ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file), warns: used > 0.92)
        case .memory:
            let status = LCUtils.strataMemoryStatus() as? [String: Any] ?? [:]
            let free = (status["availableMB"] as? NSNumber)?.doubleValue ?? 0, used = (status["usedMB"] as? NSNumber)?.doubleValue ?? 0
            guard free > 0 else { return StrataReading(detail: "Not available") }
            let value = free >= 1024 ? String(format: "%.1f GB", free / 1024) : "\(Int(free)) MB"
            return StrataReading(part: min(1, used / (used + free)), value: value, detail: "free · \(Int(used)) MB used", warns: free < 400)
        default:
            guard let expiry = StrataRefreshExpiry.installedExpiry() else { return StrataReading(detail: "No expiry found") }
            let left = max(0, expiry.timeIntervalSinceNow), days = Int(left / 86400)
            let value = left <= 0 ? "Expired" : days > 0 ? "\(days) d" : "\(max(1, Int(left / 3600))) h"
            return StrataReading(part: min(1, left / (7 * 86400)), value: value, detail: "until " + expiry.formatted(date: .abbreviated, time: .shortened), warns: left < 2 * 86400)
        }
    }
}


struct StrataLive: Identifiable {
    let kind: LiveBoardHomeLayout.Widget.Kind
    let reading: StrataReading
    var id: String { kind.rawValue }
}
/// Several live values that refresh together, for the widgets that combine them.
private struct StrataReadings<Content: View>: View {
    let kinds: [LiveBoardHomeLayout.Widget.Kind]
    @ViewBuilder let content: ([StrataLive]) -> Content
    @State private var readings: [StrataReading] = []
    var body: some View {
        content(kinds.indices.map { StrataLive(kind: kinds[$0], reading: readings.indices.contains($0) ? readings[$0] : StrataReading()) })
            .task(id: kinds) {
                UIDevice.current.isBatteryMonitoringEnabled = true
                while !Task.isCancelled {
                    readings = kinds.map { StrataReading.read($0) }
                    try? await Task.sleep(nanoseconds: 15_000_000_000)
                }
            }
    }
}

private struct StrataRing: View {
    let kind: LiveBoardHomeLayout.Widget.Kind
    let reading: StrataReading
    var line: CGFloat = 6
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: line)
            Circle().trim(from: 0, to: CGFloat(reading.part)).stroke(reading.color(kind), style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
            Image(systemName: reading.symbol.isEmpty ? kind.symbol : reading.symbol).font(.system(size: line * 2.4, weight: .semibold))
        }.padding(line / 2).aspectRatio(1, contentMode: .fit)
    }
}
extension StrataReading {
    func color(_ kind: LiveBoardHomeLayout.Widget.Kind) -> Color {
        if warns { return .orange }
        switch kind {
        case .refresh: return .cyan
        case .memory: return .green
        case .storage: return .purple
        default: return .mint
        }
    }
}

/// Everything about Omni at a glance: version, refresh time left, memory and storage.
private struct StrataStatusWidget: View {
    let design: String
    let size: LiveBoardHomeLayout.Widget.Size
    typealias Item = StrataLive
    private var small: Bool { size == .small }
    private var tall: Bool { size == .large || size == .extraLarge }
    private var kinds: [LiveBoardHomeLayout.Widget.Kind] { small && design != "Rings" ? [.refresh, .memory, .storage] : [.refresh, .memory, .storage, .battery] }
    var body: some View {
        StrataReadings(kinds: kinds) { items in
            VStack(alignment: .leading, spacing: tall ? 14 : 8) {
                heading
                switch design {
                case "Bars": bars(items)
                case "Numbers": numbers(items)
                default: rings(items)
                }
            }.padding(small ? 12 : 15).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
    private var heading: some View {
        HStack(spacing: 6) {
            Text(StrataName.app).font(.system(size: tall ? 20 : 13, weight: .bold))
            Text(small ? StrataVersion.marketing : StrataVersion.full).font(.system(size: tall ? 14 : 11, weight: .medium)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            Spacer(minLength: 0)
        }
    }
    @ViewBuilder private func rings(_ items: [Item]) -> some View {
        if small { pairs(items, font: 11, line: 4, gap: 5) }
        else if tall { pairs(items, font: 15, line: 11, gap: 14) }
        else { HStack(spacing: 14) { ForEach(items) { item in ring(item, font: 12, line: 6) } }.frame(maxHeight: .infinity) }
    }
    /// Two rows of two that share the height that is left. A grid would take the width as its measure and grow out of the card.
    private func pairs(_ items: [Item], font: CGFloat, line: CGFloat, gap: CGFloat) -> some View {
        VStack(spacing: gap) {
            ForEach([0, 2], id: \.self) { start in
                HStack(spacing: gap) { ForEach(Array(items.dropFirst(start).prefix(2))) { item in ring(item, font: font, line: line) } }.frame(maxHeight: .infinity)
            }
        }
    }
    private func ring(_ item: Item, font: CGFloat, line: CGFloat) -> some View {
        VStack(spacing: small ? 2 : 4) {
            StrataRing(kind: item.kind, reading: item.reading, line: line)
            Text(item.reading.value).font(.system(size: font, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func bars(_ items: [Item]) -> some View {
        VStack(spacing: small ? 7 : tall ? 16 : 6) {
            ForEach(items) { item in
                VStack(spacing: 3) {
                    HStack(spacing: 5) {
                        Image(systemName: item.kind.symbol).frame(width: small ? 13 : 18)
                        if !small { Text(item.kind.title) }
                        Spacer(minLength: 2)
                        Text(item.reading.value).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.6)
                    }.font(.system(size: small ? 11 : tall ? 15 : 11))
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.18))
                            Capsule().fill(item.reading.color(item.kind)).frame(width: geometry.size.width * CGFloat(item.reading.part))
                        }
                    }.frame(height: tall ? 8 : 4)
                }
            }
        }.frame(maxHeight: .infinity)
    }
    private func numbers(_ items: [Item]) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .leading), count: small ? 1 : 2)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: small ? 4 : tall ? 26 : 8) {
            ForEach(items) { item in
                HStack(spacing: 7) {
                    Image(systemName: item.kind.symbol).font(.system(size: tall ? 20 : 13)).foregroundStyle(item.reading.color(item.kind)).frame(width: tall ? 26 : 18)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.reading.value).font(.system(size: tall ? 26 : small ? 15 : 18, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                        if !small { Text(item.kind.title).font(.system(size: tall ? 13 : 10)).foregroundStyle(.white.opacity(0.65)) }
                    }
                }
            }
        }.frame(maxHeight: .infinity)
    }
}

/// Time and date with the battery and the refresh time left.
private struct StrataTodayWidget: View {
    let month: Bool
    let size: LiveBoardHomeLayout.Widget.Size
    private var small: Bool { size == .small }
    private var tall: Bool { size == .large || size == .extraLarge }
    var body: some View {
        StrataReadings(kinds: [.battery, .refresh]) { items in
            VStack(alignment: .leading, spacing: 8) {
                if tall {
                    clock(80)
                    StrataCalendarWidget(month: true, small: false).frame(maxHeight: .infinity)
                } else if month && !small {
                    HStack(spacing: 6) { StrataCalendarWidget(month: true, small: true); clock(34) }.frame(maxHeight: .infinity)
                } else {
                    clock(small ? 38 : 58).frame(maxHeight: .infinity)
                }
                HStack(spacing: small ? 8 : 18) {
                    ForEach(items) { item in
                        Label { Text(item.reading.value).lineLimit(1).minimumScaleFactor(0.7) } icon: { Image(systemName: item.reading.symbol.isEmpty ? item.kind.symbol : item.reading.symbol).foregroundStyle(item.reading.color(item.kind)) }
                    }
                }.font(.system(size: small ? 11 : 14, weight: .semibold, design: .rounded))
            }.padding(15).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
    private func clock(_ font: CGFloat) -> some View {
        TimelineView(.everyMinute) { timeline in
            VStack(alignment: .leading, spacing: 0) {
                Text(timeline.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated)).font(.system(size: small ? 12 : 15, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                Text(timeline.date, style: .time).font(.system(size: font, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.4)
            }
        }
    }
}

/// The last game, the ones before it, and the room left for more.
private struct StrataHubWidget: View {
    let poster: Bool
    let size: LiveBoardHomeLayout.Widget.Size
    let context: StrataWidgetContext
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    private var small: Bool { size == .small }
    private var tall: Bool { size == .large || size == .extraLarge }
    var body: some View {
        StrataReadings(kinds: [.memory, .storage]) { items in
            VStack(alignment: .leading, spacing: 9) {
                if poster && !small { lead } else { plain }
                if !small { others }
                footer(items)
            }.padding(poster && !small ? 0 : 13).padding(.bottom, poster && !small ? 12 : 0).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
    @ViewBuilder private var lead: some View {
        if let app = context.recent.first {
            Button { context.launch(app) } label: { StrataGameWidget(app: app, poster: true, context: context).frame(maxWidth: .infinity, maxHeight: .infinity) }.buttonStyle(.plain)
        } else { empty }
    }
    @ViewBuilder private var plain: some View {
        if let app = context.recent.first {
            Button { context.launch(app) } label: {
                HStack(spacing: 10) {
                    icon(app, small ? 44 : 50)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Continue").font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                        Text(names.name(app)).font(.system(size: small ? 13 : 17, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 0)
                }.frame(maxHeight: .infinity).contentShape(Rectangle())
            }.buttonStyle(.plain)
        } else { empty }
    }
    private var empty: some View { Label("No game yet", systemImage: "gamecontroller").font(.caption).frame(maxWidth: .infinity, maxHeight: .infinity) }
    private var others: some View {
        let side: CGFloat = tall ? 54 : 34
        return HStack(spacing: 10) {
            ForEach(Array(context.recent.dropFirst().prefix(tall ? 4 : 5)), id: \.self) { app in
                Button { context.launch(app) } label: { icon(app, side) }.buttonStyle(.plain).accessibilityLabel(names.name(app))
            }
        }.padding(.horizontal, poster ? 13 : 0)
    }
    private func footer(_ items: [StrataLive]) -> some View {
        HStack(spacing: small ? 6 : 16) {
            ForEach(items) { item in
                HStack(spacing: 4) { Image(systemName: item.kind.symbol).foregroundStyle(item.reading.color(item.kind)); Text(item.reading.value).lineLimit(1).minimumScaleFactor(0.6) }
            }
        }.font(.system(size: small ? 10 : 12, weight: .semibold, design: .rounded)).padding(.horizontal, poster && !small ? 13 : 0)
    }
    private func icon(_ app: LCAppModel, _ side: CGFloat) -> some View {
        LiveBoardIconImage(app: app, dark: context.dark).frame(width: side, height: side).strataIcon(radius: side * 0.23, size: side)
    }
}

private struct StrataInterfaceWidget: View {
    let buttons: Bool
    let size: LiveBoardHomeLayout.Widget.Size
    let open: () -> Void
    @AppStorage("LiveBoardMode", store: LCUtils.appGroupUserDefault) private var mode = "ios"
    @AppStorage("StrataHiddenInterfaces", store: LCUtils.appGroupUserDefault) private var hidden = ""
    @AppStorage(StrataInterfaceOrder.key, store: LCUtils.appGroupUserDefault) private var order = ""
    @AppStorage(StrataInterfaceSplit.key, store: LCUtils.appGroupUserDefault) private var split = false
    private var modes: [LiveBoardMode] {
        let away = Set(hidden.split(separator: ",").map(String.init))
        let shown = LiveBoardMode.allCases.filter { !away.contains($0.rawValue) || $0.rawValue == mode }.map(\.rawValue)
        return StrataInterfaceOrder.sorted(shown, saved: order).compactMap { LiveBoardMode(rawValue: $0) }
    }
    var body: some View {
        if buttons {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
            LazyVGrid(columns: columns, spacing: size == .small ? 8 : 14) {
                ForEach(modes) { item in choice(item) }
            }.padding(14)
        } else {
            let current = LiveBoardMode(rawValue: mode) ?? .ios
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: current.symbol).font(.system(size: 28))
                Spacer(minLength: 0)
                Text(current.title).font(.system(size: 18, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
    private func choice(_ item: LiveBoardMode) -> some View {
        // With separate portrait and landscape interfaces, the choice is made in its own window.
        Button { if split { open() } else { mode = item.rawValue } } label: {
            VStack(spacing: 4) {
                Image(systemName: item.symbol).font(.system(size: size == .small ? 19 : 24)).frame(height: size == .small ? 26 : 28)
                if size != .small { Text(item.title).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7) }
            }.frame(maxWidth: .infinity, minHeight: size == .small ? 30 : 40).contentShape(Rectangle())
                .opacity(!split && item.rawValue == mode ? 1 : 0.6)
        }.buttonStyle(.plain).accessibilityLabel(item.title)
    }
}

private struct StrataGameWidget: View {
    let app: LCAppModel?
    let poster: Bool
    let context: StrataWidgetContext
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    var body: some View {
        if let app {
            if poster { picture(app) } else {
                LiveBoardIconImage(app: app, dark: context.dark).clipped()
            }
        } else {
            VStack(spacing: 8) { Image(systemName: "gamecontroller.fill").font(.largeTitle); Text("Choose a game").font(.caption) }
        }
    }
    private func picture(_ app: LCAppModel) -> some View {
        let key = liveBoardAppKey(app)
        let image = context.artwork?.image(for: key, kind: .background) ?? context.artwork?.image(for: key, kind: .tall) ?? LiveBoardIconStore.background(app, dark: context.dark)
        return Color.clear
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipped()
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 10) {
                    LiveBoardIconImage(app: app, dark: context.dark).frame(width: 38, height: 38).strataIcon(radius: 9, size: 38)
                    Text(names.name(app)).font(.system(size: 15, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    Image(systemName: "play.fill").font(.system(size: 15))
                }.padding(12)
            }
    }
}

private struct StrataGamesWidget: View {
    let title: String
    let symbol: String
    let apps: [LCAppModel]
    let empty: String
    let list: Bool
    let size: LiveBoardHomeLayout.Widget.Size
    let context: StrataWidgetContext
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    private var limit: Int {
        switch size {
        case .mini, .wide, .upright, .small, .medium: return list ? 2 : 4
        case .large: return list ? 5 : 12
        case .extraLarge: return list ? 8 : 20
        }
    }
    var body: some View {
        let shown = Array(apps.prefix(limit))
        VStack(alignment: .leading, spacing: 8) {
            if size != .small { Label(title, systemImage: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.75)) }
            if shown.isEmpty { Text(empty).font(.caption).foregroundStyle(.white.opacity(0.7)).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if list { VStack(spacing: 8) { ForEach(shown, id: \.self) { app in row(app) } }; Spacer(minLength: 0) }
            else { icons(shown) }
        }.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private func icons(_ shown: [LCAppModel]) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: size == .small ? 2 : 4)
        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(shown, id: \.self) { app in
                Button { context.launch(app) } label: {
                    VStack(spacing: 4) {
                        icon(app, side: 52)
                        if size != .small { Text(names.name(app)).font(.system(size: 10)).lineLimit(1) }
                    }
                }.buttonStyle(.plain).accessibilityLabel(names.name(app))
            }
        }.frame(maxHeight: .infinity)
    }
    private func row(_ app: LCAppModel) -> some View {
        Button { context.launch(app) } label: {
            HStack(spacing: 10) {
                icon(app, side: 40)
                Text(names.name(app)).font(.system(size: 14, weight: .medium)).lineLimit(2).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if size != .small { Image(systemName: "play.fill").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)) }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func icon(_ app: LCAppModel, side: CGFloat) -> some View {
        LiveBoardIconImage(app: app, dark: context.dark).frame(width: side, height: side).strataIcon(radius: side * 0.23, size: side)
    }
}

private struct StrataNameWidget: View {
    let corner: Bool
    let small: Bool
    @AppStorage(StrataHomeName.key, store: LCUtils.appGroupUserDefault) private var saved = ""
    var body: some View {
        let name = StrataHomeName.decode(saved), shown = StrataName.shown(saved)
        Text(name.capitals ? shown.uppercased() : shown).font(name.uiFont(small ? 30 : 52))
            .foregroundStyle(LinearGradient(colors: name.finish == .match ? [.white] : name.colors(nil), startPoint: .top, endPoint: .bottom))
            .multilineTextAlignment(corner ? .leading : .center).lineLimit(2).minimumScaleFactor(0.3)
            .shadow(color: .black.opacity(0.35), radius: 8)
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner ? .bottomLeading : .center)
    }
}

private struct LiveBoardWidgetBackground: ViewModifier {
    let appearance: LiveBoardHomeLayout.Widget.Appearance
    let palette: StrataLook.Palette
    let active: Bool
    let radius: CGFloat
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
    private var colors: [Color] { palette.colors.map { Color(red: Double($0.x), green: Double($0.y), blue: Double($0.z)) } }
    @ViewBuilder func body(content: Content) -> some View {
        switch appearance {
        case .glass: content.liveBoardGlass(radius: radius)
        case .clear: content
        case .color: content.background(LinearGradient(colors: [colors[1], colors[0]], startPoint: .topLeading, endPoint: .bottomTrailing), in: shape).overlay(edge)
        case .live:
            content.background { StrataBackdropView(look: StrataLook(style: Self.effect(palette), palette: palette), colors: palette.colors, playing: active) }.overlay(edge)
        case .gradient:
            content.background(LinearGradient(colors: [Color(white: 0.16), Color(white: 0.035)], startPoint: .topLeading, endPoint: .bottomTrailing), in: shape).overlay(edge)
        }
    }
    private var edge: some View { shape.strokeBorder(.white.opacity(0.12), lineWidth: 0.5) }
    private static func effect(_ palette: StrataLook.Palette) -> StrataLook.Style {
        switch palette {
        case .ocean, .midnight: return .water
        case .gold, .rose, .violet: return .silk
        case .emerald: return .aurora
        case .graphite: return .dust
        default: return .flow
        }
    }
}
