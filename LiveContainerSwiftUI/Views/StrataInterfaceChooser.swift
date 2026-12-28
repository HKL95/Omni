import SwiftUI

/// Picks the interface for each way of holding the phone, from small pictures of them.
@MainActor struct StrataInterfaceChooser: View {
    let apps: [LCAppModel]
    let close: () -> Void
    @AppStorage("LiveBoardMode", store: LCUtils.appGroupUserDefault) private var mode = "ios"
    @AppStorage("StrataHiddenInterfaces", store: LCUtils.appGroupUserDefault) private var hiddenModes = ""
    @AppStorage(StrataInterfaceSplit.key, store: LCUtils.appGroupUserDefault) private var split = false
    @AppStorage(StrataInterfaceSplit.portraitKey, store: LCUtils.appGroupUserDefault) private var portrait = ""
    @AppStorage(StrataInterfaceSplit.landscapeKey, store: LCUtils.appGroupUserDefault) private var landscape = ""
    @AppStorage(StrataRotation.key, store: LCUtils.appGroupUserDefault) private var rotation = StrataRotation.automatic

    @AppStorage(StrataOwnInterfaces.key, store: LCUtils.appGroupUserDefault) private var savedOwn = ""
    private var upright: String { split && !portrait.isEmpty ? portrait : mode }
    /// nil when Omni stays upright.
    private var sideways: String? {
        if split { return landscape.isEmpty ? mode : landscape }
        return mode == "ios" || rotation == .portrait ? nil : mode
    }
    private func modes(_ wide: Bool) -> [LiveBoardMode] {
        let away = Set(hiddenModes.split(separator: ",").map(String.init))
        let current = wide ? sideways : upright
        // iOS Home is laid out for portrait only.
        return LiveBoardMode.allCases.filter { !(wide && $0 == .ios) && (!away.contains($0.rawValue) || $0.rawValue == current) }
    }
    private func choose(upright next: String, sideways other: String?) {
        portrait = next; mode = next
        guard let other else { split = false; rotation = next == "ios" ? .automatic : .portrait; return }
        landscape = other
        // Both can only appear if Omni may rotate.
        if rotation != .automatic { rotation = .automatic }
        split = next != other
    }
    private func chooseUpright(_ id: String) {
        // Coming from iOS Home alone, the new interface serves both ways, as before.
        let other = sideways ?? (rotation == .portrait || id == "ios" ? nil : id)
        choose(upright: id, sideways: other)
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    group("Portrait", symbol: "iphone") {
                        LazyVGrid(columns: columns(96), spacing: 18) {
                            ForEach(modes(false)) { item in tile(item, wide: false) }
                        }
                    }
                    group("Landscape", symbol: "iphone.landscape") {
                        LazyVGrid(columns: columns(150), spacing: 18) {
                            ForEach(modes(true)) { item in tile(item, wide: true) }
                            stay
                        }
                    }
                    group("Create your own", symbol: "wand.and.stars") {
                        LazyVGrid(columns: columns(150), spacing: 18) {
                            ForEach(StrataOwnDesign.templates, id: \.name) { template in create(template) }
                        }
                        if full { Text("You have \(StrataOwnInterfaces.most) designs. Remove one in My Interface first.").font(.footnote).foregroundStyle(.secondary) }
                    }
                }.padding(18).frame(maxWidth: 820).frame(maxWidth: .infinity)
            }
            .navigationTitle("Choose Interface").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    NavigationLink { StrataShownInterfaces() } label: { Text("Shown") }.accessibilityIdentifier("interface.shown")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
            }
        }.navigationViewStyle(.stack)
    }
    private var full: Bool { StrataOwnEditor.saved(savedOwn).designs.count >= StrataOwnInterfaces.most }
    /// A new design from a ready-made one, shown and ready to arrange.
    private func create(_ template: StrataOwnDesign) -> some View {
        Button {
            var all = StrataOwnEditor.saved(savedOwn)
            all.add(template); savedOwn = all.encoded
            choose(upright: LiveBoardMode.mine.rawValue, sideways: sideways == nil ? nil : LiveBoardMode.mine.rawValue)
            close()
            // Once this window is gone and the interface is on screen.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { NotificationCenter.default.post(name: .strataArrangeOwn, object: nil) }
        } label: { caption(template.name, chosen: false) { StrataOwnPicture(design: template, wide: true, apps: apps) } }
            .buttonStyle(.strataPlain).disabled(full).accessibilityLabel("Create from " + template.name).accessibilityIdentifier("interface.create." + template.name)
    }
    private func columns(_ least: CGFloat) -> [GridItem] { [GridItem(.adaptive(minimum: least), spacing: 14, alignment: .top)] }
    private func group<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol).font(.title3.weight(.semibold))
            content()
        }
    }
    private func tile(_ item: LiveBoardMode, wide: Bool) -> some View {
        let chosen = (wide ? sideways : upright) == item.rawValue
        return Button {
            if wide { choose(upright: upright, sideways: item.rawValue) } else { chooseUpright(item.rawValue) }
        } label: {
            caption(item.title, chosen: chosen) { StrataInterfacePicture(mode: item, wide: wide, apps: apps) }
        }
        .buttonStyle(.strataPlain)
        .accessibilityLabel(item.title + (wide ? ", landscape" : ", portrait")).accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("interface." + (wide ? "landscape." : "portrait.") + item.rawValue)
    }
    private var stay: some View {
        let chosen = sideways == nil
        return Button { choose(upright: upright, sideways: nil) } label: {
            caption("Stay in portrait", chosen: chosen) {
                ZStack {
                    Color(white: 0.13)
                    Image(systemName: "lock.rotation").font(.system(size: 26, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                }.aspectRatio(2.05, contentMode: .fit)
            }
        }.buttonStyle(.strataPlain).accessibilityAddTraits(chosen ? .isSelected : []).accessibilityIdentifier("interface.landscape.none")
    }
    private func caption<Picture: View>(_ title: String, chosen: Bool, @ViewBuilder picture: () -> Picture) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(spacing: 7) {
            picture().clipShape(shape).overlay(shape.strokeBorder(chosen ? Color.blue : Color.white.opacity(0.16), lineWidth: chosen ? 3 : 1))
            HStack(spacing: 4) {
                if chosen { Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue) }
                Text(title).lineLimit(1).minimumScaleFactor(0.7)
            }.font(.caption.weight(chosen ? .semibold : .regular))
        }.contentShape(Rectangle())
    }
}

