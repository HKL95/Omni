import UIKit
import WebKit

/// What a game in windows can do, at the edge of the screen while it is full screen and in its bar otherwise.
/// Everything here belongs to Omni and sits above the game; the game itself never notices.
@available(iOS 16.0, *)
@MainActor @objc class StrataWindowTools: NSObject {
    private weak var window: DecoratedAppSceneViewController?
    private let game: String, name: String
    private var handle: StrataWindowHandle?
    private var card: StrataToolCard?
    private var lastSize = CGSize.zero
    private var panels: [StrataGamePanel.Kind: StrataGamePanel] = [:]

    @objc init(window: DecoratedAppSceneViewController, name: String?) {
        self.window = window
        self.game = window.strataGame ?? ""
        self.name = name ?? "Game"
        super.init()
    }

    private struct Tool { let title: String, icon: String; var danger = false; let run: () -> Void }

    private func tools() -> [Tool] {
        guard let window else { return [] }
        var list = [
            Tool(title: "Guide", icon: "book") { [weak self] in self?.toggle(.guide) },
            Tool(title: "Notes", icon: "note.text") { [weak self] in self?.toggle(.notes) },
            Tool(title: "Corner", icon: "rectangle.inset.bottomright.filled") { [weak window] in window?.strataGoCorner() },
            Tool(title: "Over other apps", icon: "pip.enter") { [weak window] in window?.strataOverApps() },
        ]
        guard window.immersivePresented else { return list }
        list += [
            Tool(title: "Smaller window", icon: "arrow.down.right.and.arrow.up.left") { [weak window] in window?.strataMakeWindow() },
            Tool(title: "Put away", icon: "minus") { [weak window] in window?.minimizeWindow() },
            Tool(title: "Close game", icon: "xmark", danger: true) { [weak window] in window?.closeWindow() },
        ]
        return list
    }
    /// For the menu behind a window's name.
    @objc func menuItems() -> [UIMenuElement] {
        tools().map { tool in UIAction(title: tool.title, image: UIImage(systemName: tool.icon)) { _ in tool.run() } }
    }

    /// Called whenever the window changes its shape or is put away.
    @objc func update() {
        guard let window else { return }
        let full = window.immersivePresented
        closeCard()
        if full, window.strataWindow {
            if handle == nil { handle = StrataWindowHandle { [weak self] in self?.openCard() } }
            if let handle, let view = window.view { view.addSubview(handle); handle.place() }
        } else {
            handle?.removeFromSuperview()
            handle = nil
        }
        let shown = full || !(window.view.isHidden || window.strataCorner)
        let home: UIView = full ? window.view : MultitaskDockManager.shared.windowHostingView
        for panel in panels.values {
            panel.isHidden = !shown
            panel.endEditing(true)
            guard shown else { continue }
            if panel.superview !== home { home.addSubview(panel) }
            panel.fit()
        }
    }
    /// The screen was turned under a full-screen game.
    @objc func layout() {
        guard let window, let size = window.view?.bounds.size, size != lastSize else { return }
        lastSize = size
        handle?.place()
        panels.values.forEach { $0.fit() }
    }
    @objc func end() {
        closeCard()
        handle?.removeFromSuperview()
        handle = nil
        panels.values.forEach { $0.close() }
        panels = [:]
    }

    private func toggle(_ kind: StrataGamePanel.Kind) {
        if let open = panels.removeValue(forKey: kind) { open.close(); return }
        guard let window else { return }
        let home: UIView = window.immersivePresented ? window.view : MultitaskDockManager.shared.windowHostingView
        let panel = StrataGamePanel(kind: kind, game: game, name: name) { [weak self] in self?.panels[kind] = nil }
        panels[kind] = panel
        home.addSubview(panel)
        panel.open()
    }

    private func openCard() {
        guard let window, let handle, card == nil, let view = window.view else { return }
        let card = StrataToolCard(rows: tools().map { ($0.title, $0.icon, $0.danger, $0.run) }) { [weak self] in self?.closeCard() }
        card.frame = view.bounds
        card.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(card)
        card.open(beside: handle)
        handle.isHidden = true
        self.card = card
    }
    private func closeCard() {
        guard let card else { return }
        self.card = nil
        handle?.isHidden = false
        handle?.rest()
        UIView.animate(withDuration: 0.18, animations: { card.alpha = 0 }) { _ in card.removeFromSuperview() }
    }
}

