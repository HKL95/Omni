import SwiftUI

/// Editing a design on a picture of the screen. Nothing changes until it is saved.
@MainActor final class StrataOwnEditor: ObservableObject {
    typealias Block = StrataOwnDesign.Block
    @Published private(set) var active = false
    @Published private(set) var draft: StrataOwnDesign?
    @Published var selected: String?
    @Published private(set) var lineX: Double?
    @Published private(set) var lineY: Double?
    @Published private(set) var history: [StrataOwnDesign] = []
    /// The side being edited, whichever way the phone is held.
    @Published var wide = false { didSet { if wide != oldValue { selected = nil; clearLines() } } }
    @Published var asksToDiscard = false
    /// Told whether the design was saved.
    var ended: ((Bool) -> Void)?
    private var original: StrataOwnDesign?
    private var origin: Block?

    private static var text: String?
    private static var value = StrataOwnInterfaces()
    /// Read many times per redraw, decoded only when it changed.
    static func saved(_ next: String) -> StrataOwnInterfaces {
        if next != text { value = StrataOwnInterfaces.decode(next); text = next }
        return value
    }
    static var all: StrataOwnInterfaces {
        get { saved(LCUtils.appGroupUserDefault.string(forKey: StrataOwnInterfaces.key) ?? "") }
        set { LCUtils.appGroupUserDefault.set(newValue.encoded, forKey: StrataOwnInterfaces.key) }
    }
    var design: StrataOwnDesign { draft ?? .first }
    var block: Block? { selected.flatMap { id in design.blocks(wide).first { $0.id == id } } }
    var changed: Bool { draft != original }

    func start(_ design: StrataOwnDesign, wide: Bool) {
        draft = design; original = design; history = []; selected = nil; self.wide = wide; active = true
    }
    func save() {
        guard active, let draft else { return }
        var all = Self.all
        let kept = all.save(draft)
        if kept { Self.all = all }
        close(kept)
    }
    func cancel() { if changed { asksToDiscard = true } else { close(false) } }
    func discard() { close(false) }
    private func close(_ saved: Bool) {
        // Over another window the picture stays until that window is gone.
        if let ended { ended(saved); return }
        active = false; draft = nil; original = nil; history = []; selected = nil; clearLines()
    }
    /// One change that can be undone.
    func change(_ edit: (inout StrataOwnDesign) -> Void) {
        var next = design
        let before = next
        edit(&next)
        guard next != before else { return }
        remember(before); draft = next
    }
    private func remember(_ design: StrataOwnDesign) { history = Array((history + [design]).suffix(40)) }
    func undo() {
        guard let last = history.popLast() else { return }
        draft = last
        if block == nil { selected = nil }
    }
    func edit(_ change: (inout Block) -> Void) {
        guard var next = block else { return }
        change(&next)
        self.change { $0.replace(next, wide) }
    }
    func add(_ kind: StrataOwnDesign.Kind) { var id: String?; change { id = $0.add(kind, wide) }; selected = id }
    func duplicate() {
        guard let block else { return }
        var copy = block; copy.id = UUID().uuidString; copy.x += 0.04; copy.y += 0.04; copy.clamp()
        change { $0.set($0.blocks(wide) + [copy], wide) }
        selected = copy.id
    }
    func remove() { guard let selected else { return }; change { $0.remove(selected, wide) }; if block == nil { self.selected = nil } }

    // MARK: Fingers
    func drag(_ id: String, by translation: CGSize, in size: CGSize, resizing: Bool) {
        if origin?.id != id { selected = id; origin = block; if let draft { remember(draft) } }
        guard let origin, size.width > 0, size.height > 0 else { return }
        var next = origin
        let x = Double(translation.width / size.width), y = Double(translation.height / size.height)
        // A tap is not a move.
        guard abs(translation.width) + abs(translation.height) > 4 || draft != history.last else { return }
        if resizing { next.width = min(1 - origin.x, origin.width + x); next.height = min(1 - origin.y, origin.height + y) } else { next.x += x; next.y += y }
        next.clamp()
        let others = design.blocks(wide).filter { $0.id != id && $0.kind != .panel }
        let pulled = StrataOwnDesign.snap(next, to: others, resizing: resizing, reach: (x: Double(8 / size.width), y: Double(8 / size.height)))
        if (pulled.x != nil && pulled.x != lineX) || (pulled.y != nil && pulled.y != lineY) { UISelectionFeedbackGenerator().selectionChanged() }
        if lineX != pulled.x { lineX = pulled.x }
        if lineY != pulled.y { lineY = pulled.y }
        draft?.replace(pulled.block, wide)
    }
    func endDrag() {
        // Only a touch: nothing to undo.
        if let last = history.last, last == draft { history.removeLast() }
        origin = nil; clearLines()
    }
    private func clearLines() { lineX = nil; lineY = nil }

