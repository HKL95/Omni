import SwiftUI

/// One button, drawn as the game's on-screen controller draws it.
struct StrataPadPartView: View {
    let part: StrataPadLayout.Part
    let layout: StrataPadLayout
    let scale: Double
    var picture: UIImage?
    var chosen = false
    /// Pressed, while trying it out.
    var lit = false
    /// How far a stick's top stands from the middle.
    var push = CGSize.zero
    private var isStick: Bool { part == .leftStick || part == .rightStick }
    private var size: CGSize { CGSize(width: part.size.width * scale, height: part.size.height * scale) }
    private var tint: Color {
        guard layout.colors, StrataPadLayout.faces.contains(part), layout.style != .nintendo else { return .white }
        if layout.style == .playstation { return [.a: Color.blue, .b: .red, .x: .pink, .y: .green][part] ?? .white }
        return [.a: Color.green, .b: .red, .x: .blue, .y: .yellow][part] ?? .white
    }
    var body: some View {
        let bare = picture != nil && !isStick
        ZStack {
            if part == .dpad, picture == nil { StrataPadCross(cross: layout.cross, side: size.width, chosen: chosen || lit) }
            else {
                if !bare {
                    // A raised cap: dark glass, lit from above, that glows in its colour while pressed.
                    Capsule().fill(Color.black.opacity(0.5)).shadow(color: lit ? tint.opacity(0.85) : .black.opacity(0.45), radius: lit ? 14 : 6, y: lit ? 0 : 4)
                    Capsule().fill(LinearGradient(colors: lit ? [tint.opacity(0.85), tint.opacity(0.4)] : [tint.opacity(0.24), tint.opacity(0.04)], startPoint: .top, endPoint: .bottom))
                }
                face
                if chosen { Capsule().strokeBorder(Color.yellow, lineWidth: 3) }
                else if !bare { Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.7), tint.opacity(0.3)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5) }
            }
        }.frame(width: size.width, height: size.height).contentShape(Rectangle())
        .scaleEffect(lit && !isStick ? 0.93 : 1)
        .animation(.easeOut(duration: 0.09), value: lit)
    }
    @ViewBuilder private var face: some View {
        let text = layout.face(part)
        if let picture {
            let side = isStick ? size.width * 0.44 : size.width, tall = isStick ? side : size.height
            Image(uiImage: picture).resizable().scaledToFill().frame(width: side, height: tall).clipShape(Capsule()).offset(push)
        } else if isStick {
            Circle()
                .fill(RadialGradient(colors: [.white, Color(white: 0.68), Color(white: 0.42)], center: UnitPoint(x: 0.38, y: 0.3), startRadius: 0, endRadius: size.width * 0.34))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.65), lineWidth: 1).padding(size.width * 0.05))
                .frame(width: size.width * 0.46, height: size.width * 0.46)
                .shadow(color: .black.opacity(0.55), radius: 7, y: 5)
                .offset(push)
        } else if text.hasPrefix("#") {
            let edge = StrataPadLayout.faces.contains(part) ? size.width * 0.27 : 8
            Image(systemName: String(text.dropFirst())).resizable().scaledToFit().font(.body.weight(.bold)).foregroundStyle(tint).padding(edge)
        } else {
            Text(text).font(.system(size: StrataPadLayout.faces.contains(part) ? 22 : 15, weight: .bold)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.4).padding(4)
        }
    }
}

