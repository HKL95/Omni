import SwiftUI

extension Notification.Name {
    /// Asks My Interface, once it is on screen, to start arranging.
    static let strataArrangeOwn = Notification.Name("StrataArrangeOwn")
}

/// Arranging My Interface on screen: what is selected, moved and undone. Every finished change is saved at once.
@MainActor final class StrataOwnEditor: ObservableObject {
    typealias Block = StrataOwnDesign.Block
    enum Panel: String, Identifiable { case add, designs, options; var id: String { rawValue } }
    @Published private(set) var active = false
    /// The design as it is while a finger moves a part.
    @Published private(set) var draft: StrataOwnDesign?
    @Published var selected: String?
    @Published var panel: Panel?
    @Published private(set) var lineX: Double?
    @Published private(set) var lineY: Double?
    @Published private(set) var toolsOnTop = false
    @Published private(set) var history: [StrataOwnDesign] = []
    var wide = false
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
    var design: StrataOwnDesign { draft ?? Self.all.current }
    var block: Block? { selected.flatMap { id in design.blocks(wide).first { $0.id == id } } }

    func start() { active = true; draft = Self.all.current; history = []; selected = nil; toolsOnTop = false }
    func finish() { store(); active = false; draft = nil; history = []; selected = nil; panel = nil; clearLines() }
    private func store() {
        guard let draft else { return }
        var all = Self.all
        guard all.designs.contains(where: { $0.id == draft.id }), all.current != draft else { return }
        all.current = draft; Self.all = all
    }
    /// One change that can be undone.
    func change(_ edit: (inout StrataOwnDesign) -> Void) {
        var next = design
        let before = next
        edit(&next)
        guard next != before else { return }
        remember(before); draft = next; store(); settle()
    }
    private func remember(_ design: StrataOwnDesign) { history = Array((history + [design]).suffix(30)) }
    func undo() {
        guard let last = history.popLast() else { return }
        draft = last; store()
        if block == nil { selected = nil }
        settle()
    }
    func edit(_ change: (inout Block) -> Void) {
        guard var next = block else { return }
        change(&next)
        self.change { $0.replace(next, wide) }
    }
    func add(_ kind: StrataOwnDesign.Kind) { var id: String?; change { id = $0.add(kind, wide) }; selected = id; settle() }
    func duplicate() {
        guard let block else { return }
        var copy = block; copy.id = UUID().uuidString; copy.x += 0.04; copy.y += 0.04; copy.clamp()
        change { $0.set($0.blocks(wide) + [copy], wide) }
        selected = copy.id
    }
    func remove() { guard let selected else { return }; change { $0.remove(selected, wide) }; if block == nil { self.selected = nil } }
    /// Another design, or a new one: undo starts over.
    func switchTo(_ edit: (inout StrataOwnInterfaces) -> Void) {
        store()
        var all = Self.all
        edit(&all); Self.all = all
        if active { draft = all.current; history = []; selected = nil }
    }

    // MARK: Fingers
    func drag(_ id: String, by translation: CGSize, in size: CGSize, resizing: Bool) {
        if origin?.id != id { selected = id; origin = block; if let draft { remember(draft) } }
        guard let origin, size.width > 0, size.height > 0 else { return }
        var next = origin
        let x = Double(translation.width / size.width), y = Double(translation.height / size.height)
        if resizing { next.width = min(1 - origin.x, origin.width + x); next.height = min(1 - origin.y, origin.height + y) } else { next.x += x; next.y += y }
        next.clamp()
        let others = design.blocks(wide).filter { $0.id != id && $0.kind != .panel }
        let pulled = StrataOwnDesign.snap(next, to: others, resizing: resizing, reach: (x: Double(7 / size.width), y: Double(7 / size.height)))
        if (pulled.x != nil && pulled.x != lineX) || (pulled.y != nil && pulled.y != lineY) { UISelectionFeedbackGenerator().selectionChanged() }
        if lineX != pulled.x { lineX = pulled.x }
        if lineY != pulled.y { lineY = pulled.y }
        draft?.replace(pulled.block, wide)
    }
    func endDrag() {
        // Only a touch: nothing to undo.
        if let last = history.last, last == draft { history.removeLast() }
        origin = nil; clearLines(); store(); settle()
    }
    private func clearLines() { lineX = nil; lineY = nil }
    /// The tools keep out of the way of the selected part.
    private func settle() { let top = block.map { $0.y + $0.height / 2 > 0.5 } ?? false; if top != toolsOnTop { toolsOnTop = top } }

