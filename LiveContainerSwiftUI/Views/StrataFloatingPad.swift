import GameController
import SwiftUI
import UIKit

/// The floating controller: a water drop in a corner that opens one on-screen controller for whichever game is in front.
/// The controller stays where it is while the game windows move about. Each game hears it through LiveContainer/StrataTouchPad.m.
@available(iOS 16.0, *)
@MainActor final class StrataFloatingPad {
    static let shared = StrataFloatingPad()
    static let key = "StrataSharedPad", openKey = "StrataSharedPadOpen", dropKey = "StrataSharedPadDrop", layoutKey = "builtin:floating"
    private static var defaults: UserDefaults { LCUtils.appGroupUserDefault }

    private var timer: Timer?
    private var view: StrataFloatingPadView?
    /// The games spoken to, by process number.
    private var files: [Int32: UnsafeMutableRawPointer] = [:]
    private var target: Int32 = 0
    private var cleared = false
    private var watching = false

    /// Called when games open or close. Looks on by itself from then on, until none is open.
    func update() {
        guard !MultitaskDockManager.shared.apps.isEmpty else { stop(); return }
        guard timer == nil else { return }
        watch()
        let timer = Timer(timeInterval: 0.2, repeats: true) { _ in MainActor.assumeIsolated { StrataFloatingPad.shared.look() } }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    private func stop() {
        timer?.invalidate(); timer = nil
        hide()
        for map in files.values { StrataSharedPadUnmap(map) }
        files = [:]
    }
    private func watch() {
        guard !watching else { return }
        watching = true
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { StrataFloatingPad.shared.view?.releaseAll() }
        }
    }
    private func look() {
        let manager = MultitaskDockManager.shared
        // With a real controller in hand there is nothing to draw.
        let real = GCController.controllers().contains { !$0.isSnapshot && $0.vendorName != "Apple Touch Controller" }
        guard Self.defaults.bool(forKey: Self.key), !real, let front = manager.gameInFront, front.appSceneVC?.isAppRunning == true,
              let window = manager.keyWindow else { hide(); return }
        let view = self.view ?? StrataFloatingPadView(owner: self)
        self.view = view
        if view.superview !== window { view.frame = window.bounds; window.addSubview(view) }
        // Above windows, full-screen games and sheets.
        else if window.subviews.last !== view { window.bringSubviewToFront(view) }
        let pid = front.appSceneVC.pid
        if pid != target {
            release(target)
            target = pid
            if view.open { view.releaseAll(); send(view.state); view.point(out: front.view) }
        }
        view.show(games: manager.apps.filter { $0.view != nil }, front: front.gameUUID ?? "")
    }
    private func hide() {
        guard let view else { return }
        view.releaseAll()
        // Its games get their own controls back.
        for pid in Array(files.keys) { push(pid, .init()) }
        view.removeFromSuperview()
        self.view = nil
        target = 0
    }
    private static var folder: URL? { LCSharedUtils.appGroupPath()?.appendingPathComponent("Library/StrataShared", isDirectory: true) }
    private func file(_ pid: Int32) -> UnsafeMutableRawPointer? {
        if let map = files[pid] { return map }
        guard pid > 0, let folder = Self.folder else { return nil }
        // What an earlier run left behind: its games have ended with it.
        if !cleared { cleared = true; try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let map = StrataSharedPadMap(folder.appendingPathComponent("pad-\(pid)").path, true)
        files[pid] = map
        return map
    }
    private func push(_ pid: Int32, _ state: StrataFloatingPadState) {
        guard let map = file(pid) else { return }
        StrataSharedPadPush(map, state.buttons, state.left.x, state.left.y, state.right.x, state.right.y)
        var name = [CChar](repeating: 0, count: 64)
        StrataSharedSignal(&name, 64, pid)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(String(cString: name) as CFString), nil, nil, true)
    }
    func send(_ state: StrataFloatingPadState) {
        guard target > 0 else { return }
        var state = state
        state.buttons |= StrataSharedActive
        push(target, state)
    }
    /// Lets go of everything in a game that is left, which keeps its controller.
    private func release(_ pid: Int32) {
        guard pid > 0, files[pid] != nil else { return }
        push(pid, .init(buttons: StrataSharedActive))
    }
    func opened(_ open: Bool) {
        Self.defaults.set(open, forKey: Self.openKey)
        if open { send(.init()) } else { for pid in Array(files.keys) { push(pid, .init()) } }
    }
    func go(to uuid: String) {
        let manager = MultitaskDockManager.shared
        view?.releaseAll()
        manager.switchTo(uuid, from: manager.gameInFront)
    }
}