/// The D-pad in its three shapes.
struct StrataPadCross: View {
    let cross: StrataPadLayout.Cross
    let side: Double
    var chosen = false
    private var line: Color { chosen ? .yellow : .white.opacity(0.75) }
    private var width: Double { chosen ? 3 : 1.5 }
    var body: some View {
        ZStack {
            if cross == .round { Circle().fill(Color.black.opacity(0.45)); Circle().strokeBorder(line, lineWidth: width) }
            if cross == .cross { StrataCrossShape().fill(Color.black.opacity(0.45)); StrataCrossShape().stroke(line, lineWidth: width) }
            ForEach(0..<4, id: \.self) { index in
                let arm = StrataPadLayout.arm(index, cross)
                ZStack {
                    if cross == .separate { Circle().fill(Color.black.opacity(0.45)); Circle().strokeBorder(line, lineWidth: width) }
                    Image(systemName: StrataPadLayout.arrows[index]).resizable().scaledToFit().foregroundStyle(.white).padding(side * arm.side * 0.28)
                }.frame(width: side * arm.side, height: side * arm.side).position(x: side * arm.x, y: side * arm.y)
            }
        }.frame(width: side, height: side)
    }
}
/// A plus with round corners; its arms are a third of its width.
struct StrataCrossShape: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height), near = side * 0.33, far = side * 0.67, round = side * 0.06
        let corners: [(CGFloat, CGFloat)] = [(near, 0), (far, 0), (far, near), (side, near), (side, far), (far, far), (far, side), (near, side), (near, far), (0, far), (0, near), (near, near)]
        let points = corners.map { CGPoint(x: rect.minX + $0.0, y: rect.minY + $0.1) }
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + side / 2, y: rect.minY))
        for index in 1...points.count { path.addArc(tangent1End: points[index % points.count], tangent2End: points[(index + 1) % points.count], radius: round) }
        path.closeSubpath()
        return path
    }
}

