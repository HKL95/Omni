import SwiftUI
import UIKit

/// How Strata's own full-screen interfaces rotate. Apps keep their own rotation.
enum StrataRotation: String, CaseIterable, Identifiable {
    case automatic, landscape, portrait
    static let key = "StrataRotation"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .landscape: return "Landscape"
        case .portrait: return "Portrait"
        }
    }
    var mask: UIInterfaceOrientationMask {
        switch self {
        case .automatic: return .allButUpsideDown
        case .landscape: return .landscape
        case .portrait: return .portrait
        }
    }
}

@MainActor enum LiveBoardOrientation {
    static var mask: UIInterfaceOrientationMask = .allButUpsideDown
    static var owner: UUID?
    /// While an app is opening, its rotation must not switch interfaces behind it.
    static var openingUntil = Date.distantPast
    static var opening: Bool { Date() < openingUntil }
    static func allows(_ mask: UIInterfaceOrientationMask, _ orientation: UIInterfaceOrientation) -> Bool {
        switch orientation {
        case .portrait: return mask.contains(.portrait)
        case .portraitUpsideDown: return mask.contains(.portraitUpsideDown)
        case .landscapeLeft: return mask.contains(.landscapeLeft)
        case .landscapeRight: return mask.contains(.landscapeRight)
        default: return true
        }
    }
    /// What the interface on screen allows, also while a game decides the rotation.
    static var own: UIInterfaceOrientationMask = .allButUpsideDown
    private static var before: StrataTurn.Stand?
    /// For a moment after a game left, the screen is asked to stand as the iPhone is held.
    private static var returningUntil = Date.distantPast
    static var returning: Bool { Date() < returningUntil }
    private static var launcherScene: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.session.role == .windowApplication && $0.activationState != .unattached }
    }
    private static func stand(_ scene: UIWindowScene) -> StrataTurn.Stand? {
        let screen: StrataTurn.Side
        switch scene.interfaceOrientation {
        case .portrait: screen = .portrait
        case .landscapeLeft: screen = .left
        case .landscapeRight: screen = .right
        default: return nil
        }
        // Turning the iPhone to the left puts the screen's content to the right.
        let held: StrataTurn.Side?
        switch UIDevice.current.orientation {
        case .portrait: held = .portrait
        case .landscapeLeft: held = .right
        case .landscapeRight: held = .left
        default: held = nil
        }
        return .init(screen: screen, held: held)
    }
    /// Before a game takes the screen.
    static func remember() { if let scene = launcherScene, let now = stand(scene) { before = now } }
    static func turn(_ scene: UIWindowScene, allowed mask: UIInterfaceOrientationMask) -> UIInterfaceOrientationMask? {
        guard UIDevice.current.userInterfaceIdiom == .phone, let now = stand(scene) else { return nil }
        var allowed: Set<StrataTurn.Side> = []
        if mask.contains(.portrait) { allowed.insert(.portrait) }
        if mask.contains(.landscapeLeft) { allowed.insert(.left) }
        if mask.contains(.landscapeRight) { allowed.insert(.right) }
        switch StrataTurn.target(now: now, before: before, allowed: allowed) {
        case .portrait: return .portrait
        case .left: return .landscapeLeft
        case .right: return .landscapeRight
        case nil: return nil
        }
    }
    static var turnsOnReturn: Bool { launcherScene.map { turn($0, allowed: own) != nil } ?? false }
    static func comeBack() {
        if #available(iOS 16.0, *), MultitaskDockManager.immersiveOrientationActive { return }
        openingUntil = .distantPast
        returningUntil = Date().addingTimeInterval(2.5)
        apply(own, window: launcherScene?.windows.first { $0.isKeyWindow } ?? launcherScene?.windows.first)
    }
    /// No game covers the screen: back to what the interface allows, standing as the iPhone is held.
    static func settle(window: UIWindow?) {
        apply(own, window: window)
        guard #available(iOS 16.0, *), UIDevice.current.userInterfaceIdiom == .phone, let scene = window?.windowScene,
              scene.session.role == .windowApplication, scene.interfaceOrientation.isLandscape, own.contains(.portrait),
              UIDevice.current.orientation == .portrait else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
    }
    static func apply(_ next: UIInterfaceOrientationMask, window: UIWindow?) {
        let changed = mask != next
        mask = next
        // The external display has no rotation of its own.
        guard let scene = window?.windowScene, scene.session.role == .windowApplication else { return }
        if #available(iOS 16.0, *) {
            // Always report the change: an app that just closed may have left another rotation behind.
            var controller = window?.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
            if returning, let side = turn(scene, allowed: next) {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: side)) { _ in }
                return
            }
            guard changed || !allows(next, scene.interfaceOrientation) else { return }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: next)) { _ in }
        } else { UIViewController.attemptRotationToDeviceOrientation() }
    }
    /// Lets the screen rotate freely. `opening` when an app is about to appear; changing interface is not that.
    static func release(window: UIWindow?, opening: Bool = false) {
        owner = nil
        if opening { remember() }
        if opening { openingUntil = Date().addingTimeInterval(6) }
        apply(.allButUpsideDown, window: window)
    }
}

