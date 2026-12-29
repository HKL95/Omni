import SwiftUI
import UIKit
import GameController

/// A game on a TV or monitor, by cable or AirPlay, at the display's own shape instead of a mirrored iPhone.
///
/// A display takes no touches, so a game moves there only while a controller is connected; without one iOS mirrors the iPhone.
/// Only the place where Omni shows the game changes, and its size, like when its window is resized.
@available(iOS 16.0, *)
@MainActor @objc final class StrataGameDisplay: NSObject {
    @objc static let shared = StrataGameDisplay()
    static let key = "StrataExternalGames"
    private weak var game: DecoratedAppSceneViewController?
    private var window: UIWindow?
    /// "Show on iPhone" was tapped in this game.
    private weak var onPhone: DecoratedAppSceneViewController?

    var showing: Bool { window != nil }
    /// The game to show, if there is one in front that can go there.
    var wanted: DecoratedAppSceneViewController? {
        guard let front = MultitaskDockManager.shared.gameInFront, front !== onPhone, !front.isClosing, !front.isLeaving, !front.inCorner,
              !front.guestOrientationMask.intersection(.landscape).isEmpty,
              LCUtils.appGroupUserDefault.object(forKey: Self.key) as? Bool ?? true,
              GCController.controllers().contains(where: { $0.extendedGamepad != nil }) else { return nil }
        return front
    }
    /// Takes the game back when it was left, or its controller is gone.
    func check(enabled: Bool) {
        guard showing else { return }
        if !enabled || game == nil || wanted !== game { bringBack() }
    }
    func show(_ front: DecoratedAppSceneViewController, on scene: UIWindowScene) {
        let room = scene.coordinateSpace.bounds
        if showing {
            // The display's size can change after it is connected.
            if game === front, window?.bounds.size == room.size { return }
            bringBack()
        }
        StrataExternalDisplay.shared.sharpen(scene.screen)
        scene.screen.overscanCompensation = .none
        let stage = UIViewController()
        stage.view.backgroundColor = .black
        let next = UIWindow(windowScene: scene)
        next.rootViewController = stage
        next.accessibilityIdentifier = "strata.externalCover"
        next.frame = scene.coordinateSpace.bounds
        next.isHidden = false
        next.layoutIfNeeded()
        guard front.show(onDisplay: stage.view) else { next.isHidden = true; return }
        game = front
        window = next
        UIApplication.shared.isIdleTimerDisabled = true
    }
    private func bringBack() {
        guard let old = window else { return }
        game?.backFromDisplay()
        game = nil
        window = nil
        old.isHidden = true
        UIApplication.shared.isIdleTimerDisabled = false
        StrataExternalDisplay.shared.resetScreen()
    }
    /// Not for good when Omni itself gave the display up, as after "Show on iPhone".
    func unplugged(forGood: Bool) { if forGood { onPhone = nil }; bringBack() }
    @objc func showOnPhone() { onPhone = game; bringBack(); StrataExternalDisplay.shared.follow() }
}
