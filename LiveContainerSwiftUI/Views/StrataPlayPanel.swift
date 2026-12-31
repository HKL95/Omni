import SwiftUI
import UIKit
import WebKit

/// Whether a game fills the whole screen inside Omni's own window.
final class StrataPlayScreen: ObservableObject {
    static let shared = StrataPlayScreen()
    @Published var full = false
    /// A game is open in a window, so Omni behind it holds still.
    @Published var busy = false
    var mask: UIInterfaceOrientationMask?
}
/// The clock, battery and Home indicator step aside for a full-size game.
struct StrataPlayScreenBars: ViewModifier {
    @ObservedObject private var screen = StrataPlayScreen.shared
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.statusBarHidden(screen.full).persistentSystemOverlays(screen.full ? .hidden : .automatic).defersSystemGestures(on: screen.full ? .all : [])
        } else { content.statusBarHidden(screen.full) }
    }
}

/// StrataPlaces, for the window code.
@objc final class StrataWindowPlace: NSObject {
    @objc(turn:from:to:screen:) static func turn(_ rect: CGRect, from: Int, to: Int, screen: CGSize) -> CGRect { StrataPlaces.turn(rect, from: from, to: to, screen: screen) }
    @objc(zoneFor:from:in:) static func zone(_ point: CGPoint, from start: CGPoint, in room: CGRect) -> Int { StrataPlaces.zone(point, in: room, from: start) }
    @objc(cornerFor:near:in:) static func corner(_ size: CGSize, near point: CGPoint, room: CGRect) -> CGRect { StrataPlaces.corner(size, near: point, in: room) }
}

/// Stands in for a window's bar while a game fills the screen: a small pill that opens the controls.
///
/// A game is drawn by its own process, and iOS gives it every touch that lands where Omni draws nothing. So everything
/// here that can be touched is also drawn, however faintly; a clear margin would belong to the game.
@available(iOS 16.0, *)
@objc final class StrataPlayHandle: UIView {
    static let key = "StrataPlayHandle", placeKey = "StrataPlayHandlePlace"
    @objc static var isOn: Bool { LCUtils.appGroupUserDefault.object(forKey: key) as? Bool ?? true }
    /// Seen by iOS when it looks for what is under a finger, not by the eye.
    static let trace = UIColor(white: 0.5, alpha: 0.02)

    private weak var owner: DecoratedAppSceneViewController?
    private let pill = UIView(), line = UIView()
    private var controls: UIView?
    private var panel: StrataGuidePanel?
    private var idle: DispatchWorkItem?
    private var asked = false
    private var start = CGPoint.zero, home = CGPoint.zero, dragging = false, pressedAt: CFTimeInterval = 0
    private var pad: StrataPadLayout?, watch: Timer?