/// A small drawing of an interface, made with the user's own icons.
struct StrataInterfacePicture: View {
    let mode: LiveBoardMode
    let wide: Bool
    let apps: [LCAppModel]
    var body: some View {
        Color.clear.aspectRatio(wide ? 2.05 : 0.5, contentMode: .fit).overlay {
            GeometryReader { geo in
                ZStack {
                    LinearGradient(colors: tones, startPoint: .topLeading, endPoint: .bottomTrailing)
                    drawing(geo.size)
                }.frame(width: geo.size.width, height: geo.size.height)
            }
        }.accessibilityHidden(true)
    }
    private var tones: [Color] {
        switch mode {
        case .ios: return [Color(red: 0.62, green: 0.16, blue: 0.13), Color(red: 0.10, green: 0.02, blue: 0.05)]
        case .cinematic: return [Color(red: 0.12, green: 0.30, blue: 0.55), Color(red: 0.02, green: 0.03, blue: 0.10)]
        case .bigPicture: return [Color(red: 0.20, green: 0.24, blue: 0.34), Color(red: 0.03, green: 0.04, blue: 0.07)]
        case .switchboard: return [Color(white: 0.27), Color(white: 0.16)]
        case .shelf: return [Color(red: 0.36, green: 0.16, blue: 0.52), Color(red: 0.07, green: 0.02, blue: 0.12)]
        case .arcade: return [Color(red: 0.08, green: 0.42, blue: 0.40), Color(red: 0.01, green: 0.09, blue: 0.11)]
        case .mine: return [Color(red: 0.30, green: 0.22, blue: 0.62), Color(red: 0.05, green: 0.04, blue: 0.14)]
        }
    }
    @MainActor @ViewBuilder private func drawing(_ size: CGSize) -> some View {
        switch mode {
        case .ios: home(size)
        case .cinematic: cinematic(size)
        case .bigPicture: bigPicture(size)
        case .switchboard: switchboard(size)
        case .shelf: grid(size, columns: wide ? 5 : 3, round: 0.12)
        case .arcade: grid(size, columns: wide ? 6 : 4, round: 0.26)
        case .mine: StrataOwnPicture(design: StrataOwnEditor.all.current, wide: wide, apps: apps)
        }
    }
    @ViewBuilder private func icon(_ index: Int, _ side: CGFloat, round: CGFloat = 0.23) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * round, style: .continuous)
        if apps.isEmpty { shape.fill(Color(hue: Double((index * 37) % 100) / 100, saturation: 0.5, brightness: 0.8)).frame(width: side, height: side) }
        else { LiveBoardIconImage(app: apps[index % apps.count], dark: false).frame(width: side, height: side).clipShape(shape) }
    }
    private func bar(_ width: CGFloat, _ height: CGFloat, _ strength: Double = 0.8) -> some View {
        Capsule().fill(.white.opacity(strength)).frame(width: width, height: height)
    }
    private func home(_ size: CGSize) -> some View {
        let side = size.width * 0.17, gap = size.width * 0.06
        return VStack(spacing: gap) {
            HStack(spacing: gap) {
                RoundedRectangle(cornerRadius: side * 0.3).fill(.white.opacity(0.22)).frame(width: side * 2 + gap, height: side * 2 + gap)
                VStack(spacing: gap) { HStack(spacing: gap) { icon(0, side); icon(1, side) }; HStack(spacing: gap) { icon(2, side); icon(3, side) } }
            }
            ForEach(1..<4, id: \.self) { row in HStack(spacing: gap) { ForEach(0..<4, id: \.self) { column in icon(row * 4 + column, side) } } }
            Spacer(minLength: 0)
            HStack(spacing: gap) { ForEach(0..<4, id: \.self) { icon($0, side) } }
                .padding(gap * 0.7).background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: side * 0.5))
        }.padding(.top, size.height * 0.09).padding(.bottom, size.height * 0.03)
    }
    private func cinematic(_ size: CGSize) -> some View {
        let unit = min(size.width, size.height), side = unit * 0.24
        return VStack(alignment: .leading, spacing: unit * 0.06) {
            HStack(spacing: side * 0.25) { icon(0, side * 1.3); ForEach(1..<7, id: \.self) { icon($0, side) } }.fixedSize()
            Spacer(minLength: 0)
            bar(unit * 0.6, unit * 0.08); bar(unit * 0.4, unit * 0.035, 0.45)
            bar(unit * 0.32, unit * 0.1, 0.95)
        }.padding(unit * 0.1).padding(.top, wide ? 0 : unit * 0.12).frame(width: size.width, height: size.height, alignment: .topLeading).clipped()
    }
    private func bigPicture(_ size: CGSize) -> some View {
        let unit = min(size.width, size.height), side = unit * 0.38
        return VStack(alignment: .leading, spacing: unit * 0.06) {
            Spacer(minLength: 0)
            bar(unit * 0.6, unit * 0.08); bar(unit * 0.36, unit * 0.035, 0.45)
            HStack(spacing: side * 0.14) { ForEach(0..<6, id: \.self) { icon($0, side, round: 0.1) } }.fixedSize()
        }.padding(unit * 0.1).frame(width: size.width, height: size.height, alignment: .bottomLeading).clipped()
    }
    private func switchboard(_ size: CGSize) -> some View {
        let unit = min(size.width, size.height), side = wide ? size.height * 0.44 : size.width * 0.6
        return VStack(spacing: unit * 0.12) {
            HStack(spacing: side * 0.08) { ForEach(0..<5, id: \.self) { icon($0, side, round: 0.05) } }.fixedSize()
                .padding(.leading, unit * 0.1).frame(width: size.width, alignment: .leading)
            HStack(spacing: unit * 0.06) { ForEach(0..<5, id: \.self) { _ in Circle().fill(.white.opacity(0.3)).frame(width: unit * 0.1, height: unit * 0.1) } }
        }.frame(width: size.width, height: size.height).clipped()
    }
    private func grid(_ size: CGSize, columns: Int, round: CGFloat) -> some View {
        let gap = size.width * 0.035, margin = size.width * 0.07
        let side = (size.width - margin * 2 - gap * CGFloat(columns - 1)) / CGFloat(columns)
        return VStack(alignment: .leading, spacing: gap) {
            bar(size.width * 0.3, gap * 1.4).padding(.bottom, gap)
            ForEach(0..<8, id: \.self) { row in
                HStack(spacing: gap) { ForEach(0..<columns, id: \.self) { column in icon(row * columns + column, side, round: round) } }
            }
        }.padding(margin).frame(width: size.width, height: size.height, alignment: .top).clipped()
    }
}

/// Which interfaces are offered in Choose Interface.
struct StrataShownInterfaces: View {
    @AppStorage("StrataHiddenInterfaces", store: LCUtils.appGroupUserDefault) private var hiddenModes = ""
    var body: some View {
        let hidden = Set(hiddenModes.split(separator: ",").map(String.init))
        Form {
            ForEach(LiveBoardMode.allCases) { item in
                let used = StrataInterfaceSplit.uses(item)
                Toggle(isOn: Binding(get: { !hidden.contains(item.rawValue) || used }, set: { shown in
                    var next = hidden
                    if shown { next.remove(item.rawValue) } else { next.insert(item.rawValue) }
                    hiddenModes = next.sorted().joined(separator: ",")
                })) { Label(item.title, systemImage: item.symbol) }.disabled(used)
            }
        }.navigationTitle("Shown interfaces").navigationBarTitleDisplayMode(.inline)
    }
}