/// Holds the rotation for the interface it sits in, and asks again whenever Strata comes back: opening an
/// app releases the rotation, and iOS ignores requests made while the app is still closing.
struct LiveBoardOrientationLock: UIViewRepresentable {
    let mask: UIInterfaceOrientationMask
    final class WindowObserver: UIView {
        let token = UUID()
        var requestedMask: UIInterfaceOrientationMask?
        private var observers: [NSObjectProtocol] = []
        private var checking = false

        func apply() {
            guard let window, let requestedMask else { return }
            LiveBoardOrientation.owner = token
            LiveBoardOrientation.own = requestedMask
            LiveBoardOrientation.apply(requestedMask, window: window)
        }
        /// Applies now, then checks a few times that iOS really rotated.
        func applyUntilSettled(attempts: Int = 8) {
            guard window != nil, let requestedMask else { return }
            if !appIsOpen { apply() }
            guard attempts > 0, !checking else { return }
            checking = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self else { return }
                self.checking = false
                guard let scene = self.window?.windowScene, scene.session.role == .windowApplication else { return }
                if self.appIsOpen || !LiveBoardOrientation.allows(requestedMask, scene.interfaceOrientation)
                    || LiveBoardOrientation.returning && LiveBoardOrientation.turn(scene, allowed: requestedMask) != nil {
                    self.applyUntilSettled(attempts: attempts - 1)
                }
            }
        }
        private var appIsOpen: Bool {
            if #available(iOS 16.0, *) { return MultitaskDockManager.immersiveOrientationActive }
            return false
        }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers = []
            guard window != nil else { return }
            for name in [UIApplication.didBecomeActiveNotification, LiveBoardControllerInput.resumeNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.applyUntilSettled() }
                })
            }
            applyUntilSettled()
        }
    }
    func makeUIView(context: Context) -> WindowObserver { WindowObserver() }
    func updateUIView(_ view: WindowObserver, context: Context) {
        guard view.requestedMask != mask else { return }
        view.requestedMask = mask
        DispatchQueue.main.async { [weak view] in view?.applyUntilSettled() }
    }
    static func dismantleUIView(_ view: WindowObserver, coordinator: ()) {
        guard LiveBoardOrientation.owner == view.token else { return }
        LiveBoardOrientation.release(window: view.window)
    }
}
/// The rotation chosen in Settings. `free` lets an app that is opening pick its own.
struct StrataRotationLock: View {
    var free = false
    @AppStorage(StrataRotation.key, store: LCUtils.appGroupUserDefault) private var rotation = StrataRotation.automatic
    var body: some View { LiveBoardOrientationLock(mask: free ? .allButUpsideDown : rotation.mask) }
}
struct StrataRotationPicker: View {
    @AppStorage(StrataRotation.key, store: LCUtils.appGroupUserDefault) private var rotation = StrataRotation.automatic
    var body: some View {
        StrataPicker("Screen rotation", selection: $rotation, options: StrataRotation.allCases) { $0.title }
            .accessibilityIdentifier("strata.rotation")
    }
}

extension UIScreen {
    /// The launcher window's present size, wherever it is shown.
    @MainActor static var strataLauncherSize: CGSize? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return (windows.first { $0.isKeyWindow && $0.windowLevel == .normal } ?? windows.first { $0.windowLevel == .normal && $0.bounds.width > 100 })?.bounds.size
    }
}
