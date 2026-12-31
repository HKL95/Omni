import UIKit

/// A game with Extra memory asked for a window, or a co-op controller is connected. Extra memory works only inside
/// Omni, where there is no window and no controller link, so this asks how to open it.
@available(iOS 16.0, *)
@MainActor enum StrataExtraMemoryWindow {
    /// true: without Extra memory, this time. false: full screen, with Extra memory. nil: cancelled.
    static func ask(name: String, controller: Bool) async -> Bool? {
        await withCheckedContinuation { continuation in
            var answered = false
            func finish(_ value: Bool?) {
                guard !answered else { return }
                answered = true
                continuation.resume(returning: value)
            }
            let message = controller
                ? "With Extra memory the game runs inside Omni, which disconnects the co-op controller. Its setting stays the same either way."
                : "Extra memory works only when the game runs full screen inside Omni. Its setting stays the same either way."
            let alert = UIAlertController(title: "\(name) uses Extra memory", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: controller ? "Keep the controller, this time" : "Window without it, this time", style: .default) { _ in finish(true) })
            alert.addAction(UIAlertAction(title: "Full screen with Extra memory", style: .default) { _ in finish(false) })
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in finish(nil) })
            MultitaskDockManager.shared.show(alert)
        }
    }
}