    // MARK: Controller: D-pad moves, shoulders resize, the main button goes to the next part.
    func handle(_ command: LiveBoardControllerInput.Command) {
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
            selected = list[(index + 1) % list.count].id; settle()
        case .details: if block != nil { panel = .options } else { panel = .add }
        case .menu: panel = .add
        case .favorite: undo()
        case .back: finish()
        }
    }
}

/// The frame around a part while arranging, with a corner to resize it.
struct StrataOwnHandle: View {
    let block: StrataOwnDesign.Block
    let canvas: CGSize
    @ObservedObject var editor: StrataOwnEditor
    static let space = "strata.own"
    var body: some View {
        let chosen = editor.selected == block.id
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        shape.fill(Color.white.opacity(chosen ? 0.12 : 0.02))
            .overlay(shape.strokeBorder(Color.white.opacity(chosen ? 1 : 0.45), style: StrokeStyle(lineWidth: chosen ? 2 : 1, dash: chosen ? [] : [5, 5])))
            .contentShape(Rectangle())
            .gesture(drag(resizing: false))
            .overlay(alignment: .bottomTrailing) {
                if chosen {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
                        .frame(width: 26, height: 26).background(Circle().fill(.white)).padding(9).contentShape(Rectangle())
                        .gesture(drag(resizing: true)).offset(x: 13, y: 13).accessibilityLabel("Resize " + block.kind.title)
                }
            }
            .accessibilityElement(children: .contain).accessibilityLabel(block.kind.title)
    }
    private func drag(resizing: Bool) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { value in editor.drag(block.id, by: value.translation, in: canvas, resizing: resizing) }
            .onEnded { _ in editor.endDrag() }
    }
}

/// The snapping lines and the bar of tools over My Interface while arranging.
struct StrataOwnTools: View {
    @ObservedObject var editor: StrataOwnEditor
    let size: CGSize
    var body: some View {
        ZStack {
            if let x = editor.lineX { Rectangle().fill(Color.yellow).frame(width: 1, height: size.height).position(x: size.width * x, y: size.height / 2).allowsHitTesting(false) }
            if let y = editor.lineY { Rectangle().fill(Color.yellow).frame(width: size.width, height: 1).position(x: size.width / 2, y: size.height * y).allowsHitTesting(false) }
            VStack(spacing: 0) {
                if !editor.toolsOnTop { Spacer(minLength: 0) }
                bar
                if editor.toolsOnTop { Spacer(minLength: 0) }
            }.padding(8)
        }
    }
    private var bar: some View {
        VStack(spacing: 4) {
            if let block = editor.block { partTools(block) } else {
                Text("Drag a part to move it").font(.caption).foregroundStyle(.white.opacity(0.8)).frame(height: 20)
            }
            HStack(spacing: 6) {
                Button { editor.panel = .add } label: { word("Add", "plus") }
                Button { editor.panel = .designs } label: { word("Designs", "square.on.square") }
                symbol("arrow.uturn.backward", "Undo", disabled: editor.history.isEmpty) { editor.undo() }
                Spacer(minLength: 0)
                Button { editor.finish() } label: { Text("Done").font(.system(size: 16, weight: .bold)).padding(.horizontal, 10).frame(height: 40).contentShape(Rectangle()) }.accessibilityIdentifier("own.done")
            }
        }
        .buttonStyle(.plain).padding(.horizontal, 12).padding(.vertical, 6).frame(maxWidth: 440)
        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .liveBoardGlass(radius: 22, interactive: false)
    }
    private func partTools(_ block: StrataOwnDesign.Block) -> some View {
        HStack(spacing: 2) {
            Text(block.kind.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 4)
            symbol("slider.horizontal.3", "Options") { editor.panel = .options }
            symbol("plus.square.on.square", "Duplicate") { editor.duplicate() }
            symbol("square.3.layers.3d.top.filled", "Bring to front") { editor.change { $0.reorder(block.id, front: true, editor.wide) } }
            symbol("square.3.layers.3d.bottom.filled", "Send to back") { editor.change { $0.reorder(block.id, front: false, editor.wide) } }
            symbol("trash", "Remove", disabled: !editor.design.canRemove(block.id, editor.wide)) { editor.remove() }
        }.frame(height: 40)
    }
    private func word(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol).font(.system(size: 15, weight: .medium)).lineLimit(1).padding(.horizontal, 6).frame(height: 40).contentShape(Rectangle())
    }
    private func symbol(_ name: String, _ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 16, weight: .medium)).frame(width: 38, height: 40).contentShape(Rectangle()) }
            .disabled(disabled).opacity(disabled ? 0.35 : 1).accessibilityLabel(title)
    }
}

