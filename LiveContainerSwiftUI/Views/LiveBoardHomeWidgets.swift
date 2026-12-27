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
        }
    }
    var detail: String {
        switch self {
        case .photo: return "Your own picture"
        case .motion: return "Plays silently in a loop"
        case .clock: return "Analog, digital or big"
        case .calendar: return "Today or the whole month"
        case .battery: return "This iPhone’s charge"
        case .interface: return "Change interface with a tap"
        case .game: return "One game, ready to play"
        case .recent: return "Carry on where you left off"
        case .favorites: return "Your starred games"
        case .tool: return "Any tool or Settings"
        case .search: return "Find a game quickly"
        case .name: return "Your Home name over a live effect"
        case .note: return "A few words of your own"
        case .refresh: return "Days left before refreshing"
        case .storage: return "Free space on this iPhone"
        case .memory: return "Memory free for games"
        }
    }
    static let picks: [Self] = [.photo, .motion]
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
    var launch: (LCAppModel) -> Void = { _ in }
    var openInterface: () -> Void = {}
    var search: () -> Void = {}
}

struct LiveBoardHomeWidgetCard: View {
    typealias Widget = LiveBoardHomeLayout.Widget
    let widget: Widget
    var context = StrataWidgetContext()
    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(.white)
            .modifier(LiveBoardWidgetBackground(appearance: widget.appearance, palette: palette, active: context.active))
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(widget.kind.title + " widget")
    }
    private var palette: StrataLook.Palette { widget.tint.flatMap { StrataLook.Palette(rawValue: $0) } ?? .midnight }
    private var design: String { widget.shownDesign }
    private var small: Bool { widget.size == .small }

    @ViewBuilder private var content: some View {
        switch widget.kind {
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
        }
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
                Text(tool?.detail ?? "Touch and hold, then Edit Widget").font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(3)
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
        switch widget.shownDesign {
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
            StrataMotionView(url: url, playing: active && !reduceMotion, maxPixels: widget.size == .small ? 420 : 720)
        } else if let image = photos.image(widget.photo) {
            Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped()
        } else {
            VStack(spacing: 10) {
                Image(systemName: widget.kind.symbol).font(.largeTitle)
                Text(widget.kind == .motion ? "Choose GIF or video" : "Choose photo").font(.caption)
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
    private struct Reading { var part = 0.0, value = "—", detail = "", warns = false, symbol = "" }
    @State private var reading = Reading()
    private var color: Color { reading.warns ? .orange : .green }
    var body: some View {
        layout
            .task(id: kind) {
                UIDevice.current.isBatteryMonitoringEnabled = true
                while !Task.isCancelled {
                    reading = read()
                    try? await Task.sleep(nanoseconds: kind == .memory ? 5_000_000_000 : 60_000_000_000)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in if kind == .battery { reading = read() } }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in if kind == .battery { reading = read() } }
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
    private func read() -> Reading {
        switch kind {
        case .battery:
            let level = Double(UIDevice.current.batteryLevel), state = UIDevice.current.batteryState
            let charging = state == .charging || state == .full
            guard level >= 0 else { return Reading(detail: "Not available") }
            return Reading(part: level, value: "\(Int((level * 100).rounded()))%", detail: charging ? "Charging" : "On battery", warns: level < 0.2 && !charging, symbol: charging ? "bolt.fill" : "")
        case .storage:
            let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
            guard let values = try? LCPath.docPath.resourceValues(forKeys: keys), let total = values.volumeTotalCapacity, total > 0, let free = values.volumeAvailableCapacityForImportantUsage else { return Reading(detail: "Not available") }
            let used = min(1, max(0, 1 - Double(free) / Double(total)))
            return Reading(part: used, value: ByteCountFormatter.string(fromByteCount: free, countStyle: .file), detail: "free of " + ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file), warns: used > 0.92)
        case .memory:
            let status = LCUtils.strataMemoryStatus() as? [String: Any] ?? [:]
            let free = (status["availableMB"] as? NSNumber)?.doubleValue ?? 0, used = (status["usedMB"] as? NSNumber)?.doubleValue ?? 0
            guard free > 0 else { return Reading(detail: "Not available") }
            let value = free >= 1024 ? String(format: "%.1f GB", free / 1024) : "\(Int(free)) MB"
            return Reading(part: min(1, used / (used + free)), value: value, detail: "free · \(Int(used)) MB used", warns: free < 400)
        default:
            guard let expiry = StrataRefreshExpiry.installedExpiry() else { return Reading(detail: "No expiry found") }
            let left = max(0, expiry.timeIntervalSinceNow), days = Int(left / 86400)
            let value = left <= 0 ? "Expired" : days > 0 ? "\(days) d" : "\(max(1, Int(left / 3600))) h"
            return Reading(part: min(1, left / (7 * 86400)), value: value, detail: "until " + expiry.formatted(date: .abbreviated, time: .shortened), warns: left < 2 * 86400)
        }
    }
}

private struct StrataInterfaceWidget: View {
    let buttons: Bool
    let size: LiveBoardHomeLayout.Widget.Size
    let open: () -> Void
    @AppStorage("LiveBoardMode", store: LCUtils.appGroupUserDefault) private var mode = "ios"
    @AppStorage("StrataHiddenInterfaces", store: LCUtils.appGroupUserDefault) private var hidden = ""
    @AppStorage(StrataInterfaceSplit.key, store: LCUtils.appGroupUserDefault) private var split = false
    private var modes: [LiveBoardMode] {
        let away = Set(hidden.split(separator: ",").map(String.init))
        return LiveBoardMode.allCases.filter { !away.contains($0.rawValue) || $0.rawValue == mode }
    }
    var body: some View {
        if buttons {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
            LazyVGrid(columns: columns, spacing: size == .small ? 12 : 14) {
                ForEach(modes) { item in choice(item) }
            }.padding(14)
        } else {
            let current = LiveBoardMode(rawValue: mode) ?? .ios
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: current.symbol).font(.system(size: 28))
                Spacer(minLength: 0)
                Text(current.title).font(.system(size: 18, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Text("Tap to change interface").font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
            }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
    private func choice(_ item: LiveBoardMode) -> some View {
        // With separate portrait and landscape interfaces, the choice is made in its own window.
        Button { if split { open() } else { mode = item.rawValue } } label: {
            VStack(spacing: 4) {
                Image(systemName: item.symbol).font(.system(size: size == .small ? 19 : 24)).frame(height: 28)
                if size != .small { Text(item.title).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7) }
            }.frame(maxWidth: .infinity, minHeight: 40).contentShape(Rectangle())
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
        case .small: return list ? 2 : 4
        case .medium: return list ? 2 : 4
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
        Text(StrataName.shown(saved)).font(.system(size: small ? 30 : 52, weight: .bold, design: .rounded))
            .multilineTextAlignment(corner ? .leading : .center).lineLimit(2).minimumScaleFactor(0.3)
            .shadow(color: .black.opacity(0.35), radius: 8)
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner ? .bottomLeading : .center)
    }
}

private struct LiveBoardWidgetBackground: ViewModifier {
    let appearance: LiveBoardHomeLayout.Widget.Appearance
    let palette: StrataLook.Palette
    let active: Bool
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 26, style: .continuous) }
    private var colors: [Color] { palette.colors.map { Color(red: Double($0.x), green: Double($0.y), blue: Double($0.z)) } }
    @ViewBuilder func body(content: Content) -> some View {
        switch appearance {
        case .glass: content.liveBoardGlass(radius: 26)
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