/// A thin grip at the edge. Tap it for the tools, drag it anywhere along either side.
@available(iOS 16.0, *)
private final class StrataWindowHandle: UIView {
    private let pill = UIView()
    private let tapped: () -> Void
    private(set) var right = true
    private var height: CGFloat = 0.25
    private var resting: Task<Void, Never>?

    init(tapped: @escaping () -> Void) {
        self.tapped = tapped
        super.init(frame: CGRect(x: 0, y: 0, width: 26, height: 64))
        if let saved = LCUtils.appGroupUserDefault.array(forKey: StrataWindowPlace.handleKey) as? [Double], saved.count == 2 {
            right = saved[0] > 0.5
            height = CGFloat(min(1, max(0, saved[1])))
        }
        pill.backgroundColor = .white
        pill.layer.cornerRadius = 2.5
        pill.layer.shadowColor = UIColor.black.cgColor
        pill.layer.shadowOpacity = 0.5
        pill.layer.shadowRadius = 3
        pill.layer.shadowOffset = .zero
        pill.isUserInteractionEnabled = false
        addSubview(pill)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Window tools"
    }
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToSuperview() { super.didMoveToSuperview(); place(); rest() }
    override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); place() }
    override func accessibilityActivate() -> Bool { tapped(); return true }

    func place() {
        guard let superview else { return }
        let room = superview.bounds.inset(by: superview.safeAreaInsets)
        guard room.height > bounds.height else { return }
        let y = room.minY + (room.height - bounds.height) * height
        frame.origin = CGPoint(x: right ? superview.bounds.maxX - bounds.width : 0, y: y)
        autoresizingMask = [right ? .flexibleLeftMargin : .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
        pill.frame = CGRect(x: right ? bounds.width - 9 : 4, y: 10, width: 5, height: bounds.height - 20)
    }
    /// Fades, so that it doesn't get in the way of the picture.
    func rest() {
        resting?.cancel()
        alpha = 0.9
        resting = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            UIView.animate(withDuration: 0.6, delay: 0, options: .allowUserInteraction) { self?.alpha = 0.28 }
        }
    }
    @objc private func tap() { tapped() }
    @objc private func drag(_ sender: UIPanGestureRecognizer) {
        guard let superview else { return }
        resting?.cancel()
        alpha = 0.9
        let point = sender.location(in: superview)
        center = point
        guard sender.state == .ended || sender.state == .cancelled else { return }
        let room = superview.bounds.inset(by: superview.safeAreaInsets)
        right = point.x > superview.bounds.midX
        height = min(1, max(0, (point.y - bounds.height / 2 - room.minY) / max(1, room.height - bounds.height)))
        LCUtils.appGroupUserDefault.set([right ? 1.0 : 0.0, Double(height)], forKey: StrataWindowPlace.handleKey)
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0) { self.place() }
        rest()
    }
}

/// The tools themselves, beside the grip. A tap anywhere else closes them.
@available(iOS 16.0, *)
private final class StrataToolCard: UIView, UIGestureRecognizerDelegate {
    private let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
    private let close: () -> Void
    private var armed: UIButton?

    init(rows: [(title: String, icon: String, danger: Bool, run: () -> Void)], close: @escaping () -> Void) {
        self.close = close
        super.init(frame: .zero)
        let outside = UITapGestureRecognizer(target: self, action: #selector(leave))
        outside.delegate = self
        addGestureRecognizer(outside)
        glass.layer.cornerRadius = 20
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.layer.borderWidth = 0.5
        glass.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        addSubview(glass)
        let height: CGFloat = 40, width: CGFloat = 196
        for (index, row) in rows.enumerated() {
            var look = UIButton.Configuration.plain()
            look.title = row.title
            look.image = UIImage(systemName: row.icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium))
            look.imagePadding = 12
            look.baseForegroundColor = row.danger ? .systemRed : .white
            look.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 12)
            look.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { old in var new = old; new.uiKit.font = UIFont.systemFont(ofSize: 15, weight: .medium); return new }
            let button = UIButton(configuration: look)
            button.contentHorizontalAlignment = .leading
            button.frame = CGRect(x: 0, y: 6 + CGFloat(index) * height, width: width, height: height)
            button.addAction(UIAction { [weak self, weak button] _ in
                // Closing loses what isn't saved, so it takes a second tap.
                if row.danger, let button, self?.armed !== button {
                    self?.armed = button
                    button.configuration?.title = "Tap again to close"
                    return
                }
                self?.close()
                row.run()
            }, for: .touchUpInside)
            glass.contentView.addSubview(button)
        }
        glass.frame.size = CGSize(width: width, height: CGFloat(rows.count) * height + 12)
    }
    required init?(coder: NSCoder) { fatalError() }

    func open(beside handle: StrataWindowHandle) {
        let room = bounds.inset(by: superview?.safeAreaInsets ?? .zero).insetBy(dx: 8, dy: 6)
        let x = handle.right ? room.maxX - glass.bounds.width : room.minX
        let y = max(room.minY, min(room.maxY - glass.bounds.height, handle.center.y - glass.bounds.height / 2))
        glass.frame.origin = CGPoint(x: x, y: y)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        glass.alpha = 0
        glass.transform = CGAffineTransform(translationX: handle.right ? 30 : -30, y: 0).scaledBy(x: 0.94, y: 0.94)
        UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.84, initialSpringVelocity: 0, options: .allowUserInteraction) {
            self.glass.alpha = 1
            self.glass.transform = .identity
        }
    }
    @objc private func leave() { close() }
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { !(touch.view?.isDescendant(of: glass) ?? false) }
}