    // MARK: Controller: D-pad moves, shoulders resize, the main button goes to the next part, Menu saves.
    func handle(_ command: LiveBoardControllerInput.Command) {
        if asksToDiscard { if command == .confirm { asksToDiscard = false; discard() } else if command == .back { asksToDiscard = false }; return }
        let step = 0.02
        switch command {
        case .left: edit { $0.x -= step }
        case .right: edit { $0.x += step }
        case .up: edit { $0.y -= step }
        case .down: edit { $0.y += step }
        case .previousSection: edit { $0.width -= step; $0.height -= step }
        case .nextSection: edit { $0.width += step; $0.height += step }
        case .confirm:
            let list = design.blocks(wide)
            guard !list.isEmpty else { return }
            let index = selected.flatMap { id in list.firstIndex { $0.id == id } } ?? -1
            selected = list[(index + 1) % list.count].id
        case .details: wide.toggle()
        case .menu: save()
        case .favorite: undo()
        case .back: cancel()
        }
    }
}

/// Where the picture of the screen goes while editing, so that the tools never cover it.
struct StrataOwnFit {
    var canvas: CGSize
    var scale: CGFloat = 1
    var center: CGPoint
    static let bar: CGFloat = 52
    static func panel(_ size: CGSize) -> CGSize { size.width > size.height ? CGSize(width: min(270, size.width * 0.34), height: 0) : CGSize(width: 0, height: min(250, size.height * 0.33)) }
    init(_ geo: GeometryProxy, editing: Bool, wide: Bool) {
        let size = geo.size, edges = geo.safeAreaInsets
        canvas = size; center = CGPoint(x: size.width / 2, y: size.height / 2)
        guard editing else { return }
        if wide != (size.width > size.height) {
            // The other way of holding this phone: its margins move to the sides, or to the top and bottom.
            let across = size.width + edges.leading + edges.trailing, down = size.height + edges.top + edges.bottom
            let long = max(across, down), short = min(across, down)
            canvas = wide ? CGSize(width: long - 118, height: short - 21) : CGSize(width: short, height: long - 93)
        }
        let panel = Self.panel(size)
        let room = CGRect(x: 10, y: Self.bar + 4, width: size.width - 20 - panel.width, height: size.height - Self.bar - 12 - panel.height)
        scale = max(0.1, min(room.width / canvas.width, room.height / canvas.height))
        center = CGPoint(x: room.midX, y: room.midY)
    }
}

/// The frame around a part while editing, with a corner to resize it.
struct StrataOwnHandle: View {
    let block: StrataOwnDesign.Block
    let canvas: CGSize
    let scale: CGFloat
    @ObservedObject var editor: StrataOwnEditor
    static let space = "strata.own"
    var body: some View {
        let chosen = editor.selected == block.id
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        shape.fill(Color.white.opacity(chosen ? 0.14 : 0.01))
            .overlay(shape.strokeBorder(chosen ? Color.blue : Color.white.opacity(0.35), style: StrokeStyle(lineWidth: (chosen ? 2.5 : 1) / scale, dash: chosen ? [] : [5, 5])))
            .contentShape(Rectangle())
            .gesture(drag(resizing: false))
            .overlay(alignment: .bottomTrailing) {
                if chosen {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 13 / scale, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 30 / scale, height: 30 / scale).background(Circle().fill(.blue)).padding(8 / scale).contentShape(Rectangle())
                        .gesture(drag(resizing: true)).offset(x: 16 / scale, y: 16 / scale).accessibilityLabel(("Resize " + block.kind.title).ui)
                }
            }
            .accessibilityElement(children: .contain).accessibilityLabel(block.kind.title.ui)
    }
    private func drag(resizing: Bool) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { value in editor.drag(block.id, by: value.translation, in: canvas, resizing: resizing) }
            .onEnded { _ in editor.endDrag() }
    }
}

