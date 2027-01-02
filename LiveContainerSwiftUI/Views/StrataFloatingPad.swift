import GameController
import CoreMotion
import SwiftUI
import UIKit

/// The floating controller: a water drop in a corner that opens one on-screen controller for whichever game is in front.
/// The controller stays where it is while the game windows move about. Each game hears it through LiveContainer/StrataTouchPad.m.
@available(iOS 16.0, *)
@MainActor final class StrataFloatingPad {
    static let shared = StrataFloatingPad()
    static let key = "StrataSharedPad", openKey = "StrataSharedPadOpen", dropKey = "StrataSharedPadDrop", layoutKey = "builtin:floating"
    /// The editor is open over the games.
    private var editor: UIWindow?
    private static var defaults: UserDefaults { LCUtils.appGroupUserDefault }

    private var timer: Timer?
    private var view: StrataFloatingPadView?
    /// The games spoken to, by process number.
    private var files: [Int32: UnsafeMutableRawPointer] = [:]
    private var target: Int32 = 0
    /// Asked for from the handle: the bubble shows over a full-size window too, until it is closed.
    private(set) var summoned = false
    /// The game that another phone's controller plays (see remote(_:)).
    private var remotePid: Int32 = 0
    /// The games told that the floating controller is open: each hides its own on-screen controller then.
    private var told: Set<Int32> = []
    private var cleared = false
    private var watching = false