struct StrataFloatingPadState {
    var buttons: UInt32 = 0
    var left = CGPoint.zero, right = CGPoint.zero
}

/// What is drawn: the controller's buttons where they stand.
@available(iOS 16.0, *)
private final class StrataFloatingPadLook: ObservableObject {
    @Published var layout = StrataPadLayout()
    @Published var spots: [StrataPadLayout.Part: (center: CGPoint, scale: Double)] = [:]
    @Published var lit: Set<StrataPadLayout.Part> = []
    @Published var push: [StrataPadLayout.Part: CGSize] = [:]
    @Published var arranging = false
}
@available(iOS 16.0, *)
private struct StrataFloatingPadArt: View {
    @ObservedObject var look: StrataFloatingPadLook
    var body: some View {
        ZStack {
            ForEach(StrataPadLayout.Part.allCases, id: \.self) { part in
                if let spot = look.spots[part] {
                    StrataPadPartView(part: part, layout: look.layout, scale: spot.scale, chosen: look.arranging, lit: look.lit.contains(part), push: look.push[part] ?? .zero)
                        .position(spot.center)
                }
            }
        }
        .opacity(look.arranging ? 0.9 : look.layout.opacity)
        .ignoresSafeArea()
    }
}

/// Over the whole screen, but only its buttons take a finger; everything beside them belongs to the games.
@available(iOS 16.0, *)
final class StrataFloatingPadView: UIView {
    private unowned let owner: StrataFloatingPad
    private let look = StrataFloatingPadLook()
    private lazy var art = UIHostingController(rootView: StrataFloatingPadArt(look: look))
    private let drop = StrataWaterDrop(), bar = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let row = UIStackView()
    /// Painted faintly under each button: iOS gives a game every touch where Omni draws nothing.
    private var pads: [StrataPadLayout.Part: UIView] = [:]
    private var holding: [UITouch: StrataPadLayout.Part] = [:]
    private var sticks: [StrataPadLayout.Part: CGPoint] = [:]
    private var dpad = CGPoint.zero
    private var games: [String] = [], front = ""
    private var size = CGSize.zero
    private let feel = UIImpactFeedbackGenerator(style: .light)
    private(set) var open = false

    init(owner: StrataFloatingPad) {
        self.owner = owner
        super.init(frame: .zero)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        isMultipleTouchEnabled = true
        look.layout = StrataPads.load(StrataFloatingPad.layoutKey) ?? Self.standard
        art.view.backgroundColor = .clear
        art.view.isUserInteractionEnabled = false
        art.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(art.view)
        bar.layer.cornerRadius = 21; bar.layer.cornerCurve = .continuous; bar.clipsToBounds = true
        StrataPlayHandle.solid(bar); bar.contentView.backgroundColor = StrataPlayHandle.trace
        row.spacing = 4; row.alignment = .center
        bar.contentView.addSubview(row)
        addSubview(bar)
        drop.tapped = { [weak self] in self?.set(open: !(self?.open ?? false)) }
        addSubview(drop)
        set(open: LCUtils.appGroupUserDefault.bool(forKey: StrataFloatingPad.openKey), quietly: true)
    }
    required init?(coder: NSCoder) { fatalError() }

