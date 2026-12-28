import SwiftUI

/// One button, drawn as the game's on-screen controller draws it.
struct StrataPadPartView: View {
    let part: StrataPadLayout.Part
    let layout: StrataPadLayout
    let scale: Double
    var picture: UIImage?
    var chosen = false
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
            if part == .dpad, picture == nil { StrataPadCross(cross: layout.cross, side: size.width, chosen: chosen) }
            else {
                Capsule().fill(Color.black.opacity(bare ? 0 : 0.45))
                face
                Capsule().strokeBorder(chosen ? Color.yellow : tint.opacity(0.75), lineWidth: chosen ? 3 : bare ? 0 : 1.5)
            }
        }.frame(width: size.width, height: size.height).contentShape(Rectangle())
    }
    @ViewBuilder private var face: some View {
        let text = layout.face(part)
        if let picture {
            let side = isStick ? size.width * 0.44 : size.width, tall = isStick ? side : size.height
            Image(uiImage: picture).resizable().scaledToFill().frame(width: side, height: tall).clipShape(Capsule())
        } else if isStick {
            Circle().fill(Color.white.opacity(0.7)).frame(width: size.width * 0.44, height: size.width * 0.44)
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
    private static var room: CGSize { let size = UIScreen.main.bounds.size; return CGSize(width: max(size.width, size.height), height: min(size.width, size.height)) }
    var body: some View {
        GeometryReader { geo in
            let room = Self.room, factor = geo.size.width / room.width
            ZStack {
                ForEach(StrataPadLayout.Part.allCases, id: \.self) { part in
                    if let place = layout.landscape[part], !place.hidden {
                        StrataPadPartView(part: part, layout: layout, scale: place.scale, picture: pictures[part]).position(x: place.x * room.width, y: place.y * room.height)
                    }
                }
            }.frame(width: room.width, height: room.height).scaleEffect(factor, anchor: .topLeading)
        }.aspectRatio(Self.room.width / Self.room.height, contentMode: .fit).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Arranges the controller at full size. Turning the iPhone arranges the other orientation.
struct StrataPadEditor: View {
    let app: LCAppModel
    let artwork: LiveBoardArtworkStore
    let shown: Set<StrataPadLayout.Part>
    @Binding var layout: StrataPadLayout
    @Binding var pictures: [StrataPadLayout.Part: UIImage]
    let save: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: StrataPadLayout.Part?
    @State private var past: [StrataPadLayout] = []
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
        .sheet(isPresented: $details) {
            if let chosen {
                NavigationView {
                    StrataPadPartPage(part: chosen, layout: $layout, pictures: $pictures, key: liveBoardAppKey(app), save: save)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { details = false } } }
                }.navigationViewStyle(.stack).preferredColorScheme(.dark).strataControllerPanel()
            }
        }
    }
    private func canvas(_ size: CGSize, safe: EdgeInsets) -> some View {
        let wide = size.width > size.height
        return ZStack {
            backdrop(size, wide: wide).onTapGesture { chosen = nil }
            lines(size)
            ForEach(StrataPadLayout.Part.allCases, id: \.self) { part in
                if let place = layout.places(wide)[part] { control(part, place, size: size, safe: safe, wide: wide) }
            }
            panel(size, wide: wide).position(x: size.width / 2, y: wide ? size.height * 0.5 : size.height * 0.24)
        }.frame(width: size.width, height: size.height)
    }
    @ViewBuilder private func backdrop(_ size: CGSize, wide: Bool) -> some View {
        let key = liveBoardAppKey(app)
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
    private func control(_ part: StrataPadLayout.Part, _ place: StrataPadLayout.Place, size: CGSize, safe: EdgeInsets, wide: Bool) -> some View {
        let picked = chosen.map { $0 == part || layout.mates($0).contains(part) } ?? false
        return StrataPadPartView(part: part, layout: layout, scale: place.scale, picture: pictures[part], chosen: picked)
            .opacity(place.hidden ? 0.22 : max(0.6, layout.opacity))
            .position(spot(part, place, size, safe))
            .gesture(drag(part, size: size, wide: wide))
            .onTapGesture { chosen = part }
            .accessibilityLabel(StrataPadLayout.name(part, layout.style)).accessibilityAddTraits(.isButton)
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
    private func remember() { past.append(layout); if past.count > 40 { past.removeFirst() } }
    private func change(_ work: () -> Void) { remember(); work(); save() }

    // MARK: The panel in the middle
    private func panel(_ size: CGSize, wide: Bool) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                tool("arrow.uturn.backward", "Undo") { if let last = past.popLast() { layout = last; save() } }.disabled(past.isEmpty).opacity(past.isEmpty ? 0.35 : 1)
                tool("link", "Move groups together", on: layout.linked) { layout.linked.toggle(); save() }
                tool("circle.grid.cross", "Align the four buttons") { change { layout.align(wide: wide, room: (width: Double(size.width), height: Double(size.height))) } }
                tool("arrow.left.arrow.right", "Swap left and right") { change { layout.flip(wide: wide) } }
                tool("arrow.counterclockwise", "Reset this side") { change { layout.reset(wide: wide, shown, StrataPads.screen) }; chosen = nil }
                tool("checkmark", "Done", tint: .yellow) { save(); dismiss() }
            }
            if let chosen, let place = layout.places(wide)[chosen] { choice(chosen, place, wide: wide) }
            else { Text(wide ? "Drag to move · tap for more" : "Drag to move · turn for landscape").font(.caption).foregroundStyle(.secondary) }
        }
        .padding(10).frame(width: min(290, size.width - 24))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    private func choice(_ part: StrataPadLayout.Part, _ place: StrataPadLayout.Place, wide: Bool) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(StrataPadLayout.name(part, layout.style)).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 4)
                if StrataPadLayout.twin(part) != nil { tool("rectangle.split.2x1", "Same on the other side") { change { layout.mirror(part, wide: wide) } } }
                tool(place.hidden ? "eye.slash" : "eye", "Show or hide") { change { layout.change(wide, part) { $0.hidden.toggle() } } }
                tool("slider.horizontal.3", "More") { details = true }
            }
            HStack(spacing: 8) {
                Image(systemName: "minus.magnifyingglass").foregroundStyle(.secondary)
                Slider(value: Binding(get: { place.scale }, set: { layout.resize(part, to: $0, wide: wide) }), in: 0.5...2) { began in if began { remember() } else { save() } }
                Image(systemName: "plus.magnifyingglass").foregroundStyle(.secondary)
            }.font(.footnote)
        }
    }
    private func tool(_ symbol: String, _ label: String, on: Bool = false, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(tint).frame(width: 40, height: 36)
                .background(Color.white.opacity(on ? 0.25 : 0), in: Capsule()).contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityLabel(label)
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
    private var isButton: Bool { ![.leftStick, .rightStick, .dpad].contains(part) }
    private var buttons: [StrataPadLayout.Part] { StrataPadLayout.Part.allCases.filter { ![.leftStick, .rightStick, .dpad].contains($0) } }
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
            if isButton {
                Section {
                    StrataPicker("Works as", selection: Binding(get: { layout.sends[part] ?? part }, set: { layout.sends[part] = $0 == part ? nil : $0; layout.custom = true; save() }), options: buttons) { StrataPadLayout.name($0, layout.style) }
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