    /// Called when games open or close. Looks on by itself from then on, until none is open.
    func update() {
        guard !MultitaskDockManager.shared.apps.isEmpty || StrataPadClient.shared.target != nil else { stop(); return }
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
        files = [:]; told = []
        for map in seats.values { StrataSharedPadUnmap(map) }
        seats = [:]
    }
    private func watch() {
        guard !watching else { return }
        watching = true
        // The "…" button of a game's own on-screen controller asks for the editor.
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            DispatchQueue.main.async { if #available(iOS 16.0, *) { StrataFloatingPad.shared.editFromGame() } }
        }, "com.strata.editpad" as CFString, nil, .deliverImmediately)
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { StrataFloatingPad.shared.view?.releaseAll() }
        }
    }
    private func look() {
        let manager = MultitaskDockManager.shared
        guard editor == nil else { return }
        // With a real controller in hand there is nothing to draw.
        let real = GCController.controllers().contains { !$0.isSnapshot && $0.vendorName != "Apple Touch Controller" }
        // The controller screen for another phone's game: it stays open, connected or not, until Exit.
        if let target = StrataPadClient.shared.target {
            guard let window = manager.keyWindow else { return }
            let view = self.view ?? StrataFloatingPadView(owner: self)
            self.view = view
            if view.superview !== window { view.frame = window.bounds; window.addSubview(view) }
            else if window.subviews.last !== view { window.bringSubviewToFront(view) }
            view.linkedLayout(true)
            view.linkStatus(target.name, StrataPadClient.shared.status)
            return
        }
        // The person's rule for the on-screen controller (Settings › Controllers). Automatic also brings it up when a
        // co-op controller joins: the game then hides its own touch buttons, so this phone needs these.
        let mode = Self.defaults.string(forKey: "StrataOnScreenMode") ?? "auto"
        let friend = mode == "auto" && StrataPadHost.shared.linked && !real
        if !friend { openedForFriend = false }
        let wanted = summoned || mode == "always" || (mode != "never" && (friend || (Self.defaults.bool(forKey: Self.key) && !real)))
        // A full-size window has the handle, which holds these controls: the bubble stays away unless it is needed.
        if let front = manager.gameInFront, front.isMaximized, !summoned, !friend, mode != "always", !front.immersivePresented { hide(); return }
        guard wanted, let front = manager.gameInFront, front.appSceneVC?.isAppRunning == true,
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
        if view.open { tellOthers() }
        view.linkedLayout(false)
        // A game with its own controller switched on lends its layout to the floating one.
        view.use(game: manager.key(front.gameUUID ?? ""))
        // Opened once; closing it by hand is respected.
        if friend, !openedForFriend { openedForFriend = true; view.openPad() }
        view.show(games: manager.apps.filter { $0.view != nil }, front: front.gameUUID ?? "")
    }
    private func editFromGame() {
        guard UIApplication.shared.applicationState == .active, let front = MultitaskDockManager.shared.gameInFront else { return }
        edit(MultitaskDockManager.shared.key(front.gameUUID ?? ""))
    }
    /// Omni's one controller editor, over whatever is on screen.
    func edit(_ key: String) {
        guard editor == nil, let window = MultitaskDockManager.shared.keyWindow, let scene = window.windowScene else { return }
        hide()
        let over = UIWindow(windowScene: scene)
        over.windowLevel = .normal + 5
        let app = DataManager.shared.model.apps.first { liveBoardAppKey($0) == key }
        over.rootViewController = UIHostingController(rootView: StrataPadEditorHost(app: app, key: key) { [weak self, weak window] in
            self?.editor?.isHidden = true
            self?.editor = nil
            window?.makeKey()
        })
        editor = over
        over.makeKeyAndVisible()
    }
    private func hide() {
        guard let view else { return }
        view.releaseAll()
        // Its games get their own controls back.
        for pid in Array(files.keys) { push(pid, .init()) }
        told = []
        view.removeFromSuperview()
        self.view = nil
        target = 0
    }
    private static var folder: URL? { LCSharedUtils.appGroupPath()?.appendingPathComponent("Library/StrataShared", isDirectory: true) }
    /// The second player's files, one for each game (`pad-<pid>-2`, read by the game's own guest code).
    private var seats: [Int32: UnsafeMutableRawPointer] = [:]
    private func file(_ pid: Int32, seat: Bool = false) -> UnsafeMutableRawPointer? {
        if seat, let map = seats[pid] { return map }
        if !seat, let map = files[pid] { return map }
        guard pid > 0, let folder = Self.folder else { return nil }
        // What an earlier run left behind: its games have ended with it.
        if !cleared { cleared = true; try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let map = StrataSharedPadMap(folder.appendingPathComponent(seat ? "pad-\(pid)-2" : "pad-\(pid)").path, true)
        if seat { seats[pid] = map } else { files[pid] = map }
        return map
    }
    private func push(_ pid: Int32, _ state: StrataFloatingPadState, seat: Bool = false) {
        guard let map = file(pid, seat: seat) else { return }
        StrataSharedPadPush(map, state.buttons, state.left.x, state.left.y, state.right.x, state.right.y)
        var name = [CChar](repeating: 0, count: 64)
        StrataSharedSignal(&name, 64, pid)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(String(cString: name) as CFString), nil, nil, true)
    }
    func send(_ state: StrataFloatingPadState) {
        // Another phone's host plays the game instead of a game here.
        if StrataPadClient.shared.target != nil { StrataPadClient.shared.send(state); return }
        guard target > 0 else { return }
        var state = state
        state.buttons |= StrataSharedActive
        push(target, state)
    }
    /// Lets go of everything in a game that is left, which keeps its controller.
    private func release(_ pid: Int32, known: Bool = true) {
        guard pid > 0, !known || files[pid] != nil else { return }
        push(pid, .init(buttons: StrataSharedActive))
    }
    /// The game that the keyboard last played: its buttons are let go when the keyboard moves to another game.
    private var openedForFriend = false
    private var keyboardPid: Int32 = 0
    private var keyboardSeat = false
    /// From the keyboard and mouse: the game in front plays them, whether or not the bubble is open.
    func keyboard(_ buttons: UInt32, left: CGPoint, right: CGPoint) {
        guard let front = MultitaskDockManager.shared.gameInFront, front.appSceneVC?.isAppRunning == true else { return }
        let pid = front.appSceneVC.pid
        let seat = Self.second("StrataKeyboardPlayer", usually: 1)
        if keyboardPid > 0, keyboardPid != pid || keyboardSeat != seat { push(keyboardPid, .init(buttons: StrataSharedActive), seat: keyboardSeat) }
        keyboardPid = pid
        keyboardSeat = seat
        var state = StrataFloatingPadState()
        state.buttons = buttons | StrataSharedActive
        state.left = left; state.right = right
        push(pid, state, seat: seat)
    }
    /// Turns co-op on or off, from the bubble or the handle, and says what happens next.
    func coopSwitch() {
        let host = StrataPadHost.shared
        host.toggle()
        if !host.on { say("Co-op off") }
        else if host.linked { say("Co-op on") }
        else if StrataPadStore.trusted().isEmpty { say("Co-op on. On the other phone: Settings › Play with Friends, then type \(host.code)") }
        else { say("Co-op on. Your paired controller joins by itself.") }
    }
    /// A short note over whatever is on screen.
    private func say(_ text: String) {
        guard let window = MultitaskDockManager.shared.keyWindow else { return }
        let note = UILabel()
        note.text = text
        note.font = .systemFont(ofSize: 14, weight: .semibold)
        note.textColor = .white; note.textAlignment = .center; note.numberOfLines = 0
        note.backgroundColor = UIColor(white: 0.08, alpha: 0.88)
        note.layer.cornerRadius = 14; note.clipsToBounds = true
        note.isUserInteractionEnabled = false
        let width = min(340, window.bounds.width - 40)
        let height = note.sizeThatFits(CGSize(width: width - 24, height: .greatestFiniteMagnitude)).height + 20
        note.frame = CGRect(x: (window.bounds.width - width) / 2, y: window.bounds.height - window.safeAreaInsets.bottom - height - 24, width: width, height: height)
        note.alpha = 0
        window.addSubview(note)
        UIView.animate(withDuration: 0.25) { note.alpha = 1 }
        UIView.animate(withDuration: 0.4, delay: 5, options: []) { note.alpha = 0 } completion: { _ in note.removeFromSuperview() }
    }
    /// From the handle of a full-size window: shows the bubble for it.
    func summon() {
        summoned = true
        update()
    }
    func opened(_ open: Bool) {
        if !open { summoned = false }
        Self.defaults.set(open, forKey: Self.openKey)
        if open { send(.init()); if StrataPadClient.shared.target == nil { tellOthers() } } else { told = []; for pid in Array(files.keys) { push(pid, .init()) } }
    }
    /// From another phone's controller (StrataPadLink.swift): plays the game in front here, or lets go when nil.
    /// Which player the co-op phone or the keyboard is: player two has a file of its own.
    private static func second(_ key: String, usually: Int) -> Bool {
        (defaults.object(forKey: key) as? Int ?? usually) == 2
    }
    private var remoteSeat = true
    /// From another phone's controller (StrataPadLink.swift): plays the game in front here, or lets go when nil.
    func remote(_ state: StrataFloatingPadState?) {
        guard let state else {
            if remotePid > 0 { push(remotePid, .init(), seat: remoteSeat) }
            remotePid = 0
            return
        }
        guard let front = MultitaskDockManager.shared.gameInFront, front.appSceneVC?.isAppRunning == true else { return }
        let pid = front.appSceneVC.pid
        let seat = Self.second("StrataCoopPlayer", usually: 2)
        if pid != remotePid || seat != remoteSeat {
            if remotePid > 0 { push(remotePid, .init(), seat: remoteSeat) }
            remotePid = pid
            remoteSeat = seat
        }
        var next = state
        next.buttons |= StrataSharedActive
        push(pid, next, seat: seat)
    }
    /// The link to another phone came or went: this controller is shown or hidden to match.
    func linkChanged() { update() }
    /// Every open game, not only the one in front, gives up its own controller while this one is open.
    private func tellOthers() {
        for app in MultitaskDockManager.shared.apps {
            guard let game = app.view?._viewDelegate() as? DecoratedAppSceneViewController, let pid = game.appSceneVC?.pid,
                  pid > 0, pid != target, game.appSceneVC?.isAppRunning == true, !told.contains(pid) else { continue }
            told.insert(pid)
            release(pid, known: false)
        }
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
    /// The controller screen shows the buttons fully.
    @Published var solid = false
    @Published var layout = StrataPadLayout()
    /// The person's own button pictures.
    @Published var pictures: [StrataPadLayout.Part: UIImage] = [:]
    @Published var spots: [StrataPadLayout.Part: (center: CGPoint, scale: Double)] = [:]
    @Published var lit: Set<StrataPadLayout.Part> = []
    @Published var push: [StrataPadLayout.Part: CGSize] = [:]
    @Published var wide = true
}
@available(iOS 16.0, *)
private struct StrataFloatingPadArt: View {
    @ObservedObject var look: StrataFloatingPadLook
    var body: some View {
        ZStack {
            ForEach(StrataPadLayout.Part.allCases, id: \.self) { part in
                if let spot = look.spots[part] {
                    StrataPadPartView(part: part, layout: look.layout.oriented(look.wide), scale: spot.scale, picture: look.pictures[part], lit: look.lit.contains(part), push: look.push[part] ?? .zero)
                        .position(spot.center)
                }
            }
        }
        .opacity(look.solid ? 1 : look.layout.look(look.wide).opacity)
        .ignoresSafeArea()
    }
}