    private static var shownParts: Set<StrataPadLayout.Part> { Set(StrataPadLayout.Part.allCases).subtracting([.l3, .r3]) }
    private static var standard: StrataPadLayout {
        var layout = StrataPadLayout.standard(.plain, shownParts, StrataPads.screen)
        layout.on = true
        return layout
    }

    private func set(open: Bool, quietly: Bool = false) {
        self.open = open
        if !open { releaseAll(); finishArranging() }
        art.view.isHidden = !open; bar.isHidden = !open
        drop.active = open
        setNeedsLayout()
        if !quietly { owner.opened(open) }
    }
    var state: StrataFloatingPadState {
        var state = StrataFloatingPadState()
        let bits: [StrataPadLayout.Part: Int] = [.a: StrataSharedA, .b: StrataSharedB, .x: StrataSharedX, .y: StrataSharedY, .l1: StrataSharedL1, .r1: StrataSharedR1, .l2: StrataSharedL2, .r2: StrataSharedR2, .l3: StrataSharedL3, .r3: StrataSharedR3, .menu: StrataSharedMenu, .options: StrataSharedOptions]
        for part in holding.values { if let bit = bits[part] { state.buttons |= UInt32(1) << bit } }
        if dpad.y < 0 { state.buttons |= UInt32(1) << StrataSharedUp }
        if dpad.y > 0 { state.buttons |= UInt32(1) << StrataSharedDown }
        if dpad.x < 0 { state.buttons |= UInt32(1) << StrataSharedLeft }
        if dpad.x > 0 { state.buttons |= UInt32(1) << StrataSharedRight }
        state.left = sticks[.leftStick] ?? .zero
        state.right = sticks[.rightStick] ?? .zero
        return state
    }
    private func changed() {
        look.lit = Set(holding.values.filter { $0.isButton })
        owner.send(state)
    }
    func releaseAll() {
        guard !holding.isEmpty || !sticks.isEmpty || dpad != .zero else { return }
        holding = [:]; sticks = [:]; dpad = .zero
        look.push = [:]
        changed()
    }