/// A guide or the player's notes beside the game: movable, resizable and see-through.
@available(iOS 16.0, *)
private final class StrataGamePanel: UIView, WKNavigationDelegate, WKUIDelegate, UITextViewDelegate, UITextFieldDelegate {
    enum Kind: String { case guide, notes }
    private let kind: Kind, game: String, name: String
    private let closed: () -> Void
    private let bar = UIStackView()
    private let grip = UIImageView(image: UIImage(systemName: "arrow.down.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
    private let address = UITextField()
    private var web: WKWebView?
    private var notes: UITextView?
    private var saving: Task<Void, Never>?
    /// Where a panel was, until Omni is closed.
    private static var places: [String: CGRect] = [:]
    private var placeKey: String { let room = self.room; return kind.rawValue + (room.width > room.height ? "wide" : "tall") }
    private var room: CGRect { superview.map { $0.bounds.inset(by: $0.safeAreaInsets).insetBy(dx: 6, dy: 6) } ?? .zero }

    init(kind: Kind, game: String, name: String, closed: @escaping () -> Void) {
        self.kind = kind; self.game = game; self.name = name; self.closed = closed
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 260))
        overrideUserInterfaceStyle = .dark
        backgroundColor = UIColor(white: 0.09, alpha: 1)
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5
        layer.borderColor = UIColor.white.withAlphaComponent(0.25).cgColor
        clipsToBounds = true
        bar.alignment = .center
        bar.spacing = 2
        addSubview(bar)
        if kind == .guide { makeGuide() } else { makeNotes() }
        bar.addArrangedSubview(button("circle.lefthalf.filled", "See-through") { [weak self] in self?.fade() })
        bar.addArrangedSubview(button("xmark", "Close") { [weak self] in self?.close() })
        bar.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(move(_:))))
        grip.tintColor = .white.withAlphaComponent(0.6)
        grip.contentMode = .center
        grip.isUserInteractionEnabled = true
        grip.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(resize(_:))))
        addSubview(grip)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func button(_ icon: String, _ label: String, _ run: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)), for: .normal)
        button.tintColor = .white
        button.accessibilityLabel = label
        button.widthAnchor.constraint(equalToConstant: 36).isActive = true
        button.heightAnchor.constraint(equalToConstant: 38).isActive = true
        button.addAction(UIAction { _ in run() }, for: .touchUpInside)
        return button
    }
    private func makeGuide() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        self.web = web
        addSubview(web)
        address.placeholder = "Search"
        address.font = .systemFont(ofSize: 14)
        address.textColor = .white
        address.returnKeyType = .go
        address.autocorrectionType = .no
        address.autocapitalizationType = .none
        address.clearButtonMode = .whileEditing
        address.delegate = self
        bar.addArrangedSubview(button("chevron.left", "Back") { [weak self] in self?.web?.goBack() })
        bar.addArrangedSubview(address)
        let saved = (LCUtils.appGroupUserDefault.dictionary(forKey: "StrataGuidePages") as? [String: String])?[game]
        if let url = saved.flatMap({ URL(string: $0) }) ?? search("\(name) walkthrough") { web.load(URLRequest(url: url)) }
    }
    private func makeNotes() {
        let title = UILabel()
        title.text = "   Notes"
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.textColor = .white
        bar.addArrangedSubview(title)
        let notes = UITextView()
        notes.backgroundColor = .clear
        notes.textColor = .white
        notes.font = .systemFont(ofSize: 15)
        notes.textContainerInset = UIEdgeInsets(top: 6, left: 10, bottom: 30, right: 10)
        notes.keyboardDismissMode = .interactive
        notes.text = (LCUtils.appGroupUserDefault.dictionary(forKey: "StrataGameNotes") as? [String: String])?[game]
        notes.delegate = self
        self.notes = notes
        addSubview(notes)
    }
    private func search(_ words: String) -> URL? {
        var parts = URLComponents(string: "https://www.google.com/search")
        parts?.queryItems = [URLQueryItem(name: "q", value: words)]
        return parts?.url
    }

    func open() {
        fit()
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        alpha = 0
        transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0, options: .allowUserInteraction) { self.alpha = 1; self.transform = .identity }
    }
    func close() {
        if saving != nil { keepNotes() }
        endEditing(true)
        web?.stopLoading()
        web?.navigationDelegate = nil
        removeFromSuperview()
        closed()
    }
    /// Beside the game's middle at first, then where it was left. Never outside the screen.
    func fit() {
        let room = self.room
        guard room.width > 100, room.height > 100 else { return }
        let wide = room.width > room.height
        let size = CGSize(width: wide ? min(340, room.width * 0.42) : min(room.width, 360), height: wide ? room.height * 0.86 : room.height * 0.4)
        let usual = CGRect(x: kind == .guide ? room.minX : room.maxX - size.width, y: wide ? room.midY - size.height / 2 : room.minY + 40, width: size.width, height: size.height)
        frame = StrataWindowPlace.fit(Self.places[placeKey] ?? usual, room: room)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        bar.frame = CGRect(x: 6, y: 2, width: bounds.width - 12, height: 40)
        let body = CGRect(x: 0, y: 42, width: bounds.width, height: max(0, bounds.height - 42))
        web?.frame = body
        notes?.frame = body
        grip.frame = CGRect(x: bounds.width - 34, y: bounds.height - 34, width: 34, height: 34)
    }
    private func fade() {
        let next: CGFloat = alpha > 0.9 ? 0.75 : alpha > 0.6 ? 0.5 : 1
        UIView.animate(withDuration: 0.2) { self.alpha = next }
    }
    @objc private func move(_ sender: UIPanGestureRecognizer) {
        let change = sender.translation(in: superview)
        sender.setTranslation(.zero, in: superview)
        frame = StrataWindowPlace.fit(frame.offsetBy(dx: change.x, dy: change.y), room: room)
        Self.places[placeKey] = frame
    }
    @objc private func resize(_ sender: UIPanGestureRecognizer) {
        let change = sender.translation(in: superview), room = self.room
        sender.setTranslation(.zero, in: superview)
        var new = frame
        new.size.width = min(room.maxX - new.minX, new.width + change.x)
        new.size.height = min(room.maxY - new.minY, new.height + change.y)
        frame = StrataWindowPlace.fit(new, room: room)
        Self.places[placeKey] = frame
    }

    private func keep(_ text: String?, _ key: String) {
        var all = LCUtils.appGroupUserDefault.dictionary(forKey: key) as? [String: String] ?? [:]
        all[game] = text
        LCUtils.appGroupUserDefault.set(all, forKey: key)
    }
    func textViewDidChange(_ textView: UITextView) {
        saving?.cancel()
        saving = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            if !Task.isCancelled { self?.keepNotes() }
        }
    }
    private func keepNotes() {
        saving?.cancel()
        saving = nil
        let text = notes?.text ?? ""
        keep(text.isEmpty ? nil : text, "StrataGameNotes")
    }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        let words = (textField.text ?? "").trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return true }
        var url = search(words)
        if !words.contains(" "), words.contains("."), let typed = URL(string: words.contains("://") ? words : "https://" + words), ["http", "https"].contains(typed.scheme?.lowercased() ?? "") { url = typed }
        if let url { web?.load(URLRequest(url: url)) }
        return true
    }
    // Links stay in the panel, and nothing in it can open another app over the game.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let scheme = action.request.url?.scheme?.lowercased() ?? ""
        return ["http", "https", "about", "blob", "data"].contains(scheme) ? .allow : .cancel
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let url = webView.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        if !address.isFirstResponder { address.text = webView.title.flatMap { $0.isEmpty ? nil : $0 } ?? url.host }
        keep(url.absoluteString, "StrataGuidePages")
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil { webView.load(action.request) }
        return nil
    }
}
