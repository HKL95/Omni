import SwiftUI

/// Omni's tools, for the Tool widget. The page left of the first Home page shows ordinary widgets,
/// so everything in the widget gallery works there and on every other page.
enum StrataToolsPage {
    struct Tool: Identifiable {
        let id: String
        let title: String
        let detail: String
        let symbol: String
        var disabled = false
        let action: () -> Void
    }
    /// What an earlier version showed there, as widgets.
    static func widgets(available: [String]) -> [LiveBoardHomeLayout.Widget] {
        let store = LCUtils.appGroupUserDefault
        func flags(_ key: String) -> [String: Bool] { (try? JSONDecoder().decode([String: Bool].self, from: Data((store.string(forKey: key) ?? "").utf8))) ?? [:] }
        let wide = flags("StrataToolWidths"), glass = flags("StrataToolStyles")
        let shown = StrataToolsLayout(saved: store.string(forKey: "StrataToolsLayout") ?? "").visible(available: available.filter { $0 != "external" })
        let status = LiveBoardHomeLayout.Widget(kind: .status, size: .medium, appearance: .glass)
        return [status] + shown.map { id in
            LiveBoardHomeLayout.Widget(kind: .tool, size: wide[id] == true ? .medium : .small, appearance: glass[id] ?? true ? .glass : .gradient, option: id)
        }
    }
}