/// The whole controller, drawn small.
struct StrataPadPicture: View {
    let layout: StrataPadLayout
    let pictures: [StrataPadLayout.Part: UIImage]
    var wide = true
    static var ratio: CGFloat { let size = UIScreen.main.bounds.size; return max(size.width, size.height) / max(1, min(size.width, size.height)) }
    private var room: CGSize {
        let size = UIScreen.main.bounds.size, long = max(size.width, size.height), short = min(size.width, size.height)
        return wide ? CGSize(width: long, height: short) : CGSize(width: short, height: long)
    }
    var body: some View {
        GeometryReader { geo in
            let room = room, factor = geo.size.width / room.width
            ZStack {
                ForEach(StrataPadLayout.Part.allCases, id: \.self) { part in
                    if let place = layout.places(wide)[part], !place.hidden {
                        StrataPadPartView(part: part, layout: layout, scale: place.scale, picture: pictures[part]).position(x: place.x * room.width, y: place.y * room.height)
                    }
                }
            }.frame(width: room.width, height: room.height).scaleEffect(factor, anchor: .topLeading)
        }.aspectRatio(room.width / room.height, contentMode: .fit).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Both ways to hold the iPhone, side by side.
struct StrataPadPair: View {
    let layout: StrataPadLayout
    let pictures: [StrataPadLayout.Part: UIImage]
    var body: some View {
        let ratio = StrataPadPicture.ratio, shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        GeometryReader { geo in
            let height = max(1, (geo.size.width - 10) / (ratio + 1 / ratio))
            HStack(spacing: 10) {
                StrataPadPicture(layout: layout, pictures: pictures).strataUnturned().frame(width: height * ratio, height: height).background(Color(white: 0.1), in: shape)
                StrataPadPicture(layout: layout, pictures: pictures, wide: false).strataUnturned().frame(width: height / ratio, height: height).background(Color(white: 0.1), in: shape)
            }
        }.aspectRatio(ratio + 1 / ratio, contentMode: .fit)
    }
}

/// Arranges the controller at full size. Turning the iPhone arranges the other orientation.
struct StrataPadEditor: View {
    /// nil for the layout of all games, which has no game's picture behind it.
    let app: LCAppModel?
    /// Which controller this is, as StrataPads saves it.
    let key: String
    let artwork: LiveBoardArtworkStore
    let shown: Set<StrataPadLayout.Part>
    @Binding var layout: StrataPadLayout
    @Binding var pictures: [StrataPadLayout.Part: UIImage]
    let save: () -> Void
    /// Set when the editor is a window of its own, over a game.
    var close: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    /// The panel shows the look of this way of holding it.
    @State private var looking = false
    @State private var presets = false
    @State private var copying = false
    @State private var chosen: StrataPadLayout.Part?
    @State private var past: [StrataPadLayout] = []
    @State private var future: [StrataPadLayout] = []
    /// Trying it out: buttons are pressed instead of moved.
    @State private var trying = false
    @State private var pressed: Set<StrataPadLayout.Part> = []
    /// Where the panel was dragged to.
    @State private var shift = CGSize.zero
    @State private var grip: CGSize?
    @State private var start: StrataPadLayout.Place?
    @State private var guide: (x: Double?, y: Double?) = (nil, nil)
    @State private var details = false
    var body: some View {
        GeometryReader { outer in
            let safe = outer.safeAreaInsets
            GeometryReader { geo in canvas(geo.size, safe: safe) }.ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .background(StrataRotationLock(free: true))
        .statusBarHidden(true)
        .preferredColorScheme(.dark)
        .strataControllerPanel()
        .sheet(isPresented: $presets) {
            NavigationView {
                StrataPadPresetsPage(key: key, layout: layout, artwork: artwork, use: { package in
                    change { layout = StrataPads.use(package, in: layout, for: key) }
                    pictures = StrataPads.pictures(layout)
                }).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { presets = false } } }
            }.navigationViewStyle(.stack).preferredColorScheme(.dark).strataControllerPanel()
        }
        .sheet(isPresented: $details) {
            if let chosen {
                NavigationView {
                    StrataPadPartPage(part: chosen, layout: $layout, pictures: $pictures, key: key, save: save)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { details = false } } }
                }.navigationViewStyle(.stack).preferredColorScheme(.dark).strataControllerPanel()
            }
        }
    }
    private func canvas(_ size: CGSize, safe: EdgeInsets) -> some View {
        let wide = size.width > size.height
        let crowded = trying ? [] : layout.overlaps(wide: wide, room: (width: Double(size.width), height: Double(size.height)))
        let home = CGPoint(x: size.width / 2, y: wide ? size.height * 0.5 : size.height * 0.24)
        return ZStack {
            backdrop(size, wide: wide).onTapGesture { chosen = nil }
            lines(size)
            ForEach(StrataPadLayout.Part.allCases, id: \.self) { part in
                if let place = layout.places(wide)[part] { control(part, place, crowded: crowded.contains(part), size: size, safe: safe, wide: wide) }
            }
            panel(size, wide: wide, crowded: !crowded.isEmpty).position(x: home.x + shift.width, y: home.y + shift.height)
        }.frame(width: size.width, height: size.height).onChange(of: wide) { _ in shift = .zero; pressed = [] }
    }
    @ViewBuilder private func backdrop(_ size: CGSize, wide: Bool) -> some View {
        ZStack {
            Color(white: 0.12)
            if let image = artwork.image(for: key, kind: wide ? .background : .tall) ?? artwork.image(for: key, kind: .background) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped().opacity(0.55)
            }
        }.frame(width: size.width, height: size.height).contentShape(Rectangle())
    }
    @ViewBuilder private func lines(_ size: CGSize) -> some View {
        if let x = guide.x { Rectangle().fill(Color.yellow).frame(width: 1, height: size.height).position(x: x * size.width, y: size.height / 2).allowsHitTesting(false) }
        if let y = guide.y { Rectangle().fill(Color.yellow).frame(width: size.width, height: 1).position(x: size.width / 2, y: y * size.height).allowsHitTesting(false) }
    }
    /// Kept clear of the edges as in the game.
    private func spot(_ part: StrataPadLayout.Part, _ place: StrataPadLayout.Place, _ size: CGSize, _ safe: EdgeInsets) -> CGPoint {
        let halfX = part.size.width * place.scale / 2, halfY = part.size.height * place.scale / 2
        let left = max(4, safe.leading * 0.6) + halfX, right = size.width - max(4, safe.trailing * 0.6) - halfX
        let bottom = size.height - max(4, safe.bottom * 0.5) - halfY
        return CGPoint(x: min(max(place.x * size.width, left), right), y: min(max(place.y * size.height, 4 + halfY), bottom))
    }
    @ViewBuilder private func control(_ part: StrataPadLayout.Part, _ place: StrataPadLayout.Place, crowded: Bool, size: CGSize, safe: EdgeInsets, wide: Bool) -> some View {
        let spot = spot(part, place, size, safe), name = StrataPadLayout.name(part, layout.style)
        if trying {
            if !place.hidden {
                StrataPadPartView(part: part, layout: layout.oriented(wide), scale: place.scale, picture: pictures[part], lit: pressed.contains(part))
                    .opacity(layout.look(wide).opacity).position(spot).gesture(press(part)).accessibilityLabel(name)
            }
        } else {
            let picked = chosen.map { $0 == part || layout.mates($0).contains(part) } ?? false
            StrataPadPartView(part: part, layout: layout.oriented(wide), scale: place.scale, picture: pictures[part], chosen: picked)
                .overlay(alignment: .topTrailing) { if crowded { Image(systemName: "exclamationmark.circle.fill").font(.footnote).foregroundStyle(.orange).allowsHitTesting(false) } }
                .opacity(place.hidden ? 0.22 : max(0.6, layout.look(wide).opacity))
                .position(spot)
                .gesture(drag(part, size: size, wide: wide))
                .onTapGesture { chosen = part }
                .accessibilityLabel(name).accessibilityAddTraits(.isButton)
        }
    }
    private func press(_ part: StrataPadLayout.Part) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in if !pressed.contains(part) { pressed.insert(part); if layout.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() } } }
            .onEnded { _ in pressed.remove(part) }
    }
    private func drag(_ part: StrataPadLayout.Part, size: CGSize, wide: Bool) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                if start == nil { remember(); start = layout.places(wide)[part]; chosen = part }
                guard let start else { return }
                let room = (width: Double(size.width), height: Double(size.height))
                let x = start.x + Double(value.translation.width / size.width), y = start.y + Double(value.translation.height / size.height)
                let line = layout.snap(part, x: x, y: y, wide: wide, room: room)
                if (line.x != nil && guide.x == nil) || (line.y != nil && guide.y == nil) { UISelectionFeedbackGenerator().selectionChanged() }
                guide = line
                layout.move(part, x: line.x ?? x, y: line.y ?? y, wide: wide, room: room)
            }
            .onEnded { _ in start = nil; guide = (nil, nil); save() }
    }
    private func remember() { past.append(layout); future = []; if past.count > 40 { past.removeFirst() } }
    private func change(_ work: () -> Void) { remember(); work(); save() }
    private func step(back: Bool) {
        guard let next = back ? past.popLast() : future.popLast() else { return }
        if back { future.append(layout) } else { past.append(layout) }
        // Pictures are files, which aren't brought back.
        let kept = layout.pictures
        layout = next; layout.pictures = kept; save()
    }

    // MARK: The panel, which can be dragged out of the way
    private func panel(_ size: CGSize, wide: Bool, crowded: Bool) -> some View {
        VStack(spacing: 8) {
            Capsule().fill(Color.white.opacity(0.4)).frame(width: 44, height: 5).frame(maxWidth: .infinity).frame(height: 18).contentShape(Rectangle())
                .gesture(carry(size, wide: wide)).accessibilityLabel("Move this panel")
            if trying { trial } else {
                HStack(spacing: 0) {
                    tool("arrow.uturn.backward", "Undo", off: past.isEmpty) { step(back: true) }
                    tool("arrow.uturn.forward", "Redo", off: future.isEmpty) { step(back: false) }
                    tool("play.fill", "Try") { chosen = nil; trying = true }
                    tool("checkmark", "Done", tint: .yellow) { save(); if let close { close() } else { dismiss() } }
                }
                if let chosen, let place = layout.places(wide)[chosen] { choice(chosen, place, size: size, wide: wide) }
                else if looking { looks(wide) }
                else {
                    HStack(spacing: 0) {
                        tool("link", "Groups", on: layout.linked) { change { layout.linked.toggle() } }
                        tool("circle.grid.cross", "Align") { change { layout.align(wide: wide, room: (width: Double(size.width), height: Double(size.height))) } }
                        tool("arrow.left.arrow.right", "Swap") { change { layout.flip(wide: wide) } }
                        tool("arrow.counterclockwise", "Reset") { change { layout.reset(wide: wide, shown, StrataPads.screen) } }
                    }
                    HStack(spacing: 0) {
                        tool("paintpalette", "Style") { looking = true }
                        tool("square.stack", "Presets") { presets = true }
                        tool(wide ? "rectangle.portrait.on.rectangle.portrait" : "rectangle.on.rectangle", wide ? "To portrait" : "To landscape") { copying = true }
                    }
                    .confirmationDialog(wide ? "This replaces the portrait arrangement with this one." : "This replaces the landscape arrangement with this one.", isPresented: $copying, titleVisibility: .visible) {
                        Button("Replace", role: .destructive) { change { layout.copy(fromWide: wide) } }
                    }
                    Text(crowded ? "Buttons marked orange overlap" : wide ? "Drag a button, or tap it" : "Drag or tap · turn for landscape").font(.caption).foregroundStyle(crowded ? Color.orange : Color.secondary)
                }
            }
        }
        .padding(.horizontal, 10).padding(.bottom, 10).frame(width: min(290, size.width - 24))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    /// Style and look of the way it is held now.
    private func looks(_ wide: Bool) -> some View {
        ScrollView {
            VStack(spacing: 8) {
                Text(wide ? "Landscape" : "Portrait").font(.subheadline.weight(.semibold))
                StrataPadStyles(layout: layout, shown: shown, wide: wide) { style, only in change { layout.apply(style, on: StrataPads.screen, wide: only) } }
                StrataPadLookControls(layout: $layout, wide: wide, save: save).font(.footnote)
                Button("Back") { looking = false }.buttonStyle(.bordered)
            }
        }.frame(maxHeight: 250)
    }
    private func carry(_ size: CGSize, wide: Bool) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                if grip == nil { grip = shift }
                guard let grip else { return }
                let home = wide ? size.height * 0.5 : size.height * 0.24, side = max(0, size.width / 2 - 150)
                shift = CGSize(width: min(max(grip.width + value.translation.width, -side), side), height: min(max(grip.height + value.translation.height, 90 - home), size.height - 90 - home))
            }
            .onEnded { _ in grip = nil }
    }
    private var trial: some View {
        let parts = StrataPadLayout.Part.allCases.filter { pressed.contains($0) }
        let words = parts.map { part in StrataPadLayout.name(part, layout.style) + (layout.job(part).map { " (" + $0 + ")" } ?? "") }
        return VStack(spacing: 8) {
            Text(words.isEmpty ? "Press the buttons" : words.joined(separator: " + ")).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center).frame(minHeight: 36)
            tool("hand.draw.fill", "Arrange", tint: .yellow) { trying = false; pressed = [] }
        }
    }
    private func choice(_ part: StrataPadLayout.Part, _ place: StrataPadLayout.Place, size: CGSize, wide: Bool) -> some View {
        VStack(spacing: 6) {
            Text(StrataPadLayout.name(part, layout.style)).font(.subheadline.weight(.semibold)).lineLimit(1)
            HStack(spacing: 0) {
                tool(place.hidden ? "eye.slash" : "eye", place.hidden ? "Hidden" : "Shown") { change { layout.change(wide, part) { $0.hidden.toggle() } } }
                if StrataPadLayout.twin(part) != nil { tool("rectangle.split.2x1", "Mirror") { change { layout.mirror(part, wide: wide) } } }
                tool("slider.horizontal.3", "Icon & job") { details = true }
            }
            HStack(spacing: 8) {
                Image(systemName: "minus.magnifyingglass").foregroundStyle(.secondary)
                Slider(value: Binding(get: { place.scale }, set: { layout.resize(part, to: $0, wide: wide) }), in: 0.5...2) { began in if began { remember() } else { save() } }
                Image(systemName: "plus.magnifyingglass").foregroundStyle(.secondary)
            }.font(.footnote)
            HStack(spacing: 0) {
                nudge("arrow.left", "Left", part, -1, 0, size, wide); nudge("arrow.up", "Up", part, 0, -1, size, wide)
                nudge("arrow.down", "Down", part, 0, 1, size, wide); nudge("arrow.right", "Right", part, 1, 0, size, wide)
            }
        }
    }
    /// One point at a time, without lines that pull.
    private func nudge(_ symbol: String, _ label: String, _ part: StrataPadLayout.Part, _ x: Double, _ y: Double, _ size: CGSize, _ wide: Bool) -> some View {
        Button {
            guard let place = layout.places(wide)[part] else { return }
            change { layout.move(part, x: place.x + x / Double(size.width), y: place.y + y / Double(size.height), wide: wide, room: (width: Double(size.width), height: Double(size.height))) }
        } label: { Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 30).contentShape(Rectangle()) }
            .buttonStyle(.strataPlain).accessibilityLabel(label.ui)
    }
    private func tool(_ symbol: String, _ label: String, on: Bool = false, off: Bool = false, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).frame(height: 20)
                Text(label).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(tint).frame(maxWidth: .infinity).frame(height: 42)
            .background(Color.white.opacity(on ? 0.22 : 0), in: RoundedRectangle(cornerRadius: 11, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(.strataPlain).disabled(off).opacity(off ? 0.35 : 1).accessibilityLabel(label.ui)
    }
}

