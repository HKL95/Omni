import UIKit

/// A game with Extra memory asked for a window. Extra memory works only inside Omni, so this asks how to open it.
@available(iOS 16.0, *)
@MainActor enum StrataExtraMemoryWindow {
    /// true: a window, without Extra memory this time. false: full screen, with Extra memory. nil: cancelled.
    static func ask(name: String) async -> Bool? {
        await withCheckedContinuation { continuation in
            var answered = false
            func finish(_ value: Bool?) {
                guard !answered else { return }
                answered = true
                continuation.resume(returning: value)
            }
            let alert = UIAlertController(title: "\(name) uses Extra memory",
                                          message: "Extra memory works only when the game runs full screen inside Omni. Its setting stays the same either way.",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Window without it, this time", style: .default) { _ in finish(true) })
            alert.addAction(UIAlertAction(title: "Full screen with Extra memory", style: .default) { _ in finish(false) })
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in finish(nil) })
            MultitaskDockManager.shared.show(alert)
        }
    }
}