/// The lines a part lines up with.
struct StrataOwnLines: View {
    @ObservedObject var editor: StrataOwnEditor
    let size: CGSize
    let scale: CGFloat
    var body: some View {
        ZStack {
            if let x = editor.lineX { Rectangle().fill(Color.yellow).frame(width: 1 / scale, height: size.height).position(x: size.width * x, y: size.height / 2) }
            if let y = editor.lineY { Rectangle().fill(Color.yellow).frame(width: size.width, height: 1 / scale).position(x: size.width / 2, y: size.height * y) }
        }.allowsHitTesting(false)
    }
}

/// Everything around the picture: Cancel and Save on top, and what can be done with the chosen part beside or below it.
struct StrataOwnTools: View {
    @ObservedObject var editor: StrataOwnEditor
    let size: CGSize
    @State private var typing = false
    @State private var words = ""
    var body: some View {
        let panel = StrataOwnFit.panel(size)
        VStack(spacing: 4) {
            bar
            if size.width > size.height {
                HStack(spacing: 0) { Spacer(minLength: 0); tools.frame(width: panel.width) }.frame(maxHeight: .infinity)
            } else {
                Spacer(minLength: 0)
                tools.frame(height: panel.height)
            }
        }
        .buttonStyle(.plain).foregroundStyle(.white)
        .alert("Discard your changes?", isPresented: $editor.asksToDiscard) {
            Button("Discard", role: .destructive) { editor.discard() }
            Button("Keep editing", role: .cancel) {}
        }
        .alert("Text", isPresented: $typing) {
            TextField("Text", text: $words)
            Button("OK") { editor.edit { $0.text = String(words.prefix(60)) } }
            Button("Cancel", role: .cancel) {}
        }
    }
    private var bar: some View {
        HStack(spacing: 8) {
            Button("Cancel") { editor.cancel() }.frame(height: 40).accessibilityIdentifier("own.cancel")
            Spacer(minLength: 4)
            Picker("Side", selection: $editor.wide) { Text("Portrait").tag(false); Text("Landscape").tag(true) }
                .pickerStyle(.segmented).frame(maxWidth: 210).accessibilityIdentifier("own.side")
            Spacer(minLength: 4)
            Button { editor.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 34, height: 40).contentShape(Rectangle()) }
                .disabled(editor.history.isEmpty).opacity(editor.history.isEmpty ? 0.35 : 1).accessibilityLabel("Undo")
            Button { editor.save() } label: { Text("Save").fontWeight(.bold).padding(.horizontal, 14).frame(height: 34).background(Capsule().fill(.blue)).contentShape(Capsule()) }
                .accessibilityIdentifier("own.save")
        }.font(.system(size: 16)).padding(.horizontal, 12).frame(height: StrataOwnFit.bar)
    }
    private var tools: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let block = editor.block {
                HStack {
                    Label(block.kind.title, systemImage: block.kind.symbol).font(.headline).lineLimit(1)
                    Spacer(minLength: 6)
                    Button { editor.selected = nil } label: { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.white.opacity(0.6)).frame(width: 34, height: 30).contentShape(Rectangle()) }.accessibilityLabel("Close")
                }
                ScrollView(.vertical, showsIndicators: false) { choices(block).padding(.bottom, 10) }
            } else {
                Text("Tap a part to change it, or add one").font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(2)
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) { ForEach(StrataOwnDesign.Kind.allCases) { kind in adder(kind) } }.padding(.bottom, 10)
                }
            }
        }
        .padding(.horizontal, 14).padding(.top, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 20, style: .continuous)).padding(.horizontal, 6).padding(.bottom, 4)
    }
    private func adder(_ kind: StrataOwnDesign.Kind) -> some View {
        Button { editor.add(kind) } label: {
            VStack(spacing: 5) {
                Image(systemName: kind.symbol).font(.system(size: 17)).frame(height: 20)
                Text(kind.title).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth: .infinity, minHeight: 54).background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous)).contentShape(Rectangle())
        }.accessibilityLabel(("Add " + kind.title).ui).accessibilityIdentifier("own.add." + kind.rawValue)
    }
    @ViewBuilder private func choices(_ block: StrataOwnDesign.Block) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if block.kind == .text || block.kind == .sticker { Button { words = block.text; typing = true } label: { action(block.kind == .sticker ? "Change emoji" : "Edit text", "character.cursor.ibeam") } }
            if block.kind.tints {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(StrataOwnDesign.Hue.allCases, id: \.self) { hue in
                            Button { editor.edit { $0.color = hue } } label: {
                                Circle().fill(hue == .usual ? AnyShapeStyle(AngularGradient(colors: [.red, .yellow, .green, .blue, .purple, .red], center: .center)) : AnyShapeStyle(hue.paint))
                                    .frame(width: 30, height: 30)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: block.color == hue ? 3 : 0.5))
                            }.accessibilityLabel(hue == .usual ? "Usual colour" : hue.rawValue.capitalized)
                        }
                    }.padding(.vertical, 2)
                }
            }
            if block.kind.lettered {
                Picker("Lettering", selection: bind(\.face, block.face)) { ForEach(StrataOwnDesign.Face.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            }
            if block.kind == .shape {
                Picker("Shape", selection: bind(\.form, block.form)) { ForEach(StrataOwnDesign.Form.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            }
            if block.kind == .panel || (block.kind == .shape && block.form == .box) {
                HStack(spacing: 10) { Text("Corners"); Slider(value: bind(\.round, block.round), in: 0...1).accessibilityLabel("Corners") }.font(.subheadline)
            }
            if block.kind.aligns {
                Picker("Align", selection: bind(\.align, block.align)) { ForEach(StrataOwnDesign.Align.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            }
            if block.kind == .grid { Stepper("\(block.columns) columns", value: bind(\.columns, block.columns), in: 2...10) }
            if block.kind == .panel {
                Picker("Look", selection: bind(\.tone, block.tone)) { ForEach(StrataOwnDesign.Tone.allCases, id: \.self) { Text($0 == .game ? "Game" : $0.title).tag($0) } }.pickerStyle(.segmented)
            }
            HStack(spacing: 10) { Text("Opacity"); Slider(value: bind(\.strength, block.strength), in: 0.2...1).accessibilityLabel("Opacity") }.font(.subheadline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                Button { editor.duplicate() } label: { action("Duplicate", "plus.square.on.square") }
                Button { editor.change { $0.reorder(block.id, front: true, editor.wide) } } label: { action("To front", "square.3.layers.3d.top.filled") }
                Button { editor.change { $0.reorder(block.id, front: false, editor.wide) } } label: { action("To back", "square.3.layers.3d.bottom.filled") }
                if editor.design.canRemove(block.id, editor.wide) {
                    Button { editor.remove() } label: { action("Remove", "trash").foregroundStyle(.red) }
                }
            }
        }
    }
    private func action(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 38).background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 11, style: .continuous)).contentShape(Rectangle())
    }
    private func bind<Value>(_ path: WritableKeyPath<StrataOwnDesign.Block, Value>, _ usual: Value) -> Binding<Value> {
        Binding(get: { editor.block?[keyPath: path] ?? usual }, set: { value in editor.edit { $0[keyPath: path] = value } })
    }
}