    @objc init(owner: DecoratedAppSceneViewController) {
        self.owner = owner
        super.init(frame: CGRect(origin: .zero, size: StrataPlaces.reach))
        backgroundColor = Self.trace
        Self.solid(self)
        pill.backgroundColor = UIColor(white: 0.06, alpha: 0.62)
        pill.layer.borderWidth = 0.5; pill.layer.borderColor = UIColor.white.withAlphaComponent(0.28).cgColor
        pill.layer.cornerRadius = 11; pill.layer.cornerCurve = .continuous
        line.backgroundColor = .white
        line.layer.cornerRadius = 2
        pill.isUserInteractionEnabled = false
        pill.addSubview(line)
        addSubview(pill)
        // One recognizer from the first contact on: nothing waits for another gesture to fail.
        let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
        press.minimumPressDuration = 0; press.allowableMovement = .greatestFiniteMagnitude
        press.delaysTouchesBegan = false; press.delaysTouchesEnded = false
        addGestureRecognizer(press)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Game controls".ui
        rest()
    }
    /// Asks iOS outright to count the whole view, where it knows how.
    static func solid(_ view: UIView) {
        if view.layer.responds(to: NSSelectorFromString("setHitTestsAsOpaque:")) { view.layer.setValue(true, forKey: "hitTestsAsOpaque") }
    }
    override func accessibilityActivate() -> Bool { tapped(); return true }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        watch?.invalidate(); watch = nil
        guard window != nil else { return }
        readPad()
        // The controller is turned on and arranged inside the game, which doesn't tell.
        let timer = Timer(timeInterval: 2.5, repeats: true) { [weak self] _ in MainActor.assumeIsolatedCompat { self?.readPad() } }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }
    private func readPad() {
        guard !isHidden, !dragging, let uuid = owner?.gameUUID else { return }
        let next = StrataPads.load(MultitaskDockManager.shared.key(uuid))
        guard next != pad else { return }
        pad = next
        UIView.animate(withDuration: 0.3, delay: 0, options: .allowUserInteraction) { self.place() }
    }
    required init?(coder: NSCoder) { fatalError() }

    private var sideKey: String {
        guard let size = superview?.bounds.size else { return Self.placeKey }
        return Self.placeKey + (size.width > size.height ? "Wide" : "Tall")
    }
    private var insets: UIEdgeInsets { (superview?.window ?? owner?.view.window)?.safeAreaInsets ?? .zero }
    @objc func place() {
        guard !isHidden, !dragging, let parent = superview, parent.bounds.width > 1 else { return }
        let inset = insets
        let spot = StrataPlaces.handle(LCUtils.appGroupUserDefault.string(forKey: sideKey) ?? "top:0.5", size: parent.bounds.size,
                                       insets: .init(top: inset.top, left: inset.left, bottom: inset.bottom, right: inset.right),
                                       blocked: pad?.covered(width: Double(parent.bounds.width), height: Double(parent.bounds.height), top: Double(inset.top), left: Double(inset.left), right: Double(inset.right), bottom: Double(inset.bottom)) ?? [])
        let upright = spot.edge == .left || spot.edge == .right
        func turned(_ long: CGFloat, _ short: CGFloat) -> CGSize { upright ? CGSize(width: short, height: long) : CGSize(width: long, height: short) }
        bounds.size = turned(StrataPlaces.reach.width, StrataPlaces.reach.height)
        pill.bounds.size = turned(54, 22)
        pill.center = CGPoint(x: bounds.midX, y: bounds.midY)
        line.bounds.size = turned(32, 4)
        line.center = CGPoint(x: pill.bounds.midX, y: pill.bounds.midY)
        center = spot.center
        panel?.settle(in: room)
        if let controls { placeControls(controls, edge: spot.edge) }
        // Only when needed: changing the order asks for another layout, which comes back here.
        let order = [self, panel, controls].compactMap { $0 as UIView? }
        if Array(parent.subviews.suffix(order.count)) != order { order.forEach(parent.bringSubviewToFront) }
    }
    private var room: CGRect {
        guard let parent = superview else { return .zero }
        return parent.bounds.inset(by: insets).insetBy(dx: 8, dy: 8)
    }
    /// Quiet until it is needed, but never gone.
    private func rest() {
        idle?.cancel()
        pill.alpha = 1
        let work = DispatchWorkItem { [weak self] in
            self?.closeControls()
            UIView.animate(withDuration: 0.7, delay: 0, options: .allowUserInteraction) { self?.pill.alpha = 0.5 }
        }
        idle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (controls == nil ? 3 : 7), execute: work)
    }
    private func tapped() {
        if controls == nil { openControls() } else { closeControls() }
        rest()
    }
    @objc private func pressed(_ press: UILongPressGestureRecognizer) {
        guard let parent = superview else { return }
        let point = press.location(in: parent)
        switch press.state {
        case .began:
            start = point; home = center; dragging = false; pressedAt = CACurrentMediaTime()
            idle?.cancel()
            UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) { self.pill.alpha = 1; self.pill.transform = CGAffineTransform(scaleX: 1.14, y: 1.14) }
        case .changed:
            // A thumb is never quite still.
            if !dragging, hypot(point.x - start.x, point.y - start.y) > 14 { dragging = true; closeControls() }
            if dragging { center = CGPoint(x: home.x + point.x - start.x, y: home.y + point.y - start.y) }
        case .ended, .cancelled, .failed:
            UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) { self.pill.transform = .identity }
            guard dragging else {
                // A thumb that only rested there didn’t ask for anything.
                if press.state == .ended, CACurrentMediaTime() - pressedAt < 0.6 { UIImpactFeedbackGenerator(style: .light).impactOccurred(); tapped() } else { rest() }
                return
            }
            dragging = false
            LCUtils.appGroupUserDefault.set(StrataPlaces.snap(center, size: parent.bounds.size), forKey: sideKey)
            UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0, options: .allowUserInteraction) { self.place() }
            rest()
        default: break
        }
    }

    // MARK: The controls

    private struct Tool { let title: String; let symbol: String; let red: Bool; let act: () -> Void }
    private var tools: [Tool] {
        guard let owner else { return [] }
        var list = [Tool(title: "Guide", symbol: "book.pages", red: false) { [weak self] in self?.open(.guide) },
                    Tool(title: "Notes", symbol: "note.text", red: false) { [weak self] in self?.open(.notes) },
                    Tool(title: "Controller", symbol: "gamecontroller.fill", red: false) { StrataFloatingPad.shared.summon() }]
        if !owner.immersivePresented {
            list.append(Tool(title: "Corner", symbol: "rectangle.inset.bottomright.filled", red: false) { [weak owner] in owner?.shrinkToCorner() })
            list.append(Tool(title: "Window", symbol: "macwindow", red: false) { [weak owner] in owner?.maximizeWindow() })
            if owner.canShareScreen { list.append(Tool(title: "Split", symbol: "rectangle.split.2x1", red: false) { [weak owner] in owner?.shareScreen() }) }
        }
        if let next = MultitaskDockManager.shared.next(after: owner.gameUUID) {
            list.append(Tool(title: "Next game", symbol: "rectangle.2.swap", red: false) { [weak owner] in MultitaskDockManager.shared.switchTo(next.appUUID, from: owner) })
        }
        list.append(Tool(title: StrataPadHost.shared.on ? "Co-op off" : "Co-op", symbol: "person.2.fill", red: false) { StrataFloatingPad.shared.coopSwitch() })
        list.append(Tool(title: "Omni", symbol: "house.fill", red: false) { [weak owner] in owner?.minimizeWindow() })
        list.append(Tool(title: asked ? "Sure?" : "Close", symbol: asked ? "exclamationmark.octagon.fill" : "power", red: true) { [weak self] in self?.close() })
        return list
    }
    private func close() {
        let asks = LCUtils.appGroupUserDefault.object(forKey: StrataReturn.confirmKey) as? Bool ?? true
        guard !asks || asked else { asked = true; closeControls(keepsAnswer: true); openControls(); rest(); return }
        closeControls()
        owner?.closeWindow()
    }
    private func openControls() {
        guard let parent = superview else { return }
        let tools = self.tools, columns = parent.bounds.width > parent.bounds.height ? tools.count : 4
        let column = UIStackView()
        column.axis = .vertical; column.spacing = 4
        for start in stride(from: 0, to: tools.count, by: max(1, columns)) {
            let row = UIStackView()
            row.spacing = 4
            for tool in tools[start..<min(tools.count, start + columns)] { row.addArrangedSubview(button(tool)) }
            // A shorter second row stays under the first buttons.
            if tools.count > columns { while row.arrangedSubviews.count < columns { let gap = UIView(); gap.widthAnchor.constraint(equalToConstant: 66).isActive = true; row.addArrangedSubview(gap) } }
            column.addArrangedSubview(row)
        }
        let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        glass.layer.cornerRadius = 24; glass.layer.cornerCurve = .continuous; glass.clipsToBounds = true
        glass.contentView.backgroundColor = UIColor(white: 0, alpha: 0.28); Self.solid(glass)
        glass.layer.borderWidth = 0.5; glass.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        column.translatesAutoresizingMaskIntoConstraints = false
        glass.contentView.addSubview(column)
        NSLayoutConstraint.activate([column.topAnchor.constraint(equalTo: glass.contentView.topAnchor, constant: 8), column.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor, constant: -8),
                                     column.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 8), column.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -8)])
        let fitted = column.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        glass.bounds.size = CGSize(width: fitted.width + 16, height: fitted.height + 16)
        parent.addSubview(glass)
        controls = glass
        place()
        glass.alpha = 0; glass.transform = CGAffineTransform(scaleX: 0.86, y: 0.86)
        UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0, options: .allowUserInteraction) { glass.alpha = 1; glass.transform = .identity }
    }
    private func button(_ tool: Tool) -> UIButton {
        var look = UIButton.Configuration.plain()
        look.image = UIImage(systemName: tool.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        look.imagePlacement = .top; look.imagePadding = 6
        look.baseForegroundColor = tool.red ? .systemRed : .white
        look.contentInsets = .zero
        look.attributedTitle = AttributedString(tool.title.ui, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 11, weight: .medium)]))
        let button = UIButton(configuration: look, primaryAction: UIAction { [weak self] _ in
            // Close asks once more in its own place.
            if !tool.red { self?.closeControls() }
            tool.act()
        })
        button.widthAnchor.constraint(equalToConstant: 66).isActive = true
        button.heightAnchor.constraint(equalToConstant: 56).isActive = true
        return button
    }
    private func placeControls(_ view: UIView, edge: StrataPlaces.Edge) {
        let room = self.room, size = view.bounds.size
        var spot = center
        switch edge {
        case .top: spot.y = frame.maxY + size.height / 2
        case .bottom: spot.y = frame.minY - size.height / 2
        case .left: spot.x = frame.maxX + size.width / 2
        case .right: spot.x = frame.minX - size.width / 2
        }
        view.center = CGPoint(x: min(max(room.minX + size.width / 2, spot.x), max(room.minX + size.width / 2, room.maxX - size.width / 2)),
                              y: min(max(room.minY + size.height / 2, spot.y), max(room.minY + size.height / 2, room.maxY - size.height / 2)))
    }
    private func closeControls(keepsAnswer: Bool = false) {
        if !keepsAnswer { asked = false }
        guard let view = controls else { return }
        controls = nil
        view.isUserInteractionEnabled = false
        UIView.animate(withDuration: 0.16, animations: { view.alpha = 0 }) { _ in view.removeFromSuperview() }
    }

    // MARK: Guide and notes

    private func open(_ page: StrataGuidePanel.Page) {
        guard let parent = superview, let owner else { return }
        if let panel { if panel.page == page { closePanel() } else { panel.page = page }; return }
        let panel = StrataGuidePanel(game: owner.title ?? "", key: MultitaskDockManager.shared.key(owner.gameUUID ?? ""), page: page) { [weak self] in self?.closePanel() }
        parent.addSubview(panel)
        self.panel = panel
        place()
        panel.alpha = 0; panel.transform = CGAffineTransform(translationX: 0, y: 24)
        UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: .allowUserInteraction) { panel.alpha = panel.strength; panel.transform = .identity }
    }
    @objc func closePanel() {
        closeControls()
        guard let panel else { return }
        self.panel = nil
        panel.finish()
        UIView.animate(withDuration: 0.2, animations: { panel.alpha = 0 }) { _ in panel.removeFromSuperview() }
    }
}