/// The windows of the editor, kept apart so the compiler checks them on their own.
struct StrataOwnPanels: ViewModifier {
    @ObservedObject var editor: StrataOwnEditor
    let enabled: Bool
    let apps: [LCAppModel]
    let opened: () -> Void
    let dismissed: () -> Void
    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .strataArrangeOwn)) { _ in if enabled, !editor.active { editor.start(); dismissed() } }
            .onChange(of: editor.panel) { panel in if panel != nil { opened() } }
            .onDisappear { if editor.active { editor.finish() } }
            .sheet(item: $editor.panel, onDismiss: dismissed) { panel in
                StrataOwnPanelView(editor: editor, panel: panel, apps: apps).preferredColorScheme(.dark).strataControllerPanel()
            }
    }
}

private struct StrataOwnPanelView: View {
    @ObservedObject var editor: StrataOwnEditor
    let panel: StrataOwnEditor.Panel
    let apps: [LCAppModel]
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            Group {
                switch panel {
                case .add: parts
                case .designs: StrataOwnDesigns(editor: editor, apps: apps)
                case .options: options
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.navigationViewStyle(.stack)
    }
    private var parts: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 12)], spacing: 12) {
                ForEach(StrataOwnDesign.Kind.allCases) { kind in
                    Button { editor.add(kind); dismiss() } label: {
                        VStack(spacing: 10) {
                            Image(systemName: kind.symbol).font(.system(size: 24)).frame(height: 30)
                            Text(kind.title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                        }.frame(maxWidth: .infinity, minHeight: 92).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).contentShape(Rectangle())
                    }.buttonStyle(.strataPlain).accessibilityIdentifier("own.add." + kind.rawValue)
                }
            }.padding(16)
        }.navigationTitle("Add")
    }
    @ViewBuilder private var options: some View {
        if let block = editor.block {
            Form {
                if block.kind == .text { TextField("Text", text: bind(\.text, block.text)).submitLabel(.done) }
                if block.kind.aligns {
                    Picker("Align", selection: bind(\.align, block.align)) { ForEach(StrataOwnDesign.Align.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                }
                if block.kind == .grid { StrataPicker("Columns", selection: bind(\.columns, block.columns), options: Array(2...10)) { "\($0)" } }
                if block.kind == .panel { StrataPicker("Look", selection: bind(\.tone, block.tone), options: StrataOwnDesign.Tone.allCases) { $0.title } }
                Section {
                    slider("Width", \.width, block.width, 0.08...1)
                    slider("Height", \.height, block.height, 0.03...1)
                    slider("Opacity", \.strength, block.strength, 0.2...1)
                }
                if editor.design.canRemove(block.id, editor.wide) { Section { Button("Remove", role: .destructive) { editor.remove(); dismiss() } } }
            }.navigationTitle(block.kind.title)
        } else { Text("Choose a part first.").foregroundStyle(.secondary) }
    }
    private func bind<Value>(_ path: WritableKeyPath<StrataOwnDesign.Block, Value>, _ usual: Value) -> Binding<Value> {
        Binding(get: { editor.block?[keyPath: path] ?? usual }, set: { value in editor.edit { $0[keyPath: path] = value } })
    }
    private func slider(_ title: String, _ path: WritableKeyPath<StrataOwnDesign.Block, Double>, _ usual: Double, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 14) { Text(title).frame(width: 70, alignment: .leading); Slider(value: bind(path, usual), in: range).accessibilityLabel(title) }
    }
}

