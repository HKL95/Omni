import SwiftUI

/// Settings › Game performance: every game with what is on for it.
struct StrataPerformanceList: View {
    let apps: [LCAppModel]
    var body: some View {
        Form {
            ForEach(apps.filter(StrataPerformance.supports), id: \.self) { app in
                NavigationLink { StrataPerformanceView(app: app) } label: {
                    HStack { Text(verbatim: LiveBoardAppCustomization.shared.name(app)).lineLimit(1); Spacer(minLength: 8); StrataPerformanceIcons(app: app) }
                }
            }
        }.navigationTitle("Game performance").navigationBarTitleDisplayMode(.inline)
    }
}

/// How frame generation works for one game, and what it last measured.
struct StrataFrameGenAppOptions: View {
    let app: LCAppModel
    @AppStorage("StrataFrameGenApps", store: LCUtils.appGroupUserDefault) private var saved = "{}"
    @State private var sample: [String: Any] = [:]
    private var all: [String: [String: String]] { (try? JSONDecoder().decode([String: [String: String]].self, from: Data(saved.utf8))) ?? [:] }
    private var key: String { liveBoardAppKey(app) }
    var body: some View {
        Form {
            Section("Frame generation") {
                Picker("Mode", selection: Binding(get: { all[key]?["mode"] ?? "off" }, set: { set("mode", $0) })) {
                    Text("Off").tag("off"); Text("Automatic, up to 4×").tag("4x"); Text("Up to 3×").tag("3x"); Text("2×").tag("2x"); Text("Benchmark").tag("benchmark")
                }
                Picker("Game frame rate", selection: Binding(get: { all[key]?["sourceFPS"] ?? "0" }, set: { set("sourceFPS", $0) })) {
                    Text("Use game setting").tag("0")
                    Text("30 FPS").tag("30"); Text("40 FPS").tag("40"); Text("45 FPS").tag("45"); Text("60 FPS").tag("60"); Text("120 FPS").tag("120")
                }
                Toggle("Show frame rate in the game", isOn: Binding(get: { all[key]?["hud"] == "1" }, set: { set("hud", $0 ? "1" : "0") }))
                Text("Never more than the screen can show: a 60 FPS game gets 2× at 120 Hz. Adds a little delay.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Latest measurement") {
                if let status = sample["status"] as? String {
                    Text(status)
                    Text("Native GPU: \(number("nativeGPUFPS")) FPS\nGenerated GPU: \(number("generatedGPUFPS")) FPS\nComputed total: \(number("computedFPS")) FPS\nPresented: \(number("presentedFPS")) FPS")
                        .font(.system(.footnote, design: .monospaced))
                    if let stamp = sample["sampledAt"] as? Double { Text(Date(timeIntervalSince1970: stamp), style: .relative).font(.caption).foregroundStyle(.secondary) }
                } else { Text("Start a game with this on to measure.").foregroundStyle(.secondary) }
            }
            Section { Link("MetalFG — upstream project", destination: URL(string: "https://github.com/dnullptr/MetalFG")!) }
        }
        .navigationTitle("Frame Generation").navigationBarTitleDisplayMode(.inline)
        .task {
            while !Task.isCancelled {
                if let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: LCSharedUtils.appGroupID() ?? ""),
                   let data = try? Data(contentsOf: root.appendingPathComponent("Library/StrataFrameGen/latest.json")),
                   let report = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { sample = report }
                do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
            }
        }
    }
    private func number(_ key: String) -> String { String(format: "%.1f", (sample[key] as? NSNumber)?.doubleValue ?? 0) }
    private func set(_ field: String, _ value: String) {
        var config = all; var entry = config[key] ?? [:]; entry[field] = value; config[key] = entry
        if let data = try? JSONEncoder().encode(config), let string = String(data: data, encoding: .utf8) { saved = string }
    }
}