@available(iOS 16.0, *)
extension MultitaskDockManager {
    /// The game's name in Omni's lists, or its folder if it has none.
    func key(_ folder: String) -> String {
        guard let info = apps.first(where: { $0.appUUID == folder })?.appInfo else { return folder }
        return (info.isShared ? "shared:" : "local:") + (info.relativeBundlePath ?? info.bundleIdentifier() ?? folder)
    }
}

/// A walkthrough, map or video over the game, and notes about it. The game underneath is left as it is.
@available(iOS 16.0, *)
final class StrataGuidePanel: UIView, WKNavigationDelegate, WKUIDelegate, UITextFieldDelegate, UITextViewDelegate {
    enum Page: Int { case guide, notes }
    static let pagesKey = "StrataGuidePages", notesKey = "StrataGameNotes", frameKey = "StrataGuideFrame", strengthKey = "StrataGuideStrength"
    var page: Page { didSet { show() } }
    private(set) var strength: CGFloat = 1
    private let game: String, key: String, closed: () -> Void
    private let tabs = UISegmentedControl(items: ["Guide", "Notes"]), field = UITextField(), notes = UITextView(), content = UIView(), grip = UIImageView()
    private var webTools: UIStackView!
    private var web: WKWebView?
    private var room = CGRect.zero
    private var keyboard: CGFloat = 0
    private var watchers: [NSObjectProtocol] = []
    private var defaults: UserDefaults { LCUtils.appGroupUserDefault }