/// The editor on its own, over Settings or Choose Interface. The interfaces in use stay as they are.
struct StrataOwnEditScreen: View {
    let design: StrataOwnDesign
    let apps: [LCAppModel]
    let ended: (Bool) -> Void
    var body: some View {
        StrataGalleryScreen(style: .mine, apps: apps, launch: { _ in }, manage: { _ in }, openInterface: {}, openManagement: {}, editing: design, ended: ended)
            .background(Color.black.ignoresSafeArea())
    }
}

/// Opens the editor, and asks where to use a design that was just made.
struct StrataOwnEditing: ViewModifier {
    @Binding var design: StrataOwnDesign?
    let apps: [LCAppModel]
    @State private var made: StrataOwnDesign?
    @State private var asking = false
    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: $design, onDismiss: { if made != nil { asking = true } }) { item in
                StrataOwnEditScreen(design: item, apps: apps) { saved in
                    let new = saved && !StrataInterfaceSplit.shows(item.id)
                    made = new ? item : nil
                    design = nil
                }.strataUnturned()
            }
            .alert("Saved. Use it now?", isPresented: $asking, presenting: made) { item in
                Button("Portrait") { use(item, true, false) }
                Button("Landscape") { use(item, false, true) }
                Button("Both") { use(item, true, true) }
                Button("Not now", role: .cancel) { made = nil }
            } message: { Text("“\($0.name)” only replaces what you choose.") }
    }
    private func use(_ item: StrataOwnDesign, _ upright: Bool, _ sideways: Bool) {
        made = nil
        StrataInterfaceSplit.use(item.id, portrait: upright, landscape: sideways)
    }
}

