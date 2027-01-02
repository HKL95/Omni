import SwiftUI

/// The macro buttons of one game: what each has recorded, how it plays, and recordings kept as presets.
struct StrataMacroPage: View {
    let game: String
    @Binding var layout: StrataPadLayout
    let save: () -> Void
    static let slotsKey = "StrataMacroSlots", presetsKey = "StrataMacroPresets"
    @State private var slots: [String: [String: Any]] = [:]
    @State private var presets: [String: [String: Any]] = [:]
    @State private var naming: String?
    @State private var name = ""

    var body: some View {
        Form {
            Section {
                Text("In the game, tap an empty macro button to record, and tap again to stop. Tap it to play, and again to stop. Hold it to record anew. A keyboard key can do the same.").font(.footnote)
            } footer: { Text("Some online games forbid repeated automatic input.") }
            ForEach(StrataPadLayout.Part.macroButtons, id: \.self) { part in section(part) }
            if !presets.isEmpty {
                Section("Saved recordings") {
                    ForEach(presets.keys.sorted(), id: \.self) { title in
                        HStack { Text(title); Spacer(); Text(about(presets[title])).font(.caption).foregroundStyle(.secondary) }
                            .swipeActions { Button(role: .destructive) { presets[title] = nil; keep() } label: { Label("Delete", systemImage: "trash") } }
                    }
                }
            }
        }
        .navigationTitle("Macro buttons").navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .alert("Name this recording", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Name", text: $name)
            Button("Save") {
                if let slot = naming, var preset = slots[slot] {
                    let title = name.trimmingCharacters(in: .whitespaces)
                    preset = preset.filter { $0.key == "frames" || $0.key == "length" }
                    presets[title.isEmpty ? "Recording \(presets.count + 1)" : String(title.prefix(30))] = preset
                    keep()
                }
                naming = nil
            }
            Button("Cancel", role: .cancel) { naming = nil }
        }
    }
    private func about(_ recording: [String: Any]?) -> String {
        guard let frames = recording?["frames"] as? [[Int]], !frames.isEmpty else { return "Empty" }
        return String(format: "%.1f s", Double(recording?["length"] as? Int ?? 0) / 1000)
    }
    @ViewBuilder private func section(_ part: StrataPadLayout.Part) -> some View {
        let id = part.rawValue, slot = slots[id] ?? [:], recorded = !((slot["frames"] as? [[Int]]) ?? []).isEmpty
        let shown = layout.shows(part)
        Section {
            Toggle("On screen", isOn: Binding(get: { shown }, set: { layout.show(part, $0); save() }))
            HStack { Text("Recording"); Spacer(); Text(about(slot)).foregroundStyle(.secondary) }
            if recorded || shown {
                Toggle("Repeat until tapped", isOn: Binding(get: { slot["loop"] as? Bool ?? true }, set: { set(id, "loop", $0) }))
                if slot["loop"] as? Bool ?? true {
                    Stepper("Pause between: \(String(format: "%.1f", slot["delay"] as? Double ?? 0.5)) s", value: Binding(get: { slot["delay"] as? Double ?? 0.5 }, set: { set(id, "delay", $0) }), in: 0...60, step: 0.5)
                    StrataPicker("Screen while repeating", selection: Binding(get: { slot["screen"] as? Int ?? 0 }, set: { set(id, "screen", $0) }), options: [0, 1, 2]) { $0 == 0 ? "As usual" : $0 == 1 ? "Dimmed" : "Black" }
                }
            }
            if !presets.isEmpty {
                Menu {
                    ForEach(presets.keys.sorted(), id: \.self) { title in
                        Button(title) { var next = slot; next["frames"] = presets[title]?["frames"]; next["length"] = presets[title]?["length"]; slots[id] = next; keep(); layout.show(part, true); save() }
                    }
                } label: { Label("Use a saved recording", systemImage: "square.stack") }
            }
            if recorded {
                Button { name = ""; naming = id } label: { Label("Save recording", systemImage: "square.and.arrow.down") }
                Button(role: .destructive) { slots[id]?["frames"] = nil; slots[id]?["length"] = nil; keep() } label: { Label("Clear", systemImage: "trash") }
            }
        } header: { Text(part.title) }
    }
    private func set(_ slot: String, _ key: String, _ value: Any) {
        var next = slots[slot] ?? [:]
        next[key] = value
        slots[slot] = next
        keep()
    }
    private var store: UserDefaults { LCUtils.appGroupUserDefault }
    private func load() {
        slots = (store.dictionary(forKey: Self.slotsKey)?[game] as? [String: [String: Any]]) ?? [:]
        presets = (store.dictionary(forKey: Self.presetsKey) as? [String: [String: Any]]) ?? [:]
    }
    private func keep() {
        var all = store.dictionary(forKey: Self.slotsKey) ?? [:]
        all[game] = slots
        store.set(all, forKey: Self.slotsKey)
        store.set(presets, forKey: Self.presetsKey)
    }
}