    init(game: String, key: String, page: Page, closed: @escaping () -> Void) {
        self.game = game; self.key = key; self.page = page; self.closed = closed
        super.init(frame: .zero)
        let saved = defaults.double(forKey: Self.strengthKey)
        strength = saved > 0.3 ? min(1, CGFloat(saved)) : 1
        build(); show(); watchKeyboard()
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { watchers.forEach { NotificationCenter.default.removeObserver($0) } }

    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system, primaryAction: UIAction { _ in action() })
        button.setImage(UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)), for: .normal)
        button.tintColor = .white; button.accessibilityLabel = label
        button.widthAnchor.constraint(equalToConstant: 36).isActive = true
        return button
    }
    private func build() {
        overrideUserInterfaceStyle = .dark
        backgroundColor = UIColor(white: 0, alpha: 0.3); StrataPlayHandle.solid(self)
        layer.cornerRadius = 22; layer.cornerCurve = .continuous; clipsToBounds = true
        layer.borderWidth = 0.5; layer.borderColor = UIColor.white.withAlphaComponent(0.2).cgColor
        let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
        glass.frame = bounds; glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(glass)

        tabs.addAction(UIAction { [weak self] _ in guard let self else { return }; self.page = Page(rawValue: self.tabs.selectedSegmentIndex) ?? .guide }, for: .valueChanged)
        let spacer = UIView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let head = UIStackView(arrangedSubviews: [tabs, spacer, icon("circle.lefthalf.filled", "See-through") { [weak self] in self?.fade() }, icon("xmark", "Close") { [weak self] in self?.closed() }])
        head.alignment = .center
        head.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(moved(_:))))

        field.placeholder = "Search or address"
        field.font = .systemFont(ofSize: 15); field.textColor = .white
        field.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        field.layer.cornerRadius = 10; field.layer.cornerCurve = .continuous
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 1)); field.leftViewMode = .always
        field.clearButtonMode = .whileEditing; field.returnKeyType = .go; field.keyboardType = .webSearch
        field.autocapitalizationType = .none; field.autocorrectionType = .no
        field.delegate = self
        field.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let find = icon("sparkle.magnifyingglass", "Find for this game") {}
        find.showsMenuAsPrimaryAction = true
        find.menu = UIMenu(children: [("Walkthrough", "map", "walkthrough", false), ("Videos", "play.rectangle", "guide", true), ("Map", "mappin.and.ellipse", "interactive map", false), ("Tips", "lightbulb", "tips", false)].map { (title: String, symbol: String, word: String, videos: Bool) in
            UIAction(title: title.ui, image: UIImage(systemName: symbol)) { [weak self] _ in self?.find(word, videos: videos) }
        })
        webTools = UIStackView(arrangedSubviews: [icon("chevron.left", "Back") { [weak self] in self?.web?.goBack() }, field, find])
        webTools.spacing = 2; webTools.alignment = .center

        notes.backgroundColor = .clear; notes.textColor = .white; notes.font = .systemFont(ofSize: 16)
        notes.delegate = self; notes.keyboardDismissMode = .interactive
        notes.text = (defaults.dictionary(forKey: Self.notesKey) as? [String: String])?[key] ?? ""

        let column = UIStackView(arrangedSubviews: [head, webTools, content])
        column.axis = .vertical; column.spacing = 8
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        let bottom = column.bottomAnchor.constraint(equalTo: bottomAnchor)
        // The panel has no size for a moment.
        bottom.priority = .defaultHigh
        let right = column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
        right.priority = .defaultHigh
        NSLayoutConstraint.activate([column.topAnchor.constraint(equalTo: topAnchor, constant: 8), column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10), right, bottom])

        grip.image = UIImage(systemName: "arrow.up.left.and.arrow.down.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold))
        grip.tintColor = UIColor.white.withAlphaComponent(0.7); grip.contentMode = .center
        grip.backgroundColor = UIColor.black.withAlphaComponent(0.35); grip.layer.cornerRadius = 14
        grip.isUserInteractionEnabled = true
        grip.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(resized(_:))))
        addSubview(grip)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        // The corner that has room to grow.
        grip.frame = CGRect(x: bounds.maxX - 34, y: bounds.maxY - 34, width: 28, height: 28)
        bringSubviewToFront(grip)
    }
    private func show() {
        tabs.selectedSegmentIndex = page.rawValue
        webTools.isHidden = page == .notes
        endEditing(true)
        let shown: UIView
        if page == .guide { shown = browser() } else { shown = notes }
        for view in content.subviews where view !== shown { view.removeFromSuperview() }
        shown.frame = content.bounds; shown.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if shown.superview == nil { content.addSubview(shown) }
    }

    // MARK: Guide

    private func browser() -> WKWebView {
        if let web { return web }
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = .default()
        setup.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: content.bounds, configuration: setup)
        view.isOpaque = false; view.backgroundColor = .clear
        view.allowsBackForwardNavigationGestures = true
        view.navigationDelegate = self; view.uiDelegate = self
        web = view
        // Where this game's guide was left.
        let last = (defaults.dictionary(forKey: Self.pagesKey) as? [String: String])?[key].flatMap { URL(string: $0) }
        if let last { view.load(URLRequest(url: last)) } else { find("walkthrough", videos: false) }
        return view
    }
    private func find(_ words: String, videos: Bool) {
        if let url = StrataPlaces.search((game + " " + words).trimmingCharacters(in: .whitespaces), videos: videos) { web?.load(URLRequest(url: url)) }
    }
    func textFieldDidBeginEditing(_ textField: UITextField) { textField.selectAll(nil) }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if let url = StrataPlaces.address(textField.text ?? "") { web?.load(URLRequest(url: url)) }
        textField.resignFirstResponder()
        return true
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard !field.isEditing else { return }
        field.text = webView.url?.host.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { remember() }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        ["http", "https", "about", "blob", "data"].contains(action.request.url?.scheme?.lowercased() ?? "") ? .allow : .cancel
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil { webView.load(action.request) }
        return nil
    }
    private func remember() {
        guard let url = web?.url, url.scheme == "https" || url.scheme == "http" else { return }
        var all = defaults.dictionary(forKey: Self.pagesKey) as? [String: String] ?? [:]
        all[key] = url.absoluteString
        defaults.set(all, forKey: Self.pagesKey)
    }

    // MARK: Notes

    func textViewDidEndEditing(_ textView: UITextView) { saveNotes() }
    private func saveNotes() {
        var all = defaults.dictionary(forKey: Self.notesKey) as? [String: String] ?? [:]
        let text = notes.text ?? ""
        guard all[key] ?? "" != text else { return }
        all[key] = text.isEmpty ? nil : text
        defaults.set(all, forKey: Self.notesKey)
    }

    // MARK: Place

    private var frameName: String { Self.frameKey + (room.width > room.height ? "Wide" : "Tall") }
    func settle(in room: CGRect) {
        self.room = room
        guard room.width > 1, transform == .identity else { return }
        var free = room
        // The keyboard would cover what is typed.
        if keyboard > 0 { free.size.height = max(150, min(room.height, (superview?.bounds.height ?? room.maxY) - keyboard - 8 - room.minY)) }
        var place = StrataPlaces.panel(defaults.array(forKey: frameName) as? [Double], in: room)
        if keyboard > 0 { place.size.height = min(place.height, free.height); place.origin.y = min(place.minY, free.maxY - place.height) }
        if place != frame { frame = place }
    }
    private func keepPlace() { defaults.set(StrataPlaces.part(frame, of: room), forKey: frameName) }
    @objc private func moved(_ pan: UIPanGestureRecognizer) {
        guard keyboard == 0 else { return }
        let move = pan.translation(in: superview); pan.setTranslation(.zero, in: superview)
        frame = frame.offsetBy(dx: move.x, dy: move.y)
        if pan.state == .ended || pan.state == .cancelled { land() }
    }
    @objc private func resized(_ pan: UIPanGestureRecognizer) {
        guard keyboard == 0 else { return }
        let move = pan.translation(in: superview); pan.setTranslation(.zero, in: superview)
        frame.size = CGSize(width: max(260, frame.width + move.x), height: max(170, frame.height + move.y))
        if pan.state == .ended || pan.state == .cancelled { land() }
    }
    private func land() {
        let next = StrataPlaces.keep(frame, in: room)
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0, options: .allowUserInteraction) { self.frame = next; self.layoutIfNeeded() }
        keepPlace()
    }
    private func fade() {
        strength = strength > 0.9 ? 0.8 : strength > 0.7 ? 0.55 : 1
        defaults.set(Double(strength), forKey: Self.strengthKey)
        UIView.animate(withDuration: 0.2) { self.alpha = self.strength }
    }
    private func watchKeyboard() {
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardWillHideNotification] {
            watchers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero, hides = note.name == UIResponder.keyboardWillHideNotification
                MainActor.assumeIsolatedCompat {
                    guard let self, let parent = self.superview else { return }
                    let typing = self.field.isEditing || self.notes.isFirstResponder
                    self.keyboard = hides || !typing ? 0 : max(0, parent.bounds.maxY - parent.convert(end, from: nil).minY)
                    UIView.animate(withDuration: 0.25) { self.settle(in: self.room); self.layoutIfNeeded() }
                }
            })
        }
    }
    /// Before it goes: nothing typed is lost, and a video stops.
    func finish() {
        endEditing(true); saveNotes(); remember()
        web?.stopLoading(); web?.loadHTMLString("", baseURL: nil)
        web?.navigationDelegate = nil; web = nil
    }
}