    // MARK: Places

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != size { size = bounds.size; releaseAll() }
        art.view.frame = bounds
        place()
        placeBar()
        drop.place(in: bounds, insets: safeAreaInsets)
        bringSubviewToFront(drop)
    }
    override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); setNeedsLayout() }
    private func place() {
        let wide = bounds.width > bounds.height, safe = safeAreaInsets
        var spots: [StrataPadLayout.Part: (center: CGPoint, scale: Double)] = [:]
        if open, bounds.width > 1, bounds.height > 1 {
            let across = Double(bounds.width), down = Double(bounds.height)
            let left = max(4.0, Double(safe.left) * 0.6), right = max(4.0, Double(safe.right) * 0.6), bottom = max(4.0, Double(safe.bottom) * 0.5)
            for (part, place) in look.layout.places(wide) where !place.hidden {
                let scale = min(2, max(0.5, place.scale)), width = part.size.width * scale, height = part.size.height * scale
                let x: Double = min(max(place.x * across, left + width / 2), across - right - width / 2)
                let y: Double = min(max(place.y * down, 4 + height / 2), down - bottom - height / 2)
                spots[part] = (CGPoint(x: x, y: y), scale)
            }
        }
        look.spots = spots
        for (part, spot) in spots {
            let pad = pads[part] ?? {
                let view = UIView()
                view.isUserInteractionEnabled = false
                view.backgroundColor = StrataPlayHandle.trace
                StrataPlayHandle.solid(view)
                insertSubview(view, belowSubview: art.view)
                pads[part] = view
                return view
            }()
            pad.bounds = CGRect(x: 0, y: 0, width: part.size.width * spot.scale + 8, height: part.size.height * spot.scale + 8)
            pad.center = spot.center
            pad.layer.cornerRadius = min(pad.bounds.width, pad.bounds.height) / 2
        }
        for (part, pad) in pads { pad.isHidden = spots[part] == nil }
    }

    // MARK: The bar: other games, and arranging

    func show(games all: [DockAppModel], front: String) {
        let ids = all.map(\.appUUID)
        guard ids != games || front != self.front else { return }
        games = ids; self.front = front
        fill(all)
    }
    private func fill(_ all: [DockAppModel]) {
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if look.arranging {
            row.addArrangedSubview(button("arrow.counterclockwise", "Reset") { [weak self] in
                guard let self else { return }
                self.look.layout = Self.standard; self.place()
            })
            row.addArrangedSubview(button("checkmark", "Done") { [weak self] in self?.finishArranging() })
        } else {
            let index = all.firstIndex { $0.appUUID == front } ?? 0
            let ids = all.map(\.appUUID)
            let step: (Int) -> Void = { [weak self] by in self?.owner.go(to: ids[(index + by + ids.count) % ids.count]) }
            if all.count > 1 { row.addArrangedSubview(button("chevron.left", "Previous game") { step(-1) }) }
            let dark = LCUtils.appGroupUserDefault.bool(forKey: "darkModeIcon")
            // The last five; the arrows reach the rest.
            for game in all.suffix(5) {
                let icon = UIButton(type: .custom, primaryAction: UIAction { [weak self] _ in self?.owner.go(to: game.appUUID) })
                icon.setImage(game.appInfo?.iconIsDarkIcon(dark) ?? UIImage(systemName: "gamecontroller.fill"), for: .normal)
                icon.tintColor = .white
                icon.imageView?.contentMode = .scaleAspectFit
                icon.contentHorizontalAlignment = .fill; icon.contentVerticalAlignment = .fill
                icon.layer.cornerRadius = 8; icon.layer.cornerCurve = .continuous; icon.clipsToBounds = true
                icon.layer.borderWidth = game.appUUID == front ? 2 : 0; icon.layer.borderColor = UIColor.systemTeal.cgColor
                icon.alpha = game.appUUID == front ? 1 : 0.55
                icon.accessibilityLabel = game.appName
                icon.widthAnchor.constraint(equalToConstant: 32).isActive = true
                icon.heightAnchor.constraint(equalToConstant: 32).isActive = true
                row.addArrangedSubview(icon)
            }
            if all.count > 1 { row.addArrangedSubview(button("chevron.right", "Next game") { step(1) }) }
            row.addArrangedSubview(button("arrow.up.and.down.and.arrow.left.and.right", "Arrange") { [weak self] in
                guard let self else { return }
                self.releaseAll(); self.look.arranging = true; self.refill()
            })
        }
        placeBar()
    }
    private func refill() { fill(MultitaskDockManager.shared.apps.filter { $0.view != nil }) }
    private func finishArranging() {
        guard look.arranging else { return }
        look.arranging = false; holding = [:]
        StrataPads.save(look.layout, parts: Self.shownParts, for: StrataFloatingPad.layoutKey)
        refill()
    }
    private func button(_ symbol: String, _ title: String, _ action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system, primaryAction: UIAction { _ in action() })
        button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)), for: .normal)
        button.tintColor = .white
        button.accessibilityLabel = title.ui
        button.widthAnchor.constraint(equalToConstant: 34).isActive = true
        button.heightAnchor.constraint(equalToConstant: 34).isActive = true
        return button
    }
    /// At the top: below the camera held upright, and below Menu and Options on the side.
    private func placeBar() {
        let fitted = row.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        bar.bounds = CGRect(x: 0, y: 0, width: fitted.width + 16, height: 42)
        bar.center = CGPoint(x: bounds.midX, y: max(safeAreaInsets.top, 6) + (bounds.width > bounds.height ? 62 : 25))
        row.frame = CGRect(x: 8, y: 4, width: fitted.width, height: 34)
    }
    /// A short glow around the window that now has the controller.
    func point(out window: UIView) {
        guard open, window.window != nil else { return }
        let glow = UIView(frame: convert(window.bounds, from: window).insetBy(dx: 1.5, dy: 1.5))
        glow.isUserInteractionEnabled = false
        glow.layer.borderWidth = 3; glow.layer.borderColor = UIColor.systemTeal.cgColor
        glow.layer.cornerRadius = max(14, window.layer.cornerRadius); glow.layer.cornerCurve = .continuous
        insertSubview(glow, at: 0)
        UIView.animate(withDuration: 0.5, delay: 0.35, options: .allowUserInteraction, animations: { glow.alpha = 0 }) { _ in glow.removeFromSuperview() }
    }

    // MARK: Touches

    private func part(at point: CGPoint, buttonsOnly: Bool = false) -> StrataPadLayout.Part? {
        var best: StrataPadLayout.Part?, nearest = CGFloat.greatestFiniteMagnitude
        for (part, spot) in look.spots where !buttonsOnly || part.isButton {
            let width = part.size.width * spot.scale + 14, height = part.size.height * spot.scale + 14
            let area = CGRect(x: spot.center.x - width / 2, y: spot.center.y - height / 2, width: width, height: height)
            let distance = hypot(point.x - spot.center.x, point.y - spot.center.y)
            if area.contains(point), distance < nearest { nearest = distance; best = part }
        }
        return best
    }
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        for view in [drop, bar] as [UIView] where !view.isHidden {
            if let hit = view.hitTest(convert(point, to: view), with: event) { return hit }
        }
        return open && part(at: point) != nil ? self : nil
    }
    private func steer(_ touch: UITouch, _ part: StrataPadLayout.Part) {
        guard let spot = look.spots[part] else { return }
        let point = touch.location(in: self), width = part.size.width * spot.scale
        let reach = width * (part == .dpad ? 0.5 : 0.36)
        var x = Double(point.x - spot.center.x) / reach, y = Double(point.y - spot.center.y) / reach
        var length = hypot(x, y)
        if part == .dpad {
            var way = CGPoint.zero
            if length >= 0.25 {
                let across = x / length, down = y / length
                way = CGPoint(x: abs(across) > 0.38 ? (across > 0 ? 1 : -1) : 0, y: abs(down) > 0.38 ? (down > 0 ? 1 : -1) : 0)
            }
            guard way != dpad else { return }
            dpad = way
            if way != .zero { feel.impactOccurred() }
        } else {
            if length > 1 { x /= length; y /= length; length = 1 }
            let dead = look.layout.dead, share = length <= dead || length == 0 ? 0 : (length - dead) / (1 - dead) / length
            sticks[part] = CGPoint(x: x * share, y: y * share)
            look.push[part] = CGSize(width: x * width * 0.28, height: y * width * 0.28)
        }
        changed()
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let part = part(at: touch.location(in: self)) else { continue }
            holding[touch] = part
            if look.arranging { continue }
            if part.isButton { feel.impactOccurred(); changed() } else { steer(touch, part) }
        }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let held = holding[touch] else { continue }
            let point = touch.location(in: self)
            if look.arranging {
                let wide = bounds.width > bounds.height
                let across = max(1, Double(bounds.width)), down = max(1, Double(bounds.height))
                look.layout.move(held, x: Double(point.x) / across, y: Double(point.y) / down, wide: wide, room: (width: across, height: down))
                place()
            } else if !held.isButton {
                steer(touch, held)
            } else if let next = part(at: point, buttonsOnly: true), next != held {
                // Sliding onto the next button presses it instead.
                holding[touch] = next; feel.impactOccurred(); changed()
            }
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        var any = false
        for touch in touches {
            guard let part = holding.removeValue(forKey: touch) else { continue }
            any = true
            if part == .dpad { dpad = .zero }
            else if !part.isButton { sticks[part] = nil; look.push[part] = nil }
        }
        if any, !look.arranging { changed() }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { touchesEnded(touches, with: event) }
}