/// Over the whole screen, but only its buttons take a finger; everything beside them belongs to the games.
@available(iOS 16.0, *)
final class StrataFloatingPadView: UIView {
    private unowned let owner: StrataFloatingPad
    private let look = StrataFloatingPadLook()
    private lazy var art = UIHostingController(rootView: StrataFloatingPadArt(look: look))
    private let drop = StrataWaterDrop(), bar = UIVisualEffectView(effect: nil)
    /// Behind the controller when another phone is playing: a plain screen, with no game or bar behind it.
    private let backdrop = UIView()
    private var linkedNow = false
    /// On the controller screen: which game phone, how the link is doing, and the way out.
    private let header = UIView()
    private let headerText = UILabel()
    private let headerDot = UIView()
    private let exitButton = UIButton(type: .system)
    /// Shown once, over the drop, the first time it appears; tapping the drop or six seconds ends it for good.
    private let hint = UILabel()
    private var hintScheduled = false
    private let row = UIStackView()
    /// Painted faintly under each button: iOS gives a game every touch where Omni draws nothing.
    private var pads: [StrataPadLayout.Part: UIView] = [:]
    private var holding: [UITouch: StrataPadLayout.Part] = [:]
    private var sticks: [StrataPadLayout.Part: CGPoint] = [:]
    private var dpad = CGPoint.zero
    /// What tilting the iPhone adds to the right stick.
    private var tilt = CGPoint.zero
    private let motion = CMMotionManager()
    private var games: [String] = [], front = ""
    /// The co-op switch: off, on and waiting, or a controller connected.
    private var coop = 0
    private var size = CGSize.zero
    private let feel = UIImpactFeedbackGenerator(style: .light)
    private(set) var open = false