/// What one button does and looks like.
struct StrataPadPartPage: View {
    let part: StrataPadLayout.Part
    @Binding var layout: StrataPadLayout
    @Binding var pictures: [StrataPadLayout.Part: UIImage]
    let key: String
    let save: () -> Void
    @State private var choosing = false
    @State private var letters = ""
    @State private var importing = false
    @State private var failure: String?
    private var isButton: Bool { part.isButton }
    private var second: Binding<StrataPadLayout.Part?> { Binding(get: { layout.also[part] }, set: { layout.also[part] = $0; layout.custom = true; save() }) }
    private var seconds: [StrataPadLayout.Part?] { [nil] + buttons.filter { $0 != part }.map { Optional($0) } }
    private var buttons: [StrataPadLayout.Part] { StrataPadLayout.Part.allCases.filter { $0.isButton } }
    var body: some View {
        Form {
            Section {
                HStack { Spacer(); StrataPadPartView(part: part, layout: layout, scale: 1, picture: pictures[part]); Spacer() }.padding(.vertical, 6)
                if part == .dpad { StrataPicker("Shape", selection: Binding(get: { layout.cross }, set: { layout.cross = $0; layout.custom = true; save() }), options: StrataPadLayout.Cross.allCases) { $0.title } }
            }
            if isButton { Section("Icon") { signs } }
            Section("Your own picture") {
                Button { choosing = true } label: { Label("Picture from Photos", systemImage: "photo") }
                Button { importing = true } label: { Label("Picture from Files", systemImage: "folder") }
                if pictures[part] != nil { Button(role: .destructive) { StrataPads.setPicture(nil, part, &layout, key); pictures[part] = nil; save() } label: { Label("Remove picture", systemImage: "trash") } }
                if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
            }
            if isButton { macroSection }
            if isButton, layout.macros[part] == nil {
                Section {
                    StrataPicker("Works as", selection: Binding(get: { layout.sends[part] ?? part }, set: { layout.sends[part] = $0 == part ? nil : $0; layout.custom = true; save() }), options: buttons) { StrataPadLayout.name($0, layout.style) }
                    StrataPicker("Also presses", selection: second, options: seconds) { other in other.map { StrataPadLayout.name($0, layout.style) } ?? "Nothing" }
                    StrataPicker("When pressed", selection: Binding(get: { layout.modes[part] ?? .normal }, set: { layout.modes[part] = $0 == .normal ? nil : $0; layout.custom = true; save() }), options: StrataPadLayout.Mode.allCases) { $0.title }
                }
            }
        }
        .navigationTitle(StrataPadLayout.name(part, layout.style)).navigationBarTitleDisplayMode(.inline)
        .onAppear { if let own = layout.labels[part], !own.hasPrefix("#") { letters = own } }
        .sheet(isPresented: $choosing) { LiveBoardWallpaperPicker { image in choosing = false; if let image { use(image) } } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image]) { result in
            guard let url = try? result.get() else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let image = UIImage(contentsOfFile: url.path) { use(image) } else { failure = "That picture can’t be read." }
        }
    }
    private var steps: [StrataPadLayout.Step] { layout.macros[part] ?? [] }
    private func keepSteps(_ next: [StrataPadLayout.Step]) { layout.macros[part] = next.isEmpty ? nil : next; layout.custom = true; save() }
    /// Steps the button plays when pressed, such as ▼, then ▶ with B.
    private var macroSection: some View {
        Section {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Step \(index + 1)").font(.subheadline.weight(.semibold))
                        Spacer()
                        Button(role: .destructive) { var next = steps; next.remove(at: index); keepSteps(next) } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 6)], spacing: 6) {
                        ForEach(Array(StrataPadLayout.macroKeys.enumerated()), id: \.offset) { bit, name in
                            let on = step.mask & (1 << bit) != 0
                            Button { var next = steps; next[index].mask ^= 1 << bit; keepSteps(next) } label: {
                                Text(name).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity).frame(height: 30)
                                    .background(on ? Color.blue : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .foregroundStyle(on ? Color.white : Color.primary)
                            }.buttonStyle(.borderless)
                        }
                    }
                    Stepper("Held \(step.ms) ms", value: Binding(get: { step.ms }, set: { var next = steps; next[index].ms = $0; keepSteps(next) }), in: 30...2000, step: 10).font(.footnote)
                }.padding(.vertical, 4)
            }
            if steps.count < StrataPadLayout.mostSteps {
                Button { keepSteps(steps + [.init(mask: 0, ms: 100)]) } label: { Label(steps.isEmpty ? "Make it a macro" : "Add a step", systemImage: "plus.circle") }
            }
        } header: { Text("Macro") } footer: {
            Text("Pressing the button plays the steps once, in order. A step with nothing chosen is a pause.")
        }
    }
    @ViewBuilder private var signs: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 6)], spacing: 6) {
            ForEach(StrataPadLayout.signs, id: \.self) { sign in
                let on = layout.labels[part] == "#" + sign
                Button { letters = ""; label("#" + sign) } label: {
                    Image(systemName: sign).font(.system(size: 17, weight: .semibold)).frame(width: 40, height: 36)
                        .background(Color.blue.opacity(on ? 0.8 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous)).contentShape(Rectangle())
                }.buttonStyle(.strataPlain).accessibilityLabel(sign.replacingOccurrences(of: ".", with: " "))
            }
        }.padding(.vertical, 4)
        TextField("Or letters, such as JUMP", text: $letters).disableAutocorrection(true).submitLabel(.done)
            .onChange(of: letters) { text in
                let short = String(text.replacingOccurrences(of: "#", with: "").prefix(6))
                if short != text { letters = short } else if !short.isEmpty { label(short) } else if layout.labels[part]?.hasPrefix("#") == false { label(nil) }
            }
        if layout.labels[part] != nil { Button("Standard icon") { letters = ""; label(nil) } }
    }
    /// An icon takes the place of a picture.
    private func label(_ value: String?) {
        guard layout.labels[part] != value else { return }
        if value != nil, pictures[part] != nil { StrataPads.setPicture(nil, part, &layout, key); pictures[part] = nil }
        layout.labels[part] = value; layout.custom = true; save()
    }
    private func use(_ image: UIImage) {
        guard let small = StrataPads.setPicture(image, part, &layout, key) else { failure = "That picture can’t be saved."; return }
        failure = nil; pictures[part] = small; save()
    }
}

/// The same editor by itself, for a window over a game.
struct StrataPadEditorHost: View {
    let app: LCAppModel?
    let key: String
    let close: () -> Void
    @StateObject private var artwork = LiveBoardArtworkStore()
    @State private var layout = StrataPadLayout.automatic(Set(StrataPadLayout.Part.allCases))
    @State private var pictures: [StrataPadLayout.Part: UIImage] = [:]
    @State private var ready = false
    private var shown: Set<StrataPadLayout.Part> { StrataPads.commonParts }
    var body: some View {
        ZStack {
            if ready {
                StrataPadEditor(app: app, key: key, artwork: artwork, shown: shown, layout: $layout, pictures: $pictures,
                                save: { layout = StrataPads.save(layout, parts: shown, for: key) }, close: close)
            }
        }
        .onAppear {
            layout = StrataPads.load(key) ?? StrataPads.plain()
            pictures = StrataPads.pictures(layout)
            ready = true
        }
    }
}