// MARK: In Settings › Interface

/// The user's designs, with everything that can be done with them.
struct StrataOwnSection: View {
    let apps: [LCAppModel]
    @AppStorage(StrataOwnInterfaces.key, store: LCUtils.appGroupUserDefault) private var saved = ""
    @State private var editing: StrataOwnDesign?
    @State private var importing = false
    @State private var answer: String?
    @AppStorage(StrataInterfaceOrder.key, store: LCUtils.appGroupUserDefault) private var order = ""
    private var all: StrataOwnInterfaces { StrataOwnEditor.saved(saved) }
    private var sorted: [StrataOwnDesign] {
        let designs = all.designs
        return StrataInterfaceOrder.sorted(designs.map { StrataInterfaceOrder.own($0.id) }, saved: order).compactMap { id in designs.first { StrataInterfaceOrder.own($0.id) == id } }
    }
    var body: some View {
        Section {
            ForEach(sorted) { design in
                StrataPageLink { StrataOwnPage(id: design.id, apps: apps) } label: { row(design) }
            }
            Menu {
                ForEach(StrataOwnDesign.templates, id: \.name) { template in Button(template.name.ui) { editing = all.fresh(template) } }
            } label: { Label("New", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
                .disabled(all.full).accessibilityIdentifier("own.new")
                .modifier(StrataOwnEditing(design: $editing, apps: apps))
            Button { importing = true } label: { Label("Import", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
                .buttonStyle(.strataPlain).disabled(all.full).accessibilityIdentifier("own.import")
                .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
                    if case .success(let url) = result { answer = StrataOwnFile.take(url) }
                }
                .alert("Import", isPresented: Binding(get: { answer != nil }, set: { if !$0 { answer = nil } })) { Button("OK") { answer = nil } } message: { Text(answer ?? "") }
        } header: { Text("My Interfaces · \(all.designs.count) of \(StrataOwnInterfaces.most)") }
    }
    private func row(_ design: StrataOwnDesign) -> some View {
        HStack(spacing: 12) {
            StrataOwnPicture(design: design, wide: true, apps: apps).frame(width: 96)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: design.name).lineLimit(1)
                if let use = StrataInterfaceSplit.where(design.id) { Text(use).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

/// One design.
private struct StrataOwnPage: View {
    let id: String
    let apps: [LCAppModel]
    @AppStorage(StrataOwnInterfaces.key, store: LCUtils.appGroupUserDefault) private var saved = ""
    // Read here so that the marks follow a change.
    @AppStorage("LiveBoardMode", store: LCUtils.appGroupUserDefault) private var mode = "ios"
    @AppStorage(StrataInterfaceSplit.key, store: LCUtils.appGroupUserDefault) private var split = false
    @State private var editing: StrataOwnDesign?
    @State private var name = ""
    @State private var removing = false
    @State private var file: URL?
    @State private var note: String?
    @Environment(\.dismiss) private var dismiss
    private var all: StrataOwnInterfaces { StrataOwnEditor.saved(saved) }
    private var design: StrataOwnDesign? { all.designs.first { $0.id == id } }
    var body: some View {
        Form {
            if let design {
                Section {
                    HStack(alignment: .center, spacing: 14) {
                        StrataOwnPicture(design: design, wide: false, apps: apps).frame(width: 84)
                        StrataOwnPicture(design: design, wide: true, apps: apps)
                    }.padding(.vertical, 6)
                    button("Edit", "pencil") { editing = design }.accessibilityIdentifier("own.edit")
                    TextField("Name", text: $name).submitLabel(.done).onSubmit(rename)
                }
                Section("Use in") {
                    place("Portrait", on: StrataInterfaceSplit.shows(id, wide: false)) { StrataInterfaceSplit.use(id, portrait: true, landscape: false) }
                    place("Landscape", on: StrataInterfaceSplit.shows(id, wide: true)) { StrataInterfaceSplit.use(id, portrait: false, landscape: true) }
                }
                Section {
                    button("Duplicate", "plus.square.on.square") { duplicate(design) }.disabled(all.full)
                    if #available(iOS 16.0, *), let file { ShareLink(item: file) { Label("Share", systemImage: "square.and.arrow.up") }.accessibilityIdentifier("own.share") }
                    Button(role: .destructive) { removing = true } label: { Label("Remove", systemImage: "trash").foregroundStyle(.red) }.buttonStyle(.strataPlain)
                } footer: { Text(note ?? "Share sends the layout and its texts, not your games or pictures.") }
            }
        }
        .navigationTitle(design?.name ?? "").navigationBarTitleDisplayMode(.inline)
        .onAppear { name = design?.name ?? ""; file = design.flatMap { StrataOwnFile.write($0) } }
        .onDisappear(perform: rename)
        .onChange(of: saved) { _ in file = design.flatMap { StrataOwnFile.write($0) } }
        .modifier(StrataOwnEditing(design: $editing, apps: apps))
        .alert("Remove this interface?", isPresented: $removing) {
            Button("Remove", role: .destructive) { var next = all; next.remove(id); dismiss(); saved = next.encoded }
            Button("Cancel", role: .cancel) {}
        } message: { Text(StrataInterfaceSplit.shows(id) ? "It is in use. Another of yours takes its place, or Showcase." : "This can’t be undone.") }
    }
    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.strataPlain)
    }
    private func place(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack { Text(title); Spacer(minLength: 8); Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.blue : .secondary) }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain).disabled(on).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func rename() {
        let next = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        guard var design, !next.isEmpty, next != design.name else { return }
        design.name = next
        var list = all; list.save(design); saved = list.encoded
    }
    private func duplicate(_ design: StrataOwnDesign) {
        var list = all
        let copy = list.fresh(design)
        if list.save(copy) { saved = list.encoded; note = "Added “\(copy.name)”." }
    }
}

/// Designs as files.
@MainActor enum StrataOwnFile {
    static func write(_ design: StrataOwnDesign) -> URL? {
        guard let data = design.file else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Shared interfaces/" + design.id, isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        let url = folder.appendingPathComponent(design.fileName)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return url
        } catch { return nil }
    }
    /// Adds a file to the designs and says what happened.
    static func take(_ url: URL) -> String {
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 1_000_000,
              let data = try? Data(contentsOf: url), let design = StrataOwnDesign.read(data) else { return "This isn’t an Omni interface." }
        var all = StrataOwnEditor.all
        let next = all.fresh(design)
        guard all.save(next) else { return "You have \(StrataOwnInterfaces.most) interfaces. Remove one first." }
        StrataOwnEditor.all = all
        return "Added “\(next.name)”. Choose it when you like."
    }
}

/// A small drawing of a design, made with the user's own icons.
struct StrataOwnPicture: View {
    let design: StrataOwnDesign
    let wide: Bool
    let apps: [LCAppModel]
    var body: some View {
        Color.clear.aspectRatio(wide ? 2.05 : 0.5, contentMode: .fit).overlay {
            GeometryReader { geo in
                ZStack {
                    LinearGradient(colors: [Color(red: 0.30, green: 0.22, blue: 0.62), Color(red: 0.05, green: 0.04, blue: 0.14)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    ForEach(design.blocks(wide)) { block in place(block, geo.size) }
                }.frame(width: geo.size.width, height: geo.size.height)
            }
        }.clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).accessibilityHidden(true)
    }
    private func place(_ block: StrataOwnDesign.Block, _ size: CGSize) -> some View {
        // A little room around, as on the phone.
        let width = size.width * 0.94, height = size.height * 0.92
        let frame = CGSize(width: width * block.width, height: height * block.height)
        let side: Alignment = block.align == .left ? .leading : block.align == .right ? .trailing : .center
        return drawing(block, frame)
            .frame(width: frame.width, height: frame.height, alignment: block.kind.aligns ? side : .leading).clipped()
            .position(x: size.width * 0.03 + width * (block.x + block.width / 2), y: size.height * 0.04 + height * (block.y + block.height / 2))
    }
    @ViewBuilder private func drawing(_ block: StrataOwnDesign.Block, _ size: CGSize) -> some View {
        switch block.kind {
        case .row:
            let side = max(4, size.height * 0.86)
            HStack(spacing: side * 0.14) { ForEach(0..<min(9, Int(size.width / side) + 2), id: \.self) { icon($0, side) } }.fixedSize()
        case .grid:
            let columns = max(1, block.columns), gap = size.width * 0.03
            let side = max(3, (size.width - gap * CGFloat(columns - 1)) / CGFloat(columns))
            VStack(spacing: gap) {
                ForEach(0..<min(8, Int(size.height / (side + gap)) + 1), id: \.self) { row in
                    HStack(spacing: gap) { ForEach(0..<columns, id: \.self) { column in icon(row * columns + column, side) } }
                }
            }.frame(height: size.height, alignment: .top)
        case .picture: icon(0, max(4, min(size.width, size.height)))
        case .title: bar(size.width * 0.7, min(size.height * 0.6, 9), 0.95)
        case .facts: HStack(spacing: 2) { ForEach(0..<4, id: \.self) { _ in bar(size.width * 0.16, 2.5, 0.5) } }
        case .play: bar(min(size.width, size.height * 2.6), size.height * 0.75, 0.95)
        case .categories: HStack(spacing: 3) { bar(size.width * 0.2, 4, 0.9); bar(size.width * 0.2, 4, 0.4); bar(size.width * 0.2, 4, 0.4) }
        case .buttons:
            let side = min(size.height * 0.7, size.width / 6)
            HStack(spacing: side * 0.4) { ForEach(0..<4, id: \.self) { _ in Circle().fill(.white.opacity(0.55)).frame(width: side, height: side) } }
        case .status: bar(size.width * 0.6, 3, 0.5)
        case .clock: Text("9:41").font(.system(size: max(6, size.height * 0.6), weight: .light)).lineLimit(1).minimumScaleFactor(0.4).foregroundStyle(.white)
        case .text: bar(size.width * 0.6, 3, 0.7)
        case .panel: RoundedRectangle(cornerRadius: 3).fill(block.tone == .dark ? Color.black.opacity(0.4) : .white.opacity(0.14)).frame(width: size.width, height: size.height)
        case .favorites, .recent:
            let side = max(3, size.height * 0.8)
            HStack(spacing: side * 0.16) { ForEach(0..<min(8, Int(size.width / (side * 1.16)) + 1), id: \.self) { icon($0 + 2, side) } }.fixedSize()
        case .week:
            HStack(alignment: .bottom, spacing: 2) { ForEach(0..<7, id: \.self) { bar(max(2, size.width / 10), max(2, size.height * [0.4, 0.7, 0.3, 0.9, 0.55, 0.8, 0.5][$0]), 0.7) } }
        case .date, .battery, .storage: Circle().strokeBorder(.white.opacity(0.7), lineWidth: 2).frame(width: min(size.width, size.height), height: min(size.width, size.height))
        case .shape: StrataOwnShape(block: block).frame(width: size.width, height: size.height)
        case .sticker: Text(verbatim: block.text).font(.system(size: max(6, min(size.width, size.height) * 0.8)))
        }
    }
    private func bar(_ width: CGFloat, _ height: CGFloat, _ strength: Double) -> some View { Capsule().fill(.white.opacity(strength)).frame(width: max(2, width), height: max(2, height)) }
    @ViewBuilder private func icon(_ index: Int, _ side: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.18, style: .continuous)
        if apps.isEmpty { shape.fill(Color(hue: Double((index * 37) % 100) / 100, saturation: 0.5, brightness: 0.8)).frame(width: side, height: side) }
        else { LiveBoardIconImage(app: apps[index % apps.count], dark: false).frame(width: side, height: side).clipShape(shape) }
    }
}

extension StrataOwnDesign.Hue {
    var paint: Color {
        switch self {
        case .usual, .white: return .white
        case .black: return .black
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        }
    }
}
extension StrataOwnDesign.Face {
    var design: Font.Design {
        switch self {
        case .standard: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .mono: return .monospaced
        }
    }
}
/// A decoration: a box, circle, pill or line.
struct StrataOwnShape: View {
    let block: StrataOwnDesign.Block
    var body: some View {
        GeometryReader { geo in
            let color = block.color == .usual ? Color.white.opacity(0.35) : block.color.paint
            switch block.form {
            case .box: RoundedRectangle(cornerRadius: min(geo.size.width, geo.size.height) / 2 * block.round, style: .continuous).fill(color)
            case .circle: Circle().fill(color)
            case .pill: Capsule().fill(color)
            case .line: Capsule().fill(color).frame(height: 3).frame(maxHeight: .infinity, alignment: .center)
            }
        }
    }
}