/// The user's own designs and the ready-made ones to start from.
private struct StrataOwnDesigns: View {
    @ObservedObject var editor: StrataOwnEditor
    let apps: [LCAppModel]
    @AppStorage(StrataOwnInterfaces.key, store: LCUtils.appGroupUserDefault) private var saved = ""
    @State private var renaming: StrataOwnDesign?
    @State private var name = ""
    @State private var removing: StrataOwnDesign?
    private var all: StrataOwnInterfaces { StrataOwnEditor.saved(saved) }
    var body: some View {
        Form {
            Section("Yours") { ForEach(all.designs) { design in row(design) } }
            Section {
                ForEach(StrataOwnDesign.templates, id: \.name) { template in
                    Button { editor.switchTo { $0.add(template) } } label: {
                        line(template) { Image(systemName: "plus.circle.fill").foregroundStyle(.green) }
                    }.buttonStyle(.strataPlain).disabled(all.designs.count >= StrataOwnInterfaces.most).accessibilityLabel("New from " + template.name)
                }
            } header: { Text("Start from") } footer: { if all.designs.count >= StrataOwnInterfaces.most { Text("Remove one first: \(StrataOwnInterfaces.most) is the most.") } }
        }
        .navigationTitle("Designs")
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $name)
            Button("Save") { rename() }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Remove this design?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { design in
            Button("Remove", role: .destructive) { editor.switchTo { $0.remove(design.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text($0.name) }
    }
    private func rename() {
        let next = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        guard let id = renaming?.id, !next.isEmpty else { return }
        editor.switchTo { all in all.designs = all.designs.map { var design = $0; if design.id == id { design.name = next }; return design } }
    }
    private func row(_ design: StrataOwnDesign) -> some View {
        let chosen = design.id == all.active
        return HStack(spacing: 4) {
            Button { editor.switchTo { $0.active = design.id } } label: { line(design) { if chosen { Image(systemName: "checkmark").foregroundStyle(.blue) } } }
                .buttonStyle(.strataPlain).accessibilityAddTraits(chosen ? .isSelected : [])
            Button { name = design.name; renaming = design } label: { Image(systemName: "pencil").frame(width: 36, height: 36).contentShape(Rectangle()) }.buttonStyle(.strataPlain).accessibilityLabel("Rename " + design.name)
            if all.designs.count > 1 {
                Button { removing = design } label: { Image(systemName: "trash").foregroundStyle(.red).frame(width: 36, height: 36).contentShape(Rectangle()) }.buttonStyle(.strataPlain).accessibilityLabel("Remove " + design.name)
            }
        }
    }
    private func line<Mark: View>(_ design: StrataOwnDesign, @ViewBuilder mark: () -> Mark) -> some View {
        HStack(spacing: 12) {
            StrataOwnPicture(design: design, wide: true, apps: apps).frame(width: 104)
            Text(design.name).lineLimit(1)
            Spacer(minLength: 4)
            mark()
        }.contentShape(Rectangle())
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
        }
    }
    private func bar(_ width: CGFloat, _ height: CGFloat, _ strength: Double) -> some View { Capsule().fill(.white.opacity(strength)).frame(width: max(2, width), height: max(2, height)) }
    @ViewBuilder private func icon(_ index: Int, _ side: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.18, style: .continuous)
        if apps.isEmpty { shape.fill(Color(hue: Double((index * 37) % 100) / 100, saturation: 0.5, brightness: 0.8)).frame(width: side, height: side) }
        else { LiveBoardIconImage(app: apps[index % apps.count], dark: false).frame(width: side, height: side).clipShape(shape) }
    }
}