/// The floating icon: a drop of water that wobbles, bobs, and stretches when it is pulled. Core Animation moves it, so it costs next to nothing.
@available(iOS 16.0, *)
final class StrataWaterDrop: UIView {
    static let side: CGFloat = 54
    var tapped: () -> Void = {}
    var active = false { didSet { icon.alpha = active ? 1 : 0.8; water.opacity = active ? 1 : 0.72 } }
    private let body = UIView(), water = CAGradientLayer(), shape = CAShapeLayer(), rim = CAShapeLayer(), shine = CAShapeLayer()
    private let icon = UIImageView(image: UIImage(systemName: "gamecontroller.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)))
    private var screen = CGRect.zero, insets = UIEdgeInsets.zero, grab = CGPoint.zero

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        backgroundColor = StrataPlayHandle.trace
        layer.cornerRadius = Self.side / 2
        StrataPlayHandle.solid(self)
        body.frame = bounds; body.isUserInteractionEnabled = false
        addSubview(body)
        water.frame = bounds
        water.colors = [UIColor(red: 0.55, green: 0.95, blue: 1, alpha: 0.92).cgColor, UIColor(red: 0.12, green: 0.6, blue: 0.95, alpha: 0.85).cgColor, UIColor(red: 0.35, green: 0.3, blue: 0.85, alpha: 0.9).cgColor]
        water.startPoint = CGPoint(x: 0.2, y: 0); water.endPoint = CGPoint(x: 0.8, y: 1)
        water.mask = shape
        body.layer.addSublayer(water)
        rim.fillColor = nil; rim.strokeColor = UIColor.white.withAlphaComponent(0.65).cgColor; rim.lineWidth = 1
        body.layer.addSublayer(rim)
        shine.path = UIBezierPath(ovalIn: CGRect(x: 13, y: 9, width: 17, height: 9)).cgPath
        shine.fillColor = UIColor.white.withAlphaComponent(0.65).cgColor
        let glint = CAShapeLayer()
        glint.path = UIBezierPath(ovalIn: CGRect(x: 37, y: 37, width: 5, height: 5)).cgPath
        glint.fillColor = UIColor.white.withAlphaComponent(0.45).cgColor
        body.layer.addSublayer(shine); body.layer.addSublayer(glint)
        body.layer.shadowColor = UIColor(red: 0.1, green: 0.6, blue: 1, alpha: 1).cgColor
        body.layer.shadowOpacity = 0.55; body.layer.shadowRadius = 9; body.layer.shadowOffset = CGSize(width: 0, height: 4)
        icon.tintColor = .white; icon.center = CGPoint(x: bounds.midX, y: bounds.midY + 2)
        body.addSubview(icon)
        shape.path = Self.blob(0); rim.path = shape.path
        active = false
        isAccessibilityElement = true; accessibilityTraits = .button; accessibilityLabel = "Floating controller".ui
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pulled(_:))))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityActivate() -> Bool { tapped(); return true }

    /// A round shape whose edge swells here and there; the same number of curves each time, so one flows into the next.
    private static func blob(_ phase: Double) -> CGPath {
        let count = 8, middle = Double(side) / 2, radius = middle - 4
        let points: [CGPoint] = (0..<count).map { index in
            let angle = Double(index) / Double(count) * 2 * .pi
            let swell = radius * (1 + 0.055 * sin(angle * 2 + phase) + 0.035 * sin(angle * 3 - phase * 2))
            return CGPoint(x: middle + swell * cos(angle), y: middle + swell * sin(angle))
        }
        let path = CGMutablePath()
        path.move(to: points[0])
        for index in 0..<count {
            let before = points[(index + count - 1) % count], from = points[index], to = points[(index + 1) % count], after = points[(index + 2) % count]
            path.addCurve(to: to, control1: CGPoint(x: from.x + (to.x - before.x) / 6, y: from.y + (to.y - before.y) / 6),
                          control2: CGPoint(x: to.x - (after.x - from.x) / 6, y: to.y - (after.y - from.y) / 6))
        }
        path.closeSubpath()
        return path
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        shape.removeAllAnimations(); rim.removeAllAnimations(); body.layer.removeAllAnimations()
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        let wobble = CAKeyframeAnimation(keyPath: "path")
        wobble.values = (0...6).map { Self.blob(Double($0) / 6 * 2 * .pi) }
        wobble.duration = 4.2; wobble.repeatCount = .infinity; wobble.calculationMode = .linear
        wobble.isRemovedOnCompletion = false
        shape.add(wobble, forKey: "wobble"); rim.add(wobble, forKey: "wobble")
        let bob = CABasicAnimation(keyPath: "transform.translation.y")
        bob.fromValue = -2.5; bob.toValue = 2.5; bob.duration = 1.9; bob.autoreverses = true; bob.repeatCount = .infinity
        bob.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        bob.isRemovedOnCompletion = false
        body.layer.add(bob, forKey: "bob")
    }

    // MARK: Place

    private var sideKey: String { StrataFloatingPad.dropKey + (screen.width > screen.height ? "Wide" : "Tall") }
    private var room: CGRect { screen.inset(by: insets).insetBy(dx: 2 + Self.side / 2, dy: 2 + Self.side / 2) }
    func place(in bounds: CGRect, insets: UIEdgeInsets) {
        screen = bounds; self.insets = insets
        guard gestureRecognizers?.contains(where: { $0.state == .changed }) != true, room.width > 0, room.height > 0 else { return }
        // A corner the buttons leave free: upper right held upright, lower left on the side.
        let saved = LCUtils.appGroupUserDefault.array(forKey: sideKey) as? [Double]
        let spot = saved.flatMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil } ?? (bounds.width > bounds.height ? CGPoint(x: 0, y: 1) : CGPoint(x: 1, y: 0))
        center = CGPoint(x: room.minX + room.width * min(1, max(0, spot.x)), y: room.minY + room.height * min(1, max(0, spot.y)))
    }
    @objc private func tap() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        squash(x: 1.22, y: 0.82)
        tapped()
    }
    private func squash(x: CGFloat, y: CGFloat) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        transform = CGAffineTransform(scaleX: x, y: y)
        UIView.animate(withDuration: 0.7, delay: 0, usingSpringWithDamping: 0.32, initialSpringVelocity: 0, options: .allowUserInteraction) { self.transform = .identity }
    }
    @objc private func pulled(_ pan: UIPanGestureRecognizer) {
        let point = pan.location(in: superview)
        switch pan.state {
        case .began: grab = CGPoint(x: center.x - point.x, y: center.y - point.y)
        case .changed:
            center = CGPoint(x: point.x + grab.x, y: point.y + grab.y)
            guard !UIAccessibility.isReduceMotionEnabled else { return }
            // Drawn out along the way it is pulled.
            let speed = pan.velocity(in: superview), angle = atan2(speed.y, speed.x), stretch = min(0.35, hypot(speed.x, speed.y) / 3000)
            transform = CGAffineTransform(rotationAngle: angle).scaledBy(x: 1 + stretch, y: 1 - stretch * 0.6).rotated(by: -angle)
        case .ended, .cancelled, .failed:
            // It runs to the nearer side.
            let end = CGPoint(x: center.x < screen.midX ? room.minX : room.maxX, y: min(room.maxY, max(room.minY, center.y + pan.velocity(in: superview).y * 0.1)))
            if room.width > 0, room.height > 0 { LCUtils.appGroupUserDefault.set([Double((end.x - room.minX) / room.width), Double((end.y - room.minY) / room.height)], forKey: sideKey) }
            UIView.animate(withDuration: 0.55, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0, options: .allowUserInteraction) { self.center = end; self.transform = .identity } completion: { _ in self.squash(x: 0.85, y: 1.18) }
        default: break
        }
    }
}