    init(owner: StrataFloatingPad) {
        self.owner = owner
        super.init(frame: .zero)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        isMultipleTouchEnabled = true
        look.layout = StrataPads.load(StrataFloatingPad.layoutKey) ?? Self.standard
        look.pictures = StrataPads.pictures(look.layout)
        art.view.backgroundColor = .clear
        art.view.isUserInteractionEnabled = false
        art.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backdrop.backgroundColor = .black
        for (color, start, end) in [(UIColor(red: 0.07, green: 0.11, blue: 0.22, alpha: 1), CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)),
                                    (UIColor(red: 0.05, green: 0.55, blue: 0.62, alpha: 0.35), CGPoint(x: 0, y: 1), CGPoint(x: 0.55, y: 0.45)),
                                    (UIColor(red: 0.45, green: 0.2, blue: 0.75, alpha: 0.30), CGPoint(x: 1, y: 1), CGPoint(x: 0.45, y: 0.45))] {
            let glow = CAGradientLayer()
            glow.colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
            glow.startPoint = start; glow.endPoint = end
            backdrop.layer.addSublayer(glow)
        }
        backdrop.isHidden = true
        backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(backdrop)
        addSubview(art.view)
        bar.layer.cornerRadius = 20; bar.layer.cornerCurve = .continuous; bar.clipsToBounds = true
        // A clear dark glass with a fine edge, so the icons sit on the game rather than on a grey block.
        bar.backgroundColor = UIColor(white: 0.05, alpha: 0.22)
        bar.layer.borderWidth = 0.5; bar.layer.borderColor = UIColor.white.withAlphaComponent(0.2).cgColor
        bar.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(moveBar(_:))))
        StrataPlayHandle.solid(bar); bar.contentView.backgroundColor = StrataPlayHandle.trace
        row.spacing = 8; row.alignment = .center
        bar.contentView.addSubview(row)
        addSubview(bar)
        drop.tapped = { [weak self] in self?.finishHint(); self?.set(open: !(self?.open ?? false)) }
        addSubview(drop)
        hint.text = "  " + "Tap to show controls".ui + "  "
        hint.font = .systemFont(ofSize: 13, weight: .semibold)
        hint.textColor = .white
        hint.backgroundColor = UIColor.black.withAlphaComponent(0.72)
        hint.layer.cornerRadius = 10; hint.clipsToBounds = true
        hint.isUserInteractionEnabled = false
        hint.isHidden = true
        addSubview(hint)
        header.backgroundColor = UIColor(white: 1, alpha: 0.1)
        header.layer.cornerRadius = 22; header.layer.cornerCurve = .continuous
        header.isHidden = true
        headerDot.layer.cornerRadius = 5
        headerText.font = .systemFont(ofSize: 14, weight: .semibold)
        headerText.textColor = .white
        headerText.numberOfLines = 2
        headerText.adjustsFontSizeToFitWidth = true; headerText.minimumScaleFactor = 0.7
        var style = UIButton.Configuration.filled()
        style.title = "Exit"; style.baseBackgroundColor = .systemRed; style.cornerStyle = .capsule
        exitButton.configuration = style
        exitButton.addAction(UIAction { _ in
            if #available(iOS 16.0, *) { StrataPadClient.shared.close() }
        }, for: .touchUpInside)
        header.addSubview(headerDot); header.addSubview(headerText); header.addSubview(exitButton)
        addSubview(header)
        set(open: LCUtils.appGroupUserDefault.bool(forKey: StrataFloatingPad.openKey), quietly: true)
    }
    required init?(coder: NSCoder) { fatalError() }

    private static var standard: StrataPadLayout { StrataPads.plain() }

    func openPad() { if !open { set(open: true) } }
    /// Which saved layout is drawn: this game's own when it has one switched on, else the one of all games.
    private var layoutName = StrataFloatingPad.layoutKey
    private var layoutDate: Date?
    func use(game: String) {
        let own = StrataPads.load(game)
        use(layout: own?.on == true && own?.follows == false ? game : StrataFloatingPad.layoutKey)
    }
    private func use(layout name: String) {
        // Read again each time the name or the file changes, so that an edit shows at once.
        let date = StrataPads.changed(name)
        guard name != layoutName || date != layoutDate else { return }
        releaseAll()
        layoutName = name; layoutDate = date
        look.layout = StrataPads.load(name) ?? Self.standard
        look.pictures = StrataPads.pictures(look.layout)
        setNeedsLayout()
    }
    private func set(open: Bool, quietly: Bool = false) {
        self.open = open
        if !open { releaseAll() }
        art.view.isHidden = !open; bar.isHidden = !open || linkedNow
        drop.active = open
        setNeedsLayout()
        if !quietly { owner.opened(open) }
    }
    /// Buttons that stay down until the next tap, macros playing, and the turbo beat.
    private var stuck: Set<StrataPadLayout.Part> = []
    private var playing: [StrataPadLayout.Part: (id: UUID, mask: UInt32)] = [:]
    private var turbo: Timer?
    private var beat = false
    var state: StrataFloatingPadState {
        var state = StrataFloatingPadState()
        // What a button presses: its own or another's, and maybe a second one, as in a game's own controller.
        for part in Set(holding.values).union(stuck) where part.isButton && look.layout.macros[part] == nil {
            if look.layout.modes[part] == .turbo, !beat { continue }
            if look.layout.modes[part] == .hold, !stuck.contains(part) { continue }
            for one in [look.layout.sends[part] ?? part, look.layout.also[part]] {
                if let bit = one.flatMap(StrataPadLayout.bit) { state.buttons |= UInt32(1) << bit }
            }
        }
        for one in playing.values { state.buttons |= one.mask }
        if dpad.y < 0 { state.buttons |= UInt32(1) << StrataSharedUp }
        if dpad.y > 0 { state.buttons |= UInt32(1) << StrataSharedDown }
        if dpad.x < 0 { state.buttons |= UInt32(1) << StrataSharedLeft }
        if dpad.x > 0 { state.buttons |= UInt32(1) << StrataSharedRight }
        state.left = sticks[.leftStick] ?? .zero
        state.right = sticks[.rightStick] ?? .zero
        if tilt != .zero {
            let x = state.right.x + tilt.x, y = state.right.y + tilt.y, length = max(1, hypot(x, y))
            state.right = CGPoint(x: x / length, y: y / length)
        }
        return state
    }
    private func changed() {
        look.lit = Set(holding.values.filter { $0.isButton }).union(stuck)
        owner.send(state)
    }
    /// A finger came onto a button.
    private func pressed(_ part: StrataPadLayout.Part) {
        if look.layout.haptics { feel.impactOccurred() }
        if let steps = look.layout.macros[part] {
            if playing[part] == nil { let id = UUID(); playing[part] = (id, 0); play(part, id, steps, 0) }
        } else if look.layout.modes[part] == .hold {
            if stuck.remove(part) == nil { stuck.insert(part) }
        } else if look.layout.modes[part] == .turbo {
            beat = true
            if turbo == nil {
                let timer = Timer(timeInterval: 0.5 / min(30, max(2, look.layout.turbo)), repeats: true) { [weak self] timer in
                    MainActor.assumeIsolated {
                        guard let self, self.holding.values.contains(where: { self.look.layout.modes[$0] == .turbo }) else { timer.invalidate(); self?.turbo = nil; return }
                        self.beat.toggle(); self.changed()
                    }
                }
                RunLoop.main.add(timer, forMode: .common)
                turbo = timer
            }
        }
        changed()
    }
    private func play(_ part: StrataPadLayout.Part, _ id: UUID, _ steps: [StrataPadLayout.Step], _ index: Int) {
        guard playing[part]?.id == id else { return }
        guard index < steps.count else { playing[part] = nil; changed(); return }
        playing[part] = (id, steps[index].mask); changed()
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(steps[index].ms)) { [weak self] in
            guard let self, self.playing[part]?.id == id else { return }
            // A moment between steps, so that the same button twice is two presses.
            self.playing[part] = (id, 0); self.changed()
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(25)) { self.play(part, id, steps, index + 1) }
        }
    }
    func releaseAll() {
        guard !holding.isEmpty || !sticks.isEmpty || dpad != .zero || !stuck.isEmpty || !playing.isEmpty else { return }
        holding = [:]; sticks = [:]; dpad = .zero; stuck = []; playing = [:]
        turbo?.invalidate(); turbo = nil
        look.push = [:]
        changed()
    }

    // MARK: Places

    override func layoutSubviews() {
        super.layoutSubviews()
        watchTilt()
        if bounds.size != size { size = bounds.size; releaseAll() }
        art.view.frame = bounds
        backdrop.frame = bounds
        backdrop.layer.sublayers?.forEach { $0.frame = backdrop.bounds }
        placeHeader()
        place()
        placeBar()
        drop.place(in: bounds, insets: safeAreaInsets)
        bringSubviewToFront(drop)
        placeHint()
    }
    private static let hintKey = "StrataDropHinted"
    private func placeHint() {
        guard !open, !drop.isHidden, !LCUtils.appGroupUserDefault.bool(forKey: Self.hintKey), drop.frame.width > 0 else { hint.isHidden = true; return }
        hint.sizeToFit()
        let w = hint.bounds.width, h = hint.bounds.height
        let x = min(max(drop.center.x - w / 2, 4), bounds.width - w - 4)
        let above = drop.frame.minY - h - 8
        hint.frame = CGRect(x: x, y: above >= 4 ? above : drop.frame.maxY + 8, width: w, height: h)
        hint.isHidden = false
        bringSubviewToFront(hint)
        guard !hintScheduled else { return }
        hintScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.finishHint() }
    }
    private func finishHint() {
        LCUtils.appGroupUserDefault.set(true, forKey: Self.hintKey)
        hint.isHidden = true
    }
    override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); setNeedsLayout() }
    private func place() {
        let wide = bounds.width > bounds.height, safe = safeAreaInsets
        if look.wide != wide { look.wide = wide }
        var spots: [StrataPadLayout.Part: (center: CGPoint, scale: Double)] = [:]
        if open, bounds.width > 1, bounds.height > 1 {
            let across = Double(bounds.width), down = Double(bounds.height)
            let left = max(4.0, Double(safe.left) * 0.6), right = max(4.0, Double(safe.right) * 0.6), bottom = max(4.0, Double(safe.bottom) * 0.5)
            for (part, place) in look.layout.places(wide) where !place.hidden {
                let scale = min(2, max(0.5, place.scale)), width = look.layout.size(part).width * scale, height = look.layout.size(part).height * scale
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
            pad.bounds = CGRect(x: 0, y: 0, width: look.layout.size(part).width * spot.scale + 8, height: look.layout.size(part).height * spot.scale + 8)
            pad.center = spot.center
            pad.layer.cornerRadius = min(pad.bounds.width, pad.bounds.height) / 2
        }
        for (part, pad) in pads { pad.isHidden = spots[part] == nil }
    }

    /// The controller screen: only the controller's layout and the header, with no water drop, bar or Omni behind it.
    func linkedLayout(_ on: Bool) {
        guard on != linkedNow else { return }
        linkedNow = on
        if on { use(layout: StrataFloatingPad.layoutKey) }
        backdrop.isHidden = !on
        look.solid = on
        header.isHidden = !on
        drop.isHidden = on
        hint.isHidden = true
        if on {
            set(open: true, quietly: true)
            bar.isHidden = true
        } else {
            set(open: LCUtils.appGroupUserDefault.bool(forKey: StrataFloatingPad.openKey), quietly: true)
        }
        setNeedsLayout()
    }

    func linkStatus(_ name: String, _ status: StrataPadStatus) {
        let text = name + "\n" + status.text
        guard headerText.text != text else { return }
        headerText.text = text
        headerDot.backgroundColor = status == .playing ? .systemGreen : status == .waiting ? .systemTeal
            : status == .refused || status == .busy ? .systemRed : .systemOrange
        bringSubviewToFront(header)
    }

    private func placeHeader() {
        guard !header.isHidden else { return }
        let width = min(360, bounds.width - 32)
        header.frame = CGRect(x: (bounds.width - width) / 2, y: max(8, safeAreaInsets.top + 4), width: width, height: 48)
        headerDot.frame = CGRect(x: 16, y: 19, width: 10, height: 10)
        exitButton.frame = CGRect(x: width - 78, y: 6, width: 72, height: 36)
        headerText.frame = CGRect(x: 36, y: 4, width: width - 120, height: 40)
        bringSubviewToFront(header)
    }

    // MARK: The bar: other games, and editing

    func show(games all: [DockAppModel], front: String) {
        let ids = all.map(\.appUUID)
        let coopNow = StrataPadHost.shared.linked ? 2 : StrataPadHost.shared.on ? 1 : 0
        guard ids != games || front != self.front || coopNow != coop else { return }
        games = ids; self.front = front; coop = coopNow
        fill(all)
    }
    private func fill(_ all: [DockAppModel]) {
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let dark = LCUtils.appGroupUserDefault.bool(forKey: "darkModeIcon")
        // A tap on a game's icon makes it the one that is played.
        for game in all.suffix(6) {
            let icon = UIButton(type: .custom, primaryAction: UIAction { [weak self] _ in self?.owner.go(to: game.appUUID) })
            icon.setImage(game.appInfo?.iconIsDarkIcon(dark) ?? UIImage(systemName: "gamecontroller.fill"), for: .normal)
            icon.tintColor = .white
            icon.imageView?.contentMode = .scaleAspectFit
            icon.contentHorizontalAlignment = .fill; icon.contentVerticalAlignment = .fill
            icon.layer.cornerRadius = 8; icon.layer.cornerCurve = .continuous; icon.clipsToBounds = true
            icon.alpha = game.appUUID == front ? 1 : 0.7
            icon.transform = game.appUUID == front ? .identity : CGAffineTransform(scaleX: 0.84, y: 0.84)
            icon.accessibilityLabel = game.appName
            if game.appUUID == front { icon.accessibilityTraits.insert(.selected) }
            icon.widthAnchor.constraint(equalToConstant: 30).isActive = true
            icon.heightAnchor.constraint(equalToConstant: 30).isActive = true
            row.addArrangedSubview(icon)
        }
        row.addArrangedSubview(button("slider.horizontal.3", "Edit controller") { [weak self] in
            guard let self else { return }
            self.owner.edit(self.layoutName)
        })
        // Another phone as player two: one tap, green once it is connected.
        let friend = button("person.2.fill", "Co-op controller") { [weak self] in self?.owner.coopSwitch() }
        friend.tintColor = coop == 2 ? .systemGreen : coop == 1 ? .systemTeal : .white
        row.addArrangedSubview(friend)
        placeBar()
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
    private var barKey: String { "StrataSharedPadBar" + (bounds.width > bounds.height ? "Wide" : "Tall") }
    /// Where it was dragged to; else at the top, below the camera held upright, and below Menu and Options on the side.
    private func placeBar() {
        let fitted = row.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        bar.bounds = CGRect(x: 0, y: 0, width: fitted.width + 20, height: 40)
        row.frame = CGRect(x: 10, y: 3, width: fitted.width, height: 34)
        let saved = LCUtils.appGroupUserDefault.array(forKey: barKey) as? [Double]
        let usual = CGPoint(x: bounds.midX, y: max(safeAreaInsets.top, 6) + (bounds.width > bounds.height ? 62 : 25))
        bar.center = keptIn(saved.flatMap { $0.count == 2 ? CGPoint(x: $0[0] * bounds.width, y: $0[1] * bounds.height) : nil } ?? usual)
    }
    private func keptIn(_ point: CGPoint) -> CGPoint {
        let halfWide = bar.bounds.width / 2 + 4, halfHigh = bar.bounds.height / 2 + 4
        return CGPoint(x: min(max(point.x, halfWide), max(halfWide, bounds.width - halfWide)),
                       y: min(max(point.y, safeAreaInsets.top + halfHigh), max(halfHigh, bounds.height - safeAreaInsets.bottom - halfHigh)))
    }
    @objc private func moveBar(_ pan: UIPanGestureRecognizer) {
        let moved = pan.translation(in: self)
        pan.setTranslation(.zero, in: self)
        bar.center = keptIn(CGPoint(x: bar.center.x + moved.x, y: bar.center.y + moved.y))
        guard pan.state == .ended, bounds.width > 1, bounds.height > 1 else { return }
        LCUtils.appGroupUserDefault.set([Double(bar.center.x / bounds.width), Double(bar.center.y / bounds.height)], forKey: barKey)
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

    // MARK: Gyro aim

    private var wantsTilt: Bool { window != nil && (open || linkedNow) && look.layout.gyro != 0 }
    /// Starts and stops the gyroscope with the controller; nothing runs while it isn't wanted.
    private func watchTilt() {
        guard wantsTilt != motion.isDeviceMotionActive else { return }
        guard wantsTilt, motion.isDeviceMotionAvailable else { motion.stopDeviceMotionUpdates(); if tilt != .zero { tilt = .zero; changed() }; return }
        motion.deviceMotionUpdateInterval = 1 / 60
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            MainActor.assumeIsolated {
                guard let self, let rate = data?.rotationRate else { return }
                guard self.wantsTilt else { self.watchTilt(); return }
                var next = CGPoint.zero
                if self.look.layout.gyro == 2 || self.holding.values.contains(.l2) {
                    // Turning about what is upright on the screen, and about what lies across it.
                    let way = self.window?.windowScene?.interfaceOrientation ?? .landscapeRight
                    let turn: Double, nod: Double
                    switch way {
                    case .landscapeLeft: turn = rate.x; nod = -rate.y
                    case .portrait: turn = -rate.y; nod = -rate.x
                    case .portraitUpsideDown: turn = rate.y; nod = rate.x
                    default: turn = -rate.x; nod = rate.y
                    }
                    let point = StrataGyro.stick(turn: turn, nod: nod, speed: self.look.layout.gyroSpeed, flip: self.look.layout.gyroFlip)
                    next = CGPoint(x: point.x, y: point.y)
                }
                if next != self.tilt { self.tilt = next; self.changed() }
            }
        }
    }

    // MARK: Touches

    private func part(at point: CGPoint, buttonsOnly: Bool = false) -> StrataPadLayout.Part? {
        var best: StrataPadLayout.Part?, nearest = CGFloat.greatestFiniteMagnitude
        for (part, spot) in look.spots where !buttonsOnly || part.isButton {
            let width = look.layout.size(part).width * spot.scale + 14, height = look.layout.size(part).height * spot.scale + 14
            let area = CGRect(x: spot.center.x - width / 2, y: spot.center.y - height / 2, width: width, height: height)
            let distance = hypot(point.x - spot.center.x, point.y - spot.center.y)
            if area.contains(point), distance < nearest { nearest = distance; best = part }
        }
        return best
    }
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // The controller screen takes every touch, so nothing behind it is pressed by mistake.
        if linkedNow {
            if let hit = exitButton.hitTest(convert(point, to: exitButton), with: event) { return hit }
            return self
        }
        for view in [drop, bar] as [UIView] where !view.isHidden {
            if let hit = view.hitTest(convert(point, to: view), with: event) { return hit }
        }
        return open && part(at: point) != nil ? self : nil
    }
    private func steer(_ touch: UITouch, _ part: StrataPadLayout.Part) {
        guard let spot = look.spots[part] else { return }
        let point = touch.location(in: self), width = look.layout.size(part).width * spot.scale
        let reach = width * (part == .dpad ? 0.5 : 0.36)
        var x = Double(point.x - spot.center.x) / reach, y = Double(point.y - spot.center.y) / reach
        var length = hypot(x, y)
        if part == .dpad {
            var way = CGPoint.zero
            if length >= 0.25 {
                let across = x / length, down = y / length
                way = CGPoint(x: abs(across) > 0.38 ? (across > 0 ? 1 : -1) : 0, y: abs(down) > 0.38 ? (down > 0 ? 1 : -1) : 0)
                // Only one way at a time, if chosen.
                if !look.layout.diagonals, way.x != 0, way.y != 0 { if abs(across) >= abs(down) { way.y = 0 } else { way.x = 0 } }
            }
            guard way != dpad else { return }
            dpad = way
            if way != .zero, look.layout.haptics { feel.impactOccurred() }
        } else {
            let sense = min(2, max(0.5, look.layout.sense))
            x *= sense; y *= sense; length *= sense
            if length > 1 { x /= length; y /= length; length = 1 }
            let dead = look.layout.dead, share = length <= dead || length == 0 ? 0 : (length - dead) / (1 - dead) / length
            sticks[part] = CGPoint(x: x * share, y: y * share)
            look.push[part] = CGSize(width: x * width * 0.28, height: y * width * 0.28)
        }
        changed()
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        watchTilt()
        for touch in touches {
            guard let part = part(at: touch.location(in: self)) else { continue }
            holding[touch] = part
            if part.isButton { pressed(part) } else { steer(touch, part) }
        }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let held = holding[touch] else { continue }
            let point = touch.location(in: self)
            if !held.isButton {
                steer(touch, held)
            } else if let next = part(at: point, buttonsOnly: true), next != held {
                // Sliding onto the next button presses it instead.
                holding[touch] = next; pressed(next)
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
        if any { changed() }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { touchesEnded(touches, with: event) }
}

/// The floating icon: a drop of clear water that wobbles, bobs, and stretches when it is pulled. The game shows through it.
/// Core Animation moves it, so it costs next to nothing.
@available(iOS 16.0, *)
final class StrataWaterDrop: UIView {
    static let side: CGFloat = 54
    var tapped: () -> Void = {}
    var active = false { didSet { icon.alpha = active ? 1 : 0.75; body.alpha = active ? 1 : 0.9 } }
    private let body = UIView(), water = CAGradientLayer(), shape = CAShapeLayer(), rim = CAGradientLayer(), rimLine = CAShapeLayer()
    private let icon = UIImageView(image: UIImage(systemName: "gamecontroller.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)))
    private var screen = CGRect.zero, insets = UIEdgeInsets.zero, grab = CGPoint.zero

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        backgroundColor = StrataPlayHandle.trace
        layer.cornerRadius = Self.side / 2
        StrataPlayHandle.solid(self)
        body.frame = bounds; body.isUserInteractionEnabled = false
        addSubview(body)
        addShadow()
        // Almost clear in the middle, thicker and darker towards the edge, as water lies on glass.
        water.frame = bounds
        water.type = .radial
        water.colors = [Self.tint(0.85, 0.96, 1, 0.04), Self.tint(0.75, 0.92, 1, 0.08), Self.tint(0.35, 0.62, 0.8, 0.22), Self.tint(0.05, 0.22, 0.34, 0.42)]
        water.locations = [0, 0.55, 0.82, 1]
        water.startPoint = CGPoint(x: 0.46, y: 0.44); water.endPoint = CGPoint(x: 0.93, y: 0.91)
        water.mask = shape
        body.layer.addSublayer(water)
        // The light that goes through gathers at the far side.
        glow(CGRect(x: 14, y: 30, width: 30, height: 18), 0.6)
        // The edge catches light above and below, and is dark between.
        rim.frame = bounds
        rim.colors = [Self.tint(1, 1, 1, 0.95), Self.tint(0.1, 0.3, 0.45, 0.35), Self.tint(1, 1, 1, 0.75)]
        rim.startPoint = CGPoint(x: 0.2, y: 0.05); rim.endPoint = CGPoint(x: 0.8, y: 0.95)
        rimLine.fillColor = nil; rimLine.strokeColor = UIColor.black.cgColor; rimLine.lineWidth = 1.3
        rim.mask = rimLine
        body.layer.addSublayer(rim)
        // Highlights: a soft window of light, the sharp point in it, and a small answer opposite.
        glow(CGRect(x: 9, y: 7, width: 24, height: 17), 0.75)
        dot(CGRect(x: 15, y: 10, width: 10, height: 6), 0.95, turned: -0.55)
        dot(CGRect(x: 12, y: 19, width: 3, height: 3), 0.8)
        dot(CGRect(x: 37, y: 39, width: 4.5, height: 3), 0.55, turned: -0.7)
        icon.tintColor = UIColor.white.withAlphaComponent(0.92); icon.center = CGPoint(x: bounds.midX, y: bounds.midY + 1)
        icon.layer.shadowColor = UIColor.black.cgColor; icon.layer.shadowOpacity = 0.55; icon.layer.shadowRadius = 2; icon.layer.shadowOffset = CGSize(width: 0, height: 1)
        body.addSubview(icon)
        shape.path = Self.blob(0); rimLine.path = shape.path
        active = false
        isAccessibilityElement = true; accessibilityTraits = .button; accessibilityLabel = "Floating controller".ui
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pulled(_:))))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityActivate() -> Bool { tapped(); return true }

    private static func tint(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat) -> CGColor {
        UIColor(red: red, green: green, blue: blue, alpha: alpha).cgColor
    }
    /// Cast on what lies under the drop, and only outside it, so the water stays clear.
    private func addShadow() {
        let shadow = CALayer()
        shadow.frame = bounds
        shadow.shadowPath = CGPath(ellipseIn: bounds.insetBy(dx: 6, dy: 6).offsetBy(dx: 1, dy: 2), transform: nil)
        shadow.shadowColor = UIColor.black.cgColor; shadow.shadowOpacity = 0.45; shadow.shadowRadius = 5; shadow.shadowOffset = CGSize(width: 1, height: 3)
        let outside = CGMutablePath()
        outside.addRect(bounds.insetBy(dx: -20, dy: -20))
        outside.addEllipse(in: bounds.insetBy(dx: 4, dy: 4))
        let mask = CAShapeLayer()
        mask.path = outside; mask.fillRule = .evenOdd
        shadow.mask = mask
        body.layer.addSublayer(shadow)
    }
    /// A patch of light that fades out to nothing.
    private func glow(_ frame: CGRect, _ strength: CGFloat) {
        let light = CAGradientLayer()
        light.type = .radial
        light.frame = frame
        light.colors = [Self.tint(1, 1, 1, strength), Self.tint(1, 1, 1, strength * 0.35), Self.tint(1, 1, 1, 0)]
        light.startPoint = CGPoint(x: 0.5, y: 0.5); light.endPoint = CGPoint(x: 1, y: 1)
        body.layer.addSublayer(light)
    }
    private func dot(_ frame: CGRect, _ strength: CGFloat, turned: CGFloat = 0) {
        let point = CAShapeLayer()
        point.frame = frame
        point.path = CGPath(ellipseIn: CGRect(origin: .zero, size: frame.size), transform: nil)
        point.fillColor = Self.tint(1, 1, 1, strength)
        point.setAffineTransform(CGAffineTransform(rotationAngle: turned))
        body.layer.addSublayer(point)
    }

    /// A round shape whose edge swells here and there; the same number of curves each time, so one flows into the next.
    private static func blob(_ phase: Double) -> CGPath {
        let count = 8, middle = Double(side) / 2, radius = middle - 4
        let points: [CGPoint] = (0..<count).map { index in
            let angle = Double(index) / Double(count) * 2 * .pi
            let swell = radius * (1 + 0.03 * sin(angle * 2 + phase) + 0.018 * sin(angle * 3 - phase * 2))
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
        shape.removeAllAnimations(); rimLine.removeAllAnimations(); body.layer.removeAllAnimations()
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        let wobble = CAKeyframeAnimation(keyPath: "path")
        wobble.values = (0...6).map { Self.blob(Double($0) / 6 * 2 * .pi) }
        wobble.duration = 5.5; wobble.repeatCount = .infinity; wobble.calculationMode = .linear
        wobble.isRemovedOnCompletion = false
        shape.add(wobble, forKey: "wobble"); rimLine.add(wobble, forKey: "wobble")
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
