import SwiftUI

/// Every widget, each with its own sizes, layouts and backgrounds. Nothing here is ever used up:
/// a widget can be added as often as wanted and added again after it was removed.
struct StrataWidgetGallery: View {
    typealias Widget = LiveBoardHomeLayout.Widget
    let context: StrataWidgetContext
    let add: (Widget) -> Void
    let close: () -> Void
    private struct Group: Identifiable { let id: String; let kinds: [Widget.Kind]; var little = false }
    private let groups = [
        Group(id: "Icon Size", kinds: [.surprise, .saves, .playtime, .game, .battery, .refresh, .storage, .memory, .clock, .calendar, .tool, .search], little: true),
        Group(id: "Combined", kinds: [.status, .today, .hub]),
        Group(id: "Games", kinds: [.recent, .favorites, .game, .playtime, .search]),
        Group(id: "Pictures & Style", kinds: [.photo, .motion, .name, .note]),
        Group(id: "Omni", kinds: [.interface, .tool, .refresh, .memory, .storage]),
        Group(id: "iPhone", kinds: [.clock, .calendar, .battery])
    ]
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(group.id).font(.title3.weight(.bold))
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: group.little ? 4 : 2), spacing: 18) {
                                ForEach(group.kinds, id: \.self) { kind in if group.little { little(kind) } else { entry(kind) } }
                            }
                        }
                    }
                }.padding(18)
            }
            .navigationTitle("Add Widget").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { close() } } }
        }.navigationViewStyle(.stack)
    }
    private func entry(_ kind: Widget.Kind) -> some View {
        NavigationLink {
            StrataWidgetChooser(widget: Self.sample(kind, tools: context.tools), context: context, action: "Add Widget", done: add)
        } label: {
            VStack(spacing: 7) {
                LiveBoardHomeWidgetCard(widget: picture(kind), context: still).frame(height: 146).allowsHitTesting(false)
                Text(kind.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text(kind.detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("home.addWidget.\(kind.rawValue)")
    }
    private func little(_ kind: Widget.Kind) -> some View {
        var widget = Self.sample(kind, tools: context.tools)
        widget.size = .mini
        return NavigationLink {
            StrataWidgetChooser(widget: widget, context: context, action: "Add Widget", done: add)
        } label: {
            VStack(spacing: 6) {
                LiveBoardHomeWidgetCard(widget: widget, context: still).frame(width: 64, height: 64).allowsHitTesting(false)
                Text(kind.title).font(.system(size: 11)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("home.addWidget.little.\(kind.rawValue)")
    }
    /// The gallery's squares always show the small size.
    private func picture(_ kind: Widget.Kind) -> Widget { var value = Self.sample(kind, tools: context.tools); value.size = .small; return value }
    private var still: StrataWidgetContext { var value = context; value.active = false; return value }
    static func sample(_ kind: Widget.Kind, tools: [StrataToolsPage.Tool]) -> Widget {
        var widget = Widget(kind: kind)
        switch kind {
        case .status: widget.size = .medium; widget.appearance = .glass
        case .today: widget.appearance = .color; widget.tint = StrataLook.Palette.ocean.rawValue
        case .hub: widget.size = .medium
        case .surprise, .saves: widget.appearance = .glass
        case .name: widget.appearance = .live; widget.tint = StrataLook.Palette.violet.rawValue
        case .note: widget.appearance = .color; widget.tint = StrataLook.Palette.gold.rawValue
        case .interface, .search: widget.appearance = .glass
        case .tool: widget.option = tools.first { $0.id == "settings" }?.id ?? tools.first?.id; widget.appearance = .glass
        default: break
        }
        return widget
    }
}

/// Size, layout and look of one widget, with the real thing on top. Used to add one and to edit one.
struct StrataWidgetChooser: View {
    typealias Widget = LiveBoardHomeLayout.Widget
    @State var widget: Widget
    let context: StrataWidgetContext
    let action: String
    var change: (() -> Void)? = nil
    let done: (Widget) -> Void
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    private var ratio: CGFloat {
        switch widget.size { case .small, .large: return 1; case .medium: return 2.1; case .extraLarge: return 0.7; case .mini: return 1; case .wide: return 2.5; case .upright: return 0.42 }
    }
    private var width: CGFloat {
        switch widget.size { case .mini, .upright: return 64; case .wide, .small: return 160; default: return 320 }
    }
    var body: some View {
        Form {
            Section {
                LiveBoardHomeWidgetCard(widget: widget, context: context).aspectRatio(ratio, contentMode: .fit)
                    .frame(maxWidth: width, maxHeight: 300).frame(maxWidth: .infinity)
                    .allowsHitTesting(false).listRowBackground(Color.clear)
            }
            Section("Size") {
                Picker("Size", selection: $widget.size) { ForEach(widget.kind.sizes, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).accessibilityIdentifier("home.widget.size")
            }
            if widget.kind.designs.count > 1 && !widget.size.little {
                Section("Layout") {
                    Picker("Layout", selection: Binding(get: { widget.shownDesign }, set: { widget.design = $0 })) { ForEach(widget.kind.designs, id: \.self) { Text($0).tag($0) } }.pickerStyle(.segmented)
                }
            }
            choices
            Section("Background") {
                Picker("Background", selection: $widget.appearance) { ForEach(Widget.Appearance.allCases, id: \.self) { Text($0.title).tag($0) } }.accessibilityIdentifier("home.widget.background")
                if widget.appearance == .color || widget.appearance == .live {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) { ForEach(StrataLook.Palette.allCases.filter { $0 != .game }) { swatch($0) } }.padding(.vertical, 4)
                    }
                }
            }
            Section { Button(action) { done(widget) }.font(.headline).frame(maxWidth: .infinity).accessibilityIdentifier("home.widget.done") }
        }
        .navigationTitle(widget.kind.title).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(action == "Add Widget" ? "Add" : "Done") { done(widget) } } }
    }
    private var text: Binding<String> { Binding(get: { widget.option ?? "" }, set: { widget.option = $0.isEmpty ? nil : String($0.prefix(240)) }) }
    @ViewBuilder private var choices: some View {
        switch widget.kind {
        case .game:
            Section("Game") {
                Picker("Game", selection: Binding(get: { widget.option ?? "" }, set: { widget.option = $0.isEmpty ? nil : $0 })) {
                    Text("Last played").tag("")
                    ForEach(context.apps.keys.sorted { name($0) < name($1) }, id: \.self) { key in Text(name(key)).tag(key) }
                }
            }
        case .tool:
            Section("Tool") {
                Picker("Tool", selection: text) { ForEach(context.tools) { tool in Label(tool.title, systemImage: tool.symbol).tag(tool.id) } }
            }
        case .note:
            Section("Text") { TextField("Your note", text: text) }
        case .photo, .motion:
            if let change { Section { Button("Change Picture", systemImage: "photo") { change() } } }
            if widget.shownDesign == "Caption" { Section("Caption") { TextField("Caption", text: text) } }
        default: EmptyView()
        }
    }
    private func name(_ key: String) -> String { context.apps[key].map { names.name($0) } ?? key }
    private func swatch(_ palette: StrataLook.Palette) -> some View {
        let colors = palette.colors.map { Color(red: Double($0.x), green: Double($0.y), blue: Double($0.z)) }
        let chosen = (widget.tint ?? StrataLook.Palette.midnight.rawValue) == palette.rawValue
        return Button { widget.tint = palette.rawValue } label: {
            Circle().fill(LinearGradient(colors: [colors[2], colors[1], colors[0]], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 34, height: 34).overlay(Circle().strokeBorder(.white, lineWidth: chosen ? 2.5 : 0))
        }.buttonStyle(.plain).accessibilityLabel(palette.title).accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// Puts apps, games and Settings back on the Home Screen, or takes them off.
struct StrataHomeAppsSheet: View {
    let apps: [LCAppModel]
    let dark: Bool
    let shown: (LCAppModel) -> Bool
    let set: (LCAppModel, Bool) -> Void
    let addAll: () -> Void
    let close: () -> Void
    @ObservedObject private var names = LiveBoardAppCustomization.shared
    @State private var query = ""
    private func matching(_ onHome: Bool) -> [LCAppModel] {
        apps.filter { shown($0) == onHome && (query.isEmpty || names.name($0).localizedCaseInsensitiveContains(query)) }
    }
    var body: some View {
        NavigationView {
            List {
                let away = matching(false)
                Section("Not on the Home Screen") {
                    if away.isEmpty { Text("Everything is on the Home Screen.").foregroundStyle(.secondary) }
                    ForEach(away, id: \.self) { app in row(app, onHome: false) }
                    if away.count > 1 && query.isEmpty { Button("Add all", systemImage: "plus") { addAll() } }
                }
                Section("On the Home Screen") { ForEach(matching(true), id: \.self) { app in row(app, onHome: true) } }
            }
            .searchable(text: $query, prompt: "Search apps")
            .navigationTitle("Add Apps").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { close() } } }
        }.navigationViewStyle(.stack)
    }
    private func row(_ app: LCAppModel, onHome: Bool) -> some View {
        Button { withAnimation { set(app, !onHome) } } label: {
            HStack(spacing: 12) {
                LiveBoardIconImage(app: app, dark: dark).frame(width: 40, height: 40).strataIcon(radius: 9, size: 40)
                Text(names.name(app)).foregroundStyle(.primary).lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: onHome ? "minus.circle.fill" : "plus.circle.fill").font(.title3).foregroundStyle(onHome ? Color.red : Color.green)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel((onHome ? "Remove " : "Add ") + names.name(app))
    }
}
