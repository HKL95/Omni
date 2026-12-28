import SwiftUI
import GameController

/// Widgets as big as an app icon, or two of them: one fact or one tap.
struct StrataLittleWidget: View {
    typealias Kind = LiveBoardHomeLayout.Widget.Kind
    let widget: LiveBoardHomeLayout.Widget
    let context: StrataWidgetContext
    @ObservedObject private var playtime = StrataPlaytime.shared
    @ObservedObject private var saves = StrataSaves.shared
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    @ObservedObject private var vpn = StrataVPNStatus.shared
    @ObservedObject private var refresh = StrataAutoRefresh.shared
    @ObservedObject private var music = StrataNowPlaying.shared
    @AppStorage(StrataGameSounds.enabledKey, store: LCUtils.appGroupUserDefault) private var plays = true
    @State private var reading = StrataReading()
    /// Changes when a controller comes or goes.
    @State private var pads = 0
    /// What every shape shows: a sign, a value and what it means.
    private struct Fact { var symbol = "", head = "", value = "", title = "", more = "", part: Double?, color = Color.white }
    private var kind: Kind { widget.kind }
    private var gauge: Bool { [.battery, .storage, .memory, .refresh].contains(kind) }

    /// The words under a one-cell widget, like an app's name.
    @MainActor static func label(_ widget: LiveBoardHomeLayout.Widget, context: StrataWidgetContext) -> String {
        switch widget.kind {
        case .tool: return context.tools.first { $0.id == widget.option }?.title ?? widget.kind.title
        case .game: return game(widget, context).map { LiveBoardAppCustomization.shared.name($0) } ?? widget.kind.title
        case .toggle: return StrataSwitches.shared.find(widget.option)?.title ?? widget.kind.title
        case .countdown: return LiveBoardHomeLayout.Countdown(widget.option).map { $0.name.isEmpty ? "Countdown" : $0.name } ?? widget.kind.title
        case .world: return city(widget.option)
        default: return widget.kind.title
        }
    }
    static func city(_ id: String?) -> String { (id ?? "Asia/Tokyo").split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? "" }
    private static func game(_ widget: LiveBoardHomeLayout.Widget, _ context: StrataWidgetContext) -> LCAppModel? {
        widget.option.flatMap { context.apps[$0] } ?? context.recent.first
    }

