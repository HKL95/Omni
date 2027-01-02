import SwiftUI

/// Changes a whole card of buttons at once. Each can still be changed by itself afterwards.
struct StrataPadGroupPage: View {
    let title: String
    let parts: [StrataPadLayout.Part]
    @Binding var layout: StrataPadLayout
    @Binding var pictures: [StrataPadLayout.Part: UIImage]
    let save: () -> Void
    private var buttons: Bool { parts.allSatisfy(\.isButton) }
    private var sticks: Bool { parts.allSatisfy { $0 == .leftStick || $0 == .rightStick } }
    private var first: StrataPadLayout.Part { parts[0] }
    /// The pairs inside this card that can be kept looking alike.
    private var families: [[StrataPadLayout.Part]] { StrataPadLayout.families.filter { family in family.allSatisfy(parts.contains) } }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    Spacer()
                    ForEach(parts, id: \.self) { part in
                        let size = layout.size(part)
                        StrataPadPartView(part: part, layout: layout, scale: 46 / max(size.width, size.height), picture: pictures[part])
                    }
                    Spacer()
                }.padding(.vertical, 10)
                Toggle("On screen", isOn: Binding(get: { parts.contains { layout.shows($0) } }, set: { on in for part in parts { layout.show(part, on) }; save() }))
            }
            Section("All of them") {
                if buttons {
                    StrataPicker("Shape", selection: Binding(get: { layout.outlines[first] ?? .auto }, set: { value in apply { layout.outlines[$0] = value == .auto ? nil : value }; save() }), options: StrataPadLayout.Outline.allCases) { $0.title }
                    slider("Width", value: { layout.widths[first] ?? 1 }, range: StrataPadLayout.stretchRange) { value in apply { layout.widths[$0] = value } }
                    slider("Height", value: { layout.heights[first] ?? 1 }, range: StrataPadLayout.stretchRange) { value in apply { layout.heights[$0] = value } }
                }
                if sticks {
                    StrataPicker("Stick style", selection: Binding(get: { layout.stickLooks[first] ?? .classic }, set: { value in apply { layout.stickLooks[$0] = value == .classic ? nil : value }; save() }), options: StrataPadLayout.StickLook.allCases) { $0.title }
                    slider("Middle size", value: { layout.knobs[first] ?? 0.46 }, range: StrataPadLayout.knobRange) { value in apply { layout.knobs[$0] = value } }
                }
                slider("Size", value: { layout.landscape[first]?.scale ?? 1 }, range: 0.5...2) { value in
                    apply { layout.landscape[$0]?.scale = value; layout.portrait[$0]?.scale = value }
                }
                slider("Solidness", value: { layout.alphas[first] ?? 1 }, range: 0.15...1) { value in apply { layout.alphas[$0] = value } }
                if !parts.contains(.dpad) {
                    StrataPicker("Colour", selection: Binding(get: { layout.hues[first] ?? "" }, set: { value in apply { layout.hues[$0] = value.isEmpty ? nil : value }; save() }), options: [""] + StrataPadLayout.colorNames) { $0.isEmpty ? "Usual" : $0.capitalized }
                }
            }
            if !families.isEmpty {
                Section {
                    ForEach(families, id: \.self) { family in
                        Toggle(family.map { StrataPadLayout.name($0, layout.style) }.joined(separator: ", ") + " stay alike", isOn: Binding(
                            get: { layout.matched.contains(family[0].rawValue) },
                            set: { on in
                                if on { layout.matched.insert(family[0].rawValue); layout.spread(family[0]); pictures = StrataPads.pictures(layout) }
                                else { layout.matched.remove(family[0].rawValue) }
                                layout.custom = true; save()
                            }))
                    }
                } footer: { Text("While on, changing one of them changes its partner too, pictures included.") }
            }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .onDisappear(perform: save)
    }
    private func apply(_ change: (StrataPadLayout.Part) -> Void) {
        for part in parts { change(part) }
        layout.custom = true
    }
    private func slider(_ title: String, value: @escaping () -> Double, range: ClosedRange<Double>, set: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(title)
            Slider(value: Binding(get: value, set: set), in: range) { began in if !began { save() } }.accessibilityLabel(title)
        }
    }
}
