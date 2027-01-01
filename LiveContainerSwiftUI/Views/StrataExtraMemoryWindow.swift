import UIKit

/// A game with Extra memory asked for a window, or a co-op controller is connected. Extra memory borrows from helper
/// processes, which works only inside Omni, where there is no window, so this asks how to open it.
@available(iOS 16.0, *)
@MainActor enum StrataExtraMemoryWindow {
    enum Choice { case window, windowAlways, full }
    /// nil: cancelled.
    static func ask(name: String, controller: Bool) async -> Choice? {
        await withCheckedContinuation { continuation in
            var answered = false
            func finish(_ value: Choice?) {
                guard !answered else { return }
                answered = true
                continuation.resume(returning: value)
            }
            let message = "Extra memory only works full screen inside Omni. Only some emulators need it; a game in a window already gets iOS’s higher memory limit when Omni is signed with it."
                + (controller ? " Full screen also ends the co-op link for a moment." : "")
                + " The floating controller works either way."
            let alert = UIAlertController(title: "\(name) uses Extra memory", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Window, turn Extra memory off", style: .default) { _ in finish(.windowAlways) })
            alert.addAction(UIAlertAction(title: "Window, just this time", style: .default) { _ in finish(.window) })
            alert.addAction(UIAlertAction(title: "Full screen with Extra memory", style: .default) { _ in finish(.full) })
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in finish(nil) })
            MultitaskDockManager.shared.show(alert)
        }
    }
}