    var body: some View {
        TimelineView(.everyMinute) { timeline in shape(fact(timeline.date)) }
            .task(id: kind) { await follow() }
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in pads += 1 }
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in pads += 1 }
            .task(id: saves.ready) { if kind == .saves, saves.ready, saves.rows.isEmpty { saves.show() } }
    }
    private func follow() async {
        if kind == .vpn {
            while !Task.isCancelled { await vpn.look(); try? await Task.sleep(nanoseconds: 5_000_000_000) }
            return
        }
        guard gauge else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        while !Task.isCancelled {
            reading = StrataReading.read(kind)
            try? await Task.sleep(nanoseconds: kind == .memory ? 10_000_000_000 : 60_000_000_000)
        }
    }
    private func fact(_ date: Date) -> Fact {
        switch kind {
        case .clock:
            return Fact(head: date.formatted(.dateTime.weekday(.abbreviated)), value: date.formatted(date: .omitted, time: .shortened), title: date.formatted(.dateTime.day().month(.abbreviated)))
        case .calendar:
            return Fact(head: date.formatted(.dateTime.weekday(.abbreviated)).uppercased(), value: date.formatted(.dateTime.day()), title: date.formatted(.dateTime.month(.wide)), color: .red)
        case .battery, .storage, .memory, .refresh:
            let symbol = reading.symbol.isEmpty ? kind.symbol : reading.symbol
            return Fact(symbol: symbol, value: reading.value, title: kind.title, part: reading.part, color: reading.color(kind))
        case .playtime:
            let week = playtime.log.week().reduce(0) { $0 + $1.seconds }
            return Fact(symbol: kind.symbol, value: StrataPlaytimeLog.text(week), title: "This week", more: StrataPlaytimeLog.text(playtime.log.week().last?.seconds ?? 0) + " today", color: .cyan)
        case .saves: return savesFact(date)
        case .tool:
            let tool = context.tools.first { $0.id == widget.option }
            return Fact(symbol: tool?.symbol ?? kind.symbol, title: tool?.title ?? "Choose a tool")
        case .surprise: return Fact(symbol: kind.symbol, title: "Surprise Me", color: .yellow)
        case .vpn:
            let short = vpn.state == .on ? "On" : vpn.state == .connecting ? "…" : vpn.state == .silent ? "No answer" : "Off"
            return Fact(symbol: vpn.state == .on ? "checkmark.shield.fill" : "shield.slash.fill", value: short, title: vpn.name.isEmpty ? "VPN" : vpn.name, color: vpn.state == .on ? .green : vpn.state == .silent ? .orange : .white)
        case .renew: return renewFact(date)
        case .music:
            let title = !plays ? "Game music is off" : music.title ?? "Nothing plays"
            return Fact(symbol: plays ? "music.note" : "speaker.slash.fill", title: title, color: plays ? .pink : .white)
        case .countdown:
            guard let count = LiveBoardHomeLayout.Countdown(widget.option) else { return Fact(symbol: kind.symbol, title: "Choose a date") }
            let days = count.days(date), name = count.name.isEmpty ? count.date.formatted(.dateTime.day().month(.abbreviated)) : count.name
            return Fact(symbol: days == 0 ? "party.popper.fill" : kind.symbol, value: days == 0 ? "Today" : "\(abs(days)) d", title: days < 0 ? "since " + name : name, color: .yellow)
        case .world:
            let zone = TimeZone(identifier: widget.option ?? "Asia/Tokyo") ?? .current
            var time = Date.FormatStyle(date: .omitted, time: .shortened); time.timeZone = zone
            var day = Date.FormatStyle().weekday(.abbreviated); day.timeZone = zone
            return Fact(head: date.formatted(day), value: date.formatted(time), title: Self.city(widget.option))
        case .streak:
            let days = playtime.log.streak(today: date)
            return Fact(symbol: kind.symbol, value: "\(days)", title: days == 1 ? "day in a row" : "days in a row", more: playtime.log.last.values.max().map { "Last played " + StrataAgo.text(Date(timeIntervalSince1970: $0), now: date) } ?? "", color: days > 0 ? .orange : .white)
        case .pad: return padFact
        default: return Fact(symbol: kind.symbol, title: kind.title)
        }
    }
    private func renewFact(_ date: Date) -> Fact {
        if refresh.busy { return Fact(symbol: "hourglass", value: "…", title: "Refreshing", color: .cyan) }
        guard let expiry = refresh.installedExpiry else { return Fact(symbol: kind.symbol, title: "Refresh Now", color: .cyan) }
        let left = max(0, expiry.timeIntervalSince(date)), days = Int(left / 86_400)
        return Fact(symbol: kind.symbol, value: days > 0 ? "\(days) d" : "\(Int(left / 3_600)) h", title: refresh.result == .failed ? "Couldn’t refresh" : "Refresh Now", more: refresh.lastSuccess.map { "Refreshed " + StrataAgo.text($0, now: date) } ?? "", color: left < 2 * 86_400 || refresh.result == .failed ? .orange : .cyan)
    }
    private var padFact: Fact {
        _ = pads
        guard let pad = GCController.current ?? GCController.controllers().first else { return Fact(symbol: "gamecontroller", title: "No controller") }
        let name = pad.vendorName ?? "Controller"
        guard let battery = pad.battery, battery.batteryState != .unknown else { return Fact(symbol: "gamecontroller.fill", title: name, color: .green) }
        let level = Double(battery.batteryLevel), charging = battery.batteryState == .charging
        return Fact(symbol: "gamecontroller.fill", value: "\(Int((level * 100).rounded()))%", title: charging ? name + ", charging" : name, part: level, color: level < 0.2 && !charging ? .orange : .green)
    }
    private func savesFact(_ date: Date) -> Fact {
        guard saves.ready else { return Fact(symbol: kind.symbol, value: "Set up", title: kind.title) }
        let open = saves.rows.filter { $0.state != .same && $0.state != .none }.count
        if saves.rows.isEmpty { return Fact(symbol: kind.symbol, value: "…", title: kind.title) }
        let last = StrataQuickFacts.lastBackup, ago = last.map { "Backed up " + StrataAgo.text($0, now: date) } ?? "No backup yet"
        // One cell has room for one value: how long ago.
        if open == 0 { return Fact(symbol: "checkmark.icloud.fill", value: widget.size == .mini ? last.map { StrataAgo.short($0, now: date) } ?? "Never" : "Synced", title: widget.size == .wide ? ago : kind.title, more: ago, color: .green) }
        return Fact(symbol: "exclamationmark.icloud.fill", value: "\(open) open", title: widget.size == .wide ? ago : kind.title, more: ago, color: .orange)
    }

    // MARK: Shapes
    @ViewBuilder private func shape(_ fact: Fact) -> some View {
        if kind == .game { game }
        else {
            switch widget.size {
            case .mini: square(fact)
            case .wide: wide(fact)
            case .upright: upright(fact)
            default: card(fact)
            }
        }
    }
    @ViewBuilder private func sign(_ fact: Fact, _ size: CGFloat) -> some View {
        if fact.symbol.isEmpty { Text(fact.head).font(.system(size: size * 0.8, weight: .bold)).foregroundStyle(fact.color == .white ? .white.opacity(0.75) : fact.color).lineLimit(1) }
        else { Image(systemName: fact.symbol).font(.system(size: size, weight: .semibold)).foregroundStyle(fact.color) }
    }
    private func value(_ text: String, _ size: CGFloat) -> some View {
        Text(text).font(.system(size: size, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.45)
    }
    private func bar(_ part: Double, _ color: Color) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Capsule().fill(color).frame(width: max(3, geometry.size.width * CGFloat(part)))
            }
        }.frame(height: 3)
    }
    private func square(_ fact: Fact) -> some View {
        VStack(spacing: 3) {
            if fact.value.isEmpty { sign(fact, 28) } else {
                sign(fact, fact.symbol.isEmpty ? 14 : 16)
                value(fact.value, kind == .calendar ? 27 : 17)
            }
            if let part = fact.part { bar(part, fact.color) }
        }.padding(.horizontal, 7).padding(.vertical, 5)
    }
    private func wide(_ fact: Fact) -> some View {
        HStack(spacing: 11) {
            sign(fact, fact.symbol.isEmpty ? 17 : 23).frame(minWidth: 28)
            VStack(alignment: .leading, spacing: 2) {
                if !fact.value.isEmpty { value(fact.value, 18) }
                Text(fact.title).font(.system(size: fact.value.isEmpty ? 14 : 11, weight: fact.value.isEmpty ? .semibold : .medium)).foregroundStyle(.white.opacity(fact.value.isEmpty ? 1 : 0.7)).lineLimit(1).minimumScaleFactor(0.7)
                if let part = fact.part { bar(part, fact.color) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.horizontal, 12)
    }
    private func upright(_ fact: Fact) -> some View {
        VStack(spacing: 7) {
            sign(fact, fact.symbol.isEmpty ? 16 : 24)
            Spacer(minLength: 0)
            if let part = fact.part {
                GeometryReader { geometry in
                    ZStack(alignment: .bottom) {
                        Capsule().fill(.white.opacity(0.2))
                        Capsule().fill(fact.color).frame(height: max(8, geometry.size.height * CGFloat(part)))
                    }
                }.frame(width: 8)
            }
            if !fact.value.isEmpty { value(fact.value, 18) }
            Text(fact.title).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
        }.padding(.horizontal, 6).padding(.vertical, 12)
    }
    private func card(_ fact: Fact) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            sign(fact, 34)
            Spacer(minLength: 0)
            if !fact.value.isEmpty { value(fact.value, 26) }
            Text(fact.title).font(.system(size: fact.value.isEmpty ? 18 : 13, weight: .semibold)).foregroundStyle(.white.opacity(fact.value.isEmpty ? 1 : 0.7)).lineLimit(fact.more.isEmpty ? 2 : 1)
            if !fact.more.isEmpty { Text(fact.more).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1).minimumScaleFactor(0.75) }
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
    @ViewBuilder private var game: some View {
        if let app = Self.game(widget, context) {
            switch widget.size {
            case .wide:
                HStack(spacing: 10) {
                    LiveBoardIconImage(app: app, dark: context.dark).frame(width: 44, height: 44).strataIcon(radius: 10, size: 44)
                    Text(names.name(app)).font(.system(size: 13, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "play.fill").font(.system(size: 13))
                }.padding(.horizontal, 10)
            case .upright:
                let key = liveBoardAppKey(app)
                let image = context.artwork?.image(for: key, kind: .tall) ?? LiveBoardIconStore.background(app, dark: context.dark)
                Color.clear.overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }.clipped()
                    .overlay(alignment: .bottom) { Image(systemName: "play.fill").font(.system(size: 13)).padding(8).shadow(radius: 3) }
            default: LiveBoardIconImage(app: app, dark: context.dark)
            }
        } else { square(Fact(symbol: kind.symbol)) }
    }
}
