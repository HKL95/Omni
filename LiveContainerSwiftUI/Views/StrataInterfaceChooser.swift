import SwiftUI

/// Picks the interface for each way of holding the phone, from small pictures of them.
@MainActor struct StrataInterfaceChooser: View {
    let apps: [LCAppModel]
    let close: () -> Void
    // Read here so that the marks follow a change.
    @AppStorage("LiveBoardMode", store: LCUtils.appGroupUserDefault) private var mode = "ios"
    @AppStorage("StrataHiddenInterfaces", store: LCUtils.appGroupUserDefault) private var hiddenModes = ""
    @AppStorage(StrataInterfaceSplit.key, store: LCUtils.appGroupUserDefault) private var split = false
    @AppStorage(StrataInterfaceSplit.portraitKey, store: LCUtils.appGroupUserDefault) private var portrait = ""
    @AppStorage(StrataInterfaceSplit.landscapeKey, store: LCUtils.appGroupUserDefault) private var landscape = ""
    @AppStorage(StrataRotation.key, store: LCUtils.appGroupUserDefault) private var rotation = StrataRotation.automatic
    @AppStorage(StrataOwnInterfaces.key, store: LCUtils.appGroupUserDefault) private var savedOwn = ""
    @AppStorage(StrataInterfaceOrder.key, store: LCUtils.appGroupUserDefault) private var order = ""
    @State private var editing: StrataOwnDesign?
    @State private var removing: StrataOwnDesign?
    @State private var renaming: StrataOwnDesign?
    @State private var name = ""
    @State private var sharing: StrataSharedFile?
    private var upright: String { split && !portrait.isEmpty ? portrait : mode }
    /// nil when Omni stays upright.
    private var sideways: String? {
        if split { return landscape.isEmpty ? mode : landscape }
        return mode == "ios" || rotation == .portrait ? nil : mode
    }
    private var own: StrataOwnInterfaces { StrataOwnEditor.saved(savedOwn) }
    private func modes(_ wide: Bool) -> [LiveBoardMode] {
        let away = Set(hiddenModes.split(separator: ",").map(String.init))
        let current = wide ? sideways : upright
        // iOS Home is laid out for portrait only.
        return LiveBoardMode.allCases.filter { !(wide && $0 == .ios) && $0 != .mine && (!away.contains($0.rawValue) || $0.rawValue == current) }
    }
    private func chooseUpright(_ id: String) {
        // Coming from iOS Home alone, the new interface serves both ways, as before.
        let other = sideways ?? (rotation == .portrait || id == "ios" ? nil : id)
        StrataInterfaceSplit.choose(upright: id, sideways: other)
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    group("Portrait", symbol: "iphone") {
                        StrataLoopRow(cells: cells(false), rows: 1, width: 104, height: 236, start: startIndex(false))
                    }
                    group("Landscape", symbol: "iphone.landscape") {
                        StrataLoopRow(cells: [cell("stay") { stay }] + cells(true), rows: 2, width: 164, height: 106, start: startIndex(true))
                    }
                    group("Create your own", symbol: "wand.and.stars") {
                        StrataLoopRow(cells: StrataOwnDesign.templates.map { template in cell(template.name) { create(template) } }, rows: 1, width: 164, height: 106, start: 0)
                        if own.full { Text("You have \(StrataOwnInterfaces.most). Remove one in Settings › Interface first.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 18) }
                    }
                }.padding(.vertical, 18)
            }
            .navigationTitle("Choose Interface").navigationBarTitleDisplayMode(.inline)
            .modifier(StrataOwnEditing(design: $editing, apps: apps))
            .modifier(StrataOwnRemoval(design: $removing))
            .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $name)
                Button("Save") { rename() }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
            .sheet(item: $sharing) { file in ActivityViewController(activityItems: [file.url]) }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    NavigationLink { StrataShownInterfaces(apps: apps) } label: { Text("Arrange") }.accessibilityIdentifier("interface.shown")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
            }
        }.navigationViewStyle(.stack)
    }
    /// A new design from a ready-made one. The interfaces in use stay until the person says where to use it.
    private func create(_ template: StrataOwnDesign) -> some View {
        Button { editing = own.fresh(template) } label: { caption(template.name, chosen: false) { StrataOwnPicture(design: template, wide: true, apps: apps) } }
            .buttonStyle(.strataPlain).disabled(own.full).accessibilityLabel(("Create from " + template.name).ui).accessibilityIdentifier("interface.create." + template.name)
    }
    private func ownTile(_ design: StrataOwnDesign, wide: Bool) -> some View {
        let chosen = (wide ? sideways : upright) == LiveBoardMode.mine.rawValue && own.current(wide).id == design.id
        return Button { StrataInterfaceSplit.use(design.id, portrait: !wide, landscape: wide) } label: {
            caption(design.name, chosen: chosen) { StrataOwnPicture(design: design, wide: wide, apps: apps) }
        }
        .buttonStyle(.strataPlain)
        .accessibilityLabel(design.name + (wide ? ", landscape" : ", portrait")).accessibilityAddTraits(chosen ? .isSelected : [])
    }
    private func cell<Content: View>(_ id: String, @ViewBuilder content: () -> Content) -> StrataLoopCell { StrataLoopCell(id: id, view: AnyView(content())) }
    // MARK: Order
    /// Every id there is, in the usual order.
    static func everything(_ own: [StrataOwnDesign]) -> [String] {
        LiveBoardMode.allCases.filter { $0 != .mine }.map(\.rawValue) + own.map { StrataInterfaceOrder.own($0.id) }
    }
    private func shown(_ wide: Bool) -> [String] {
        StrataInterfaceOrder.sorted(modes(wide).map(\.rawValue) + own.designs.map { StrataInterfaceOrder.own($0.id) }, saved: order)
    }
    private func cells(_ wide: Bool) -> [StrataLoopCell] {
        let designs = own.designs
        return shown(wide).compactMap { id in
            if let mode = LiveBoardMode(rawValue: id) { return cell(id) { tile(mode, wide: wide).contextMenu { sorting(id, wide); hiding(mode) } } }
            guard let design = designs.first(where: { StrataInterfaceOrder.own($0.id) == id }) else { return nil }
            return cell(id) { ownTile(design, wide: wide).contextMenu { menu(design); sorting(id, wide); removal(design) } }
        }
    }
    /// The row opens on the interface in use.
    private func startIndex(_ wide: Bool) -> Int {
        guard let chosen = wide ? sideways : upright else { return 0 }
        let id = chosen == LiveBoardMode.mine.rawValue ? StrataInterfaceOrder.own(own.current(wide).id) : chosen
        return (wide ? 1 : 0) + (shown(wide).firstIndex(of: id) ?? 0)
    }

    // MARK: Held down
    @ViewBuilder private func menu(_ design: StrataOwnDesign) -> some View {
        Button("Edit", systemImage: "pencil") { editing = design }
        Button("Rename", systemImage: "character.cursor.ibeam") { name = design.name; renaming = design }
        Button("Duplicate", systemImage: "plus.square.on.square") { var all = own; all.save(all.fresh(design)); StrataOwnEditor.all = all }.disabled(own.full)
        Button("Share", systemImage: "square.and.arrow.up") { sharing = StrataOwnFile.write(design).map { StrataSharedFile(url: $0) } }
    }
    @ViewBuilder private func sorting(_ id: String, _ wide: Bool) -> some View {
        let list = shown(wide)
        Section {
            Button("Move Earlier", systemImage: "arrow.left") { move(id, -1, list) }.disabled(list.first == id)
            Button("Move Later", systemImage: "arrow.right") { move(id, 1, list) }.disabled(list.last == id)
        }
    }
    private func move(_ id: String, _ step: Int, _ list: [String]) {
        guard let next = StrataInterfaceOrder.moved(id, by: step, shown: list, all: Self.everything(own.designs), saved: order) else { return }
        withAnimation(.easeOut(duration: 0.2)) { order = next }
    }
    private func hiding(_ mode: LiveBoardMode) -> some View {
        Button("Hide", systemImage: "eye.slash") {
            let hidden = Set(hiddenModes.split(separator: ",").map(String.init)).union([mode.rawValue])
            hiddenModes = hidden.sorted().joined(separator: ",")
        }.disabled(StrataInterfaceSplit.uses(mode))
    }
    private func removal(_ design: StrataOwnDesign) -> some View {
        Button("Remove", systemImage: "trash", role: .destructive) { removing = design }
    }
    private func rename() {
        let next = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        guard var design = renaming, !next.isEmpty else { return }
        design.name = next
        var all = own; all.save(design); StrataOwnEditor.all = all
        renaming = nil
    }
    private func group<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol).font(.title3.weight(.semibold)).padding(.horizontal, 18)
            content()
        }
    }
    private func tile(_ item: LiveBoardMode, wide: Bool) -> some View {
        let chosen = (wide ? sideways : upright) == item.rawValue
        return Button {
            if wide { StrataInterfaceSplit.choose(upright: upright, sideways: item.rawValue) } else { chooseUpright(item.rawValue) }
        } label: {
            caption(item.title, chosen: chosen) { StrataInterfacePicture(mode: item, wide: wide, apps: apps) }
        }
        .buttonStyle(.strataPlain)
        .accessibilityLabel((item.title + (wide ? ", landscape" : ", portrait")).ui).accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("interface." + (wide ? "landscape." : "portrait.") + item.rawValue)
    }
    private var stay: some View {
        let chosen = sideways == nil
        return Button { StrataInterfaceSplit.choose(upright: upright, sideways: nil) } label: {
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

struct StrataSharedFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct StrataLoopCell: Identifiable {
    let id: String
    let view: AnyView
}

/// Tiles to swipe sideways. After the last one comes the first again, unless they all fit.
struct StrataLoopRow: View {
    let cells: [StrataLoopCell]
    let rows: Int
    let width: CGFloat
    let height: CGFloat
    let start: Int
    private let gap: CGFloat = 14
    private var total: CGFloat { height * CGFloat(rows) + gap * CGFloat(rows - 1) + 8 }
    var body: some View {
        GeometryReader { geo in
            let columns = (cells.count + rows - 1) / rows
            if CGFloat(columns) * (width + gap) - gap <= geo.size.width - 36 {
                HStack(alignment: .top, spacing: gap) { ForEach(0..<columns, id: \.self) { column($0, loops: false) } }.padding(.horizontal, 18).padding(.vertical, 4)
            } else { loop }
        }.frame(height: total)
    }
    private var loop: some View {
        // Far more than anyone swipes; only the ones on screen exist.
        let count = max(1, cells.count), middle = 200 / count * count
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: gap) { ForEach(0..<(middle * 2), id: \.self) { column($0, loops: true).id($0) } }
                    .padding(.horizontal, 18).padding(.vertical, 4)
            }.onAppear { proxy.scrollTo(middle + start / rows, anchor: .center) }
        }
    }
    private func column(_ index: Int, loops: Bool) -> some View {
        VStack(spacing: gap) {
            ForEach(0..<rows, id: \.self) { row in
                let place = index * rows + row
                if loops || place < cells.count { cells[place % cells.count].view.frame(width: width, height: height, alignment: .top) }
            }
        }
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
        case .coverFlow: return [Color(white: 0.16), Color(white: 0.02)]
        case .wheel: return [Color(red: 0.55, green: 0.30, blue: 0.08), Color(red: 0.08, green: 0.04, blue: 0.02)]
        case .theater: return [Color(red: 0.45, green: 0.08, blue: 0.14), Color(red: 0.07, green: 0.01, blue: 0.03)]
        case .orbit: return [Color(red: 0.10, green: 0.14, blue: 0.40), Color(red: 0.01, green: 0.01, blue: 0.06)]
        case .deck: return [Color(red: 0.05, green: 0.36, blue: 0.22), Color(red: 0.01, green: 0.10, blue: 0.07)]
        case .bookshelf: return [Color(red: 0.36, green: 0.22, blue: 0.12), Color(red: 0.08, green: 0.04, blue: 0.02)]
        case .cartridge: return [Color(red: 0.30, green: 0.30, blue: 0.36), Color(red: 0.06, green: 0.06, blue: 0.09)]
        case .journey: return [Color(red: 0.06, green: 0.30, blue: 0.42), Color(red: 0.02, green: 0.06, blue: 0.10)]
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
        case .coverFlow: coverFlow(size)
        case .wheel: wheel(size)
        case .theater: theater(size)
        case .orbit: orbit(size)
        case .deck: deck(size)
        case .bookshelf: bookshelf(size)
        case .cartridge: cartridge(size)
        case .journey: journey(size)
        case .mine: StrataOwnPicture(design: StrataOwnEditor.all.current(wide), wide: wide, apps: apps)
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
    private func orbit(_ size: CGSize) -> some View {
        let big = min(size.width, size.height) * 0.38, small = big * 0.45, centre = CGPoint(x: size.width / 2, y: size.height / 2)
        return ZStack {
            Ellipse().strokeBorder(.white.opacity(0.18), lineWidth: 1).frame(width: size.width * 0.82, height: size.height * 0.62).position(centre)
            ForEach(1..<7, id: \.self) { index in
                let angle = Double(index) / 6 * 2 * Double.pi
                icon(index, small, round: 0.5).position(x: centre.x + size.width * 0.41 * CGFloat(cos(angle)), y: centre.y + size.height * 0.31 * CGFloat(sin(angle)))
            }
            icon(0, big).position(centre)
        }
    }
    private func deck(_ size: CGSize) -> some View {
        let side = min(size.width, size.height) * 0.5
        return ZStack {
            ForEach((0..<4).reversed(), id: \.self) { depth in
                icon(depth, side, round: 0.1).scaleEffect(1 - CGFloat(depth) * 0.08).rotationEffect(.degrees(Double(depth) * 4)).offset(x: CGFloat(depth) * side * 0.18, y: -CGFloat(depth) * side * 0.08)
            }
        }.frame(width: size.width, height: size.height)
    }
    private func bookshelf(_ size: CGSize) -> some View {
        VStack(spacing: size.height * 0.06) {
            ForEach(0..<3, id: \.self) { row in
                VStack(spacing: 2) {
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(0..<9, id: \.self) { column in
                            RoundedRectangle(cornerRadius: 2).fill(Color(hue: Double((row * 9 + column) * 41 % 100) / 100, saturation: 0.55, brightness: 0.75))
                                .frame(width: size.width * 0.07, height: size.height * (0.18 + Double((column * 7 + row) % 3) * 0.025))
                        }
                    }
                    Rectangle().fill(Color(red: 0.55, green: 0.36, blue: 0.2)).frame(width: size.width * 0.84, height: size.height * 0.02)
                }
            }
        }.frame(width: size.width, height: size.height)
    }
    private func cartridge(_ size: CGSize) -> some View {
        let side = min(size.width, size.height) * 0.22
        return VStack(spacing: size.height * 0.08) {
            HStack(spacing: side * 0.2) {
                ForEach(1..<5, id: \.self) { index in
                    icon(index, side, round: 0.06).padding(side * 0.08).background(Color(white: 0.4), in: RoundedRectangle(cornerRadius: side * 0.12))
                }
            }
            VStack(spacing: 0) {
                icon(0, side * 1.6, round: 0.06).padding(side * 0.1).background(Color(white: 0.5), in: RoundedRectangle(cornerRadius: side * 0.15))
                RoundedRectangle(cornerRadius: side * 0.2).fill(Color(white: 0.16)).frame(width: side * 2.8, height: side * 0.6)
                    .overlay(alignment: .trailing) { Circle().fill(.green).frame(width: side * 0.14).padding(.trailing, side * 0.25) }
            }
        }.frame(width: size.width, height: size.height)
    }
    private func journey(_ size: CGSize) -> some View {
        let side = min(size.width, size.height) * 0.16
        return VStack(alignment: .leading, spacing: side * 0.5) {
            ForEach(0..<4, id: \.self) { row in
                HStack(spacing: side * 0.5) {
                    Circle().fill(row == 0 ? Color.yellow : .white.opacity(0.7)).frame(width: side * 0.3, height: side * 0.3)
                    icon(row, side)
                    bar(size.width * (0.36 - Double(row) * 0.04), side * 0.18, 0.7)
                }
            }
        }
        .padding(side).frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(alignment: .leading) { Rectangle().fill(.white.opacity(0.25)).frame(width: 1.5).padding(.leading, side * 1.14).padding(.vertical, side) }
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
    private func coverFlow(_ size: CGSize) -> some View {
        let side = min(size.width, size.height) * 0.44
        return VStack(spacing: side * 0.2) {
            ZStack {
                ForEach([-2, 2, -1, 1, 0], id: \.self) { place in
                    icon(place + 2, side, round: 0.08)
                        .rotation3DEffect(.degrees(place == 0 ? 0 : place < 0 ? 55 : -55), axis: (x: 0, y: 1, z: 0))
                        .scaleEffect(place == 0 ? 1.15 : 0.9)
                        .offset(x: CGFloat(place) * side * 0.6)
                }
            }
            bar(side * 1.2, side * 0.1)
        }.frame(width: size.width, height: size.height).clipped()
    }
    private func wheel(_ size: CGSize) -> some View {
        let unit = min(size.width, size.height), side = unit * 0.22
        return ZStack {
            ForEach(-2..<3, id: \.self) { place in
                icon(place + 2, place == 0 ? side * 1.25 : side)
                    .position(x: side * 1.4 - CGFloat(abs(place)) * side * 0.3, y: size.height / 2 + CGFloat(place) * side * 1.2)
            }
            VStack(alignment: .leading, spacing: unit * 0.05) { bar(unit * 0.5, unit * 0.08); bar(unit * 0.3, unit * 0.035, 0.45) }
                .position(x: size.width * 0.66, y: size.height / 2)
        }.frame(width: size.width, height: size.height).clipped()
    }
    private func theater(_ size: CGSize) -> some View {
        let unit = min(size.width, size.height), side = unit * 0.26
        return VStack(alignment: .leading, spacing: side * 0.2) {
            bar(unit * 0.5, unit * 0.08).padding(.bottom, side * 0.2)
            ForEach(0..<3, id: \.self) { row in
                bar(unit * 0.2, unit * 0.03, 0.6)
                HStack(spacing: side * 0.14) { ForEach(0..<6, id: \.self) { icon(row * 6 + $0, side, round: 0.08) } }.fixedSize()
            }
        }.padding(unit * 0.1).frame(width: size.width, height: size.height, alignment: .topLeading).clipped()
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

/// Which interfaces Choose Interface offers, and in what order.
struct StrataShownInterfaces: View {
    let apps: [LCAppModel]
    @AppStorage("StrataHiddenInterfaces", store: LCUtils.appGroupUserDefault) private var hiddenModes = ""
    @AppStorage(StrataInterfaceOrder.key, store: LCUtils.appGroupUserDefault) private var order = ""
    @AppStorage(StrataOwnInterfaces.key, store: LCUtils.appGroupUserDefault) private var savedOwn = ""
    @State private var removing: StrataOwnDesign?
    private var own: [StrataOwnDesign] { StrataOwnEditor.saved(savedOwn).designs }
    private var ids: [String] { StrataInterfaceOrder.sorted(StrataInterfaceChooser.everything(own), saved: order) }
    var body: some View {
        List {
            Section {
                ForEach(ids, id: \.self) { id in row(id).deleteDisabled(!id.hasPrefix("own:")) }
                    .onMove { from, to in var next = ids; next.move(fromOffsets: from, toOffset: to); order = next.joined(separator: ",") }
                    .onDelete { places in
                        let list = ids
                        guard let id = places.first.map({ list[$0] }) else { return }
                        removing = own.first { StrataInterfaceOrder.own($0.id) == id }
                    }
            } footer: { Text("Drag to sort.") }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Arrange").navigationBarTitleDisplayMode(.inline)
        .modifier(StrataOwnRemoval(design: $removing))
    }
    @ViewBuilder private func row(_ id: String) -> some View {
        if let mode = LiveBoardMode(rawValue: id) {
            let hidden = Set(hiddenModes.split(separator: ",").map(String.init)), used = StrataInterfaceSplit.uses(mode)
            Toggle(isOn: Binding(get: { !hidden.contains(id) || used }, set: { shown in
                hiddenModes = (shown ? hidden.subtracting([id]) : hidden.union([id])).sorted().joined(separator: ",")
            })) { Label(mode.title, systemImage: mode.symbol) }.disabled(used)
        } else if let design = own.first(where: { StrataInterfaceOrder.own($0.id) == id }) {
            HStack(spacing: 12) {
                StrataOwnPicture(design: design, wide: true, apps: apps).frame(width: 64).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(verbatim: design.name).lineLimit(1)
            }
        }
    }
}

/// Asks before one of the user's own interfaces goes.
struct StrataOwnRemoval: ViewModifier {
    @Binding var design: StrataOwnDesign?
    func body(content: Content) -> some View {
        content.alert("Remove this interface?", isPresented: Binding(get: { design != nil }, set: { if !$0 { design = nil } }), presenting: design) { item in
            Button("Remove", role: .destructive) { var all = StrataOwnEditor.all; all.remove(item.id); StrataOwnEditor.all = all; design = nil }
            Button("Cancel", role: .cancel) { design = nil }
        } message: { item in
            Text(StrataInterfaceSplit.shows(item.id) ? "“\(item.name)” is in use. Another of yours takes its place, or Showcase." : "“\(item.name)” can’t be brought back.")
        }
    }
}
