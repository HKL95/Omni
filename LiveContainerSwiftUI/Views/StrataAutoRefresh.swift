import SwiftUI
import BackgroundTasks
import Network

@MainActor final class StrataAutoRefresh: ObservableObject {
    static let shared = StrataAutoRefresh()
    static let identifier = "com.strata.sidestore.refresh"
    static let enabledKey = "StrataAutoRefreshEnabled", leftKey = "StrataRefreshDaysLeft", backgroundKey = "StrataRefreshBackground", cellularKey = "StrataAutoRefreshCellular", withKey = "StrataRefreshWith"
    static let changed = Notification.Name("StrataRefreshChanged")
    private let defaults = LCUtils.appGroupUserDefault
    enum Result { case none, done, failed }
    @Published private(set) var busy = false
    @Published private(set) var status: String
    @Published private(set) var result: Result
    /// Shown for a moment over every interface when Omni refreshes by itself.
    @Published var banner = false
    private var token: UUID?
    private var watchdog: Task<Void, Never>?
    private var own: Task<Void, Never>?
    private var starting: Task<Void, Never>?
    private var backgroundTask: BGTask?
    private let network = NWPathMonitor()
    private var path: NWPath?
    private static let running = "Refreshing…", sent = "Sent to BariStore"
    var way: StrataRefresher {
        StrataRefresher.resolve(chosen: defaults.string(forKey: Self.withKey), bundled: UserDefaults.sideStoreExist(),
                                sideStoreApp: URL(string: "sidestore://").map { UIApplication.shared.canOpenURL($0) } ?? false,
                                signedIn: StrataSavedSession.load() != nil && FileManager.default.fileExists(atPath: LiveBoardBuiltInJIT.pairingURL.path))
    }
    /// Omni can do it by itself, either way.
    private var able: Bool { way == .omni || (way == .sideStore && UserDefaults.sideStoreExist()) }
    var installedExpiry: Date? { StrataRefreshExpiry.installedExpiry() }
    var enabled: Bool { defaults.object(forKey: Self.enabledKey) as? Bool ?? true }
    var inBackground: Bool { defaults.object(forKey: Self.backgroundKey) as? Bool ?? true }
    var daysLeft: Int { StrataRefreshPolicy.daysLeft(saved: defaults.object(forKey: Self.leftKey) as? Int, interval: nil) }
    var lastSuccess: Date? { defaults.object(forKey: "StrataRefreshLastSuccess") as? Date }
    private var lastAttempt: Date? { defaults.object(forKey: "StrataRefreshLastAttempt") as? Date }

    private init() {
        let store = LCUtils.appGroupUserDefault
        let previous = store.string(forKey: "StrataRefreshStatus") ?? ""
        let earlier = store.object(forKey: "StrataRefreshExpiryBefore") as? Date
        store.removeObject(forKey: "StrataRefreshExpiryBefore")
        let stopped = previous.hasPrefix("Refreshing")
        if stopped, let earlier, let now = StrataRefreshExpiry.installedExpiry(), now > earlier {
            // Installing the refreshed Omni closed it before the answer came.
            store.set(Date(), forKey: "StrataRefreshLastSuccess")
            store.set("Refreshed", forKey: "StrataRefreshStatus")
            status = "Refreshed"; result = .done
        } else {
            status = stopped ? "Omni closed before it was done." : previous
            result = previous.isEmpty || previous == Self.sent ? .none : previous.hasPrefix("Refreshed") || previous.hasPrefix("SideStore reported") ? .done : .failed
        }
        if store.object(forKey: Self.leftKey) == nil {
            // Older versions refreshed every few days instead.
            store.set(StrataRefreshPolicy.daysLeft(saved: nil, interval: store.object(forKey: "StrataAutoRefreshDays") as? Int), forKey: Self.leftKey)
        }
        store.set(StrataRefreshPolicy.interval(daysLeft: store.integer(forKey: Self.leftKey)), forKey: "StrataAutoRefreshDays")
        network.pathUpdateHandler = { [weak self] path in Task { @MainActor in self?.path = path } }
        network.start(queue: DispatchQueue(label: "Strata.Refresh.Network"))
    }

    // MARK: By itself
    func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { task in
            MainActor.assumeIsolatedCompat { StrataAutoRefresh.shared.wake(task) }
        }
        schedule()
    }
    /// iOS chooses when, usually while the iPhone charges or rests.
    func schedule() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
        guard enabled, inBackground, able else { return }
        let request = BGProcessingTaskRequest(identifier: Self.identifier)
        request.requiresNetworkConnectivity = true
        request.earliestBeginDate = StrataRefreshPolicy.background(now: Date(), expiry: installedExpiry, lastSuccess: lastSuccess, lastAttempt: lastAttempt, daysLeft: daysLeft)
        try? BGTaskScheduler.shared.submit(request)
    }
    /// In the background no other app can be opened, so the VPN has to be on already.
    private func wake(_ task: BGTask) {
        guard wanted, !busy, StrataVPN.connected else { task.setTaskCompleted(success: false); schedule(); return }
        backgroundTask = task
        task.expirationHandler = { Task { @MainActor in StrataAutoRefresh.shared.cancel(message: "iOS stopped the refresh in the background.") } }
        if way == .omni { beginOwn(interactive: false) } else { begin() }
    }
    private var wanted: Bool {
        enabled && able && StrataRefreshPolicy.wants(now: Date(), expiry: installedExpiry, lastSuccess: lastSuccess, lastAttempt: lastAttempt, daysLeft: daysLeft)
            && defaults.double(forKey: "StrataShortcutRefreshRunningUntil") < Date().timeIntervalSince1970
    }
    /// Whenever Omni comes to the front.
    func checkDue() {
        reloadStatus()
        StrataVPN.listen()
        guard wanted, !busy, starting == nil else { return }
        starting = Task {
            defer { starting = nil }
            // Not while a game or a window is just opening.
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard wanted, !busy, UIApplication.shared.applicationState == .active, !DataManager.shared.model.isJITModalOpen, StrataPlaytime.shared.front?() == nil, !waitsForWiFi else { return }
            // Without a way to connect there is nothing to do by itself.
            guard StrataVPN.connected || StrataVPN.automatic else {
                defaults.set(Date(), forKey: "StrataRefreshLastAttempt")
                finish("Switch the VPN on, then refresh."); show(); return
            }
            show()
            if way == .omni { beginOwn(interactive: false) } else { begin() }
        }
    }
    func settingsChanged() {
        defaults.set(StrataRefreshPolicy.interval(daysLeft: daysLeft), forKey: "StrataAutoRefreshDays")
        objectWillChange.send()
        schedule()
    }
    func reloadStatus() {
        if let value = defaults.string(forKey: "StrataRefreshStatus"), !busy, value != status {
            status = value; result = value == Self.sent ? .none : value.hasPrefix("Refreshed") ? .done : .failed
        }
        objectWillChange.send()
    }
    private func show() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { banner = true }
    }

    // MARK: Refreshing
    func refreshNow() {
        guard !busy else { return }
        if way == .omni { beginOwn(interactive: true) }
        else if way == .bariStore { handOver(StrataBariStore.refresh, failed: "BariStore didn’t open. Is a-Shell installed?", done: Self.sent) }
        else if UserDefaults.sideStoreExist() { begin() }
        else { handOver(URL(string: "sidestore://"), failed: "SideStore didn’t open. Is it installed?", done: "") }
    }
    /// The other app does the refresh and says how it went.
    private func handOver(_ link: URL?, failed: String, done: String) {
        Task {
            await StrataVPN.ready()
            var opened = false
            if let link { opened = await UIApplication.shared.open(link) }
            result = opened ? .none : .failed
            setStatus(opened ? done : failed)
            if !opened { show() }
        }
    }
    /// Omni's own refresh. Only a tap may sign Omni again, which closes it.
    private func beginOwn(interactive: Bool) {
        defaults.set(Date(), forKey: "StrataRefreshLastAttempt")
        if waitsForWiFi { finish("Waiting for Wi-Fi. Mobile data is off below."); return }
        let current = UUID(); token = current
        busy = true; result = .none
        setStatus(Self.running)
        own = Task {
            do {
                let message = try await StrataAppleAccount.shared.runRefresh(interactive: interactive)
                guard token == current else { return }
                finish(nil, done: message)
            } catch {
                guard token == current else { return }
                finish(error.localizedDescription)
            }
        }
    }
    func run() { if !busy { beginOwn(interactive: true) } }
    var mobileOnly: Bool { path.map { $0.usesInterfaceType(.cellular) && !$0.usesInterfaceType(.wifi) && !$0.usesInterfaceType(.wiredEthernet) } ?? false }
    /// Waits up to two seconds for the first news about the network, which an app that was just started doesn't have.
    func networkKnown() async {
        for _ in 0..<20 where path == nil { try? await Task.sleep(nanoseconds: 100_000_000) }
    }
    static func tunnelAnswers(within seconds: Double) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            if await tunnelReachable() { return true }
            try? await Task.sleep(nanoseconds: 500_000_000)
        } while Date() < end && !Task.isCancelled
        return false
    }
    /// Whether something answers at the iPhone's own address, which only the VPN makes reachable.
    static func tunnelReachable() async -> Bool {
        await StrataVPN.ready()
        let defaults = LCUtils.appGroupUserDefault
        let address = (defaults.string(forKey: "StrataJITDeviceAddress") ?? "10.7.0.1").components(separatedBy: "/")[0]
        let port = UInt16(defaults.string(forKey: "StrataJITRemotePairPort") ?? "") ?? 49152
        let connection = NWConnection(host: NWEndpoint.Host(address), port: NWEndpoint.Port(rawValue: port) ?? 49152, using: .tcp)
        let answer = AsyncStream<Bool> { stream in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: stream.yield(true); stream.finish()
                case .failed, .cancelled: stream.yield(false); stream.finish()
                default: break   // "waiting" also means not reachable yet; the time limit below ends it
                }
            }
            connection.start(queue: DispatchQueue(label: "Strata.Refresh.Tunnel"))
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { stream.yield(false); stream.finish() }
        }
        var reachable = false
        for await value in answer { reachable = value; break }
        connection.stateUpdateHandler = nil; connection.cancel()
        return reachable
    }
    private var waitsForWiFi: Bool { !defaults.bool(forKey: Self.cellularKey) && path?.usesInterfaceType(.cellular) == true }
    private func begin() {
        guard #available(iOS 17, *), UserDefaults.sideStoreExist() else { finish("Needs Omni + SideStore and iOS 17."); return }
        guard defaults.double(forKey: "StrataShortcutRefreshRunningUntil") < Date().timeIntervalSince1970 else { finish("Your Shortcut is refreshing already."); return }
        defaults.set(Date(), forKey: "StrataRefreshLastAttempt")
        if waitsForWiFi { finish("Waiting for Wi-Fi. Mobile data is off below."); return }
        let current = UUID(); token = current
        busy = true; result = .none
        defaults.set(installedExpiry, forKey: "StrataRefreshExpiryBefore")
        setStatus(Self.running)
        Task {
            await StrataVPN.ready()
            guard token == current else { return }
            defaults.set(Date().timeIntervalSince1970 + 150, forKey: "StrataNativeRefreshRunningUntil")
            watchdog = Task {
                do { try await Task.sleep(nanoseconds: 120_000_000_000) } catch { return }
                guard token == current else { return }
                cancel(message: "No answer from SideStore. Check the VPN and pairing file.")
            }
            LCUtils.strataRefreshSideStore { error in
                Task { @MainActor in
                    guard StrataAutoRefresh.shared.token == current else { return }
                    StrataAutoRefresh.shared.finish(error)
                }
            }
        }
    }
    func cancel(message: String) {
        guard busy else { return }
        // Clear our token before cancellation can deliver a late completion.
        let began = watchdog != nil
        own?.cancel(); own = nil
        finish(message)
        if began { LCUtils.strataCancelSideStoreRefresh() }
    }
    private func finish(_ error: String?, done: String = "Refreshed") {
        token = nil; watchdog?.cancel(); watchdog = nil; busy = false
        defaults.removeObject(forKey: "StrataNativeRefreshRunningUntil")
        defaults.removeObject(forKey: "StrataRefreshExpiryBefore")
        // A re-signed Omni counts only once it is the one running.
        if error == nil, !done.contains("signed again") { defaults.set(Date(), forKey: "StrataRefreshLastSuccess") }
        result = error == nil ? .done : .failed
        setStatus(error ?? done)
        let task = backgroundTask; backgroundTask = nil
        task?.expirationHandler = nil
        task?.setTaskCompleted(success: error == nil)
        schedule()
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }
    private func setStatus(_ value: String) { status = value; defaults.set(value, forKey: "StrataRefreshStatus") }
}

/// A small line at the top while Omni refreshes by itself. A tap opens the page.
struct StrataRefreshBanner: ViewModifier {
    @ObservedObject private var refresh = StrataAutoRefresh.shared
    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if refresh.banner {
                Button { hide(); NotificationCenter.default.post(name: .strataOpenSettings, object: "refresh") } label: { line }
                    .buttonStyle(.plain).padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: refresh.busy) {
                        guard !refresh.busy else { return }
                        do { try await Task.sleep(nanoseconds: refresh.result == .failed ? 7_000_000_000 : 3_000_000_000) } catch { return }
                        hide()
                    }
            }
        }
    }
    private var line: some View {
        HStack(spacing: 8) {
            if refresh.busy { ProgressView().controlSize(.small).tint(.white) }
            else { Image(systemName: refresh.result == .done ? "checkmark.circle.fill" : "exclamationmark.circle.fill").foregroundStyle(refresh.result == .done ? Color.green : .orange) }
            Text(words).lineLimit(1)
        }
        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
        .padding(.horizontal, 14).frame(height: 34).background(Color(white: 0.12).opacity(0.94), in: Capsule())
        .frame(maxWidth: 420).padding(.horizontal, 20)
        .accessibilityIdentifier("refresh.banner")
    }
    private var words: String {
        if refresh.busy { return "Refreshing Omni…" }
        guard refresh.result == .done else { return "Couldn’t refresh. " + refresh.status }
        return refresh.installedExpiry.map { "Refreshed · " + StrataRefreshPolicy.left($0, now: Date()) } ?? "Refreshed"
    }
    private func hide() { withAnimation(.easeOut(duration: 0.25)) { refresh.banner = false } }
}

struct StrataAutoRefreshSettings: View {
    @ObservedObject private var refresh = StrataAutoRefresh.shared
    @AppStorage(StrataAutoRefresh.enabledKey, store: LCUtils.appGroupUserDefault) private var enabled = true
    @AppStorage(StrataAutoRefresh.leftKey, store: LCUtils.appGroupUserDefault) private var left = 3
    @AppStorage(StrataAutoRefresh.backgroundKey, store: LCUtils.appGroupUserDefault) private var background = true
    @AppStorage(StrataAutoRefresh.cellularKey, store: LCUtils.appGroupUserDefault) private var cellular = false
    @AppStorage(StrataAutoRefresh.withKey, store: LCUtils.appGroupUserDefault) private var with = StrataRefresher.automatic.rawValue
    var body: some View {
        Form {
            Section { StrataRefreshCard().padding(.vertical, 6) }
            Section {
                StrataPicker("Refresh and update with", selection: $with, options: StrataRefresher.allCases.map(\.rawValue)) { StrataRefresher(rawValue: $0)?.title ?? $0 }
            } footer: {
                if refresh.way == .bariStore { Text("BariStore runs in the a-Shell app and shows the result there. If it is already open, tap Refresh all in it.") }
                else if refresh.way == .omni { Text("Omni gets the new signature from Apple and installs it, through your VPN app.") }
                else if !UserDefaults.sideStoreExist() { Text("Refresh Now opens the SideStore app.") }
            }
            Section {
                StrataPageLink { StrataAppleAccountView() } label: { Label("Apple Account", systemImage: "person.badge.key") }
            } footer: { Text("Sign in and pair here to let Omni refresh itself.") }
            if refresh.way == .omni || (refresh.way == .sideStore && UserDefaults.sideStoreExist()) { Section {
                StrataNotedToggle(title: "Auto Refresh", note: "When you open Omni", isOn: $enabled)
                if enabled {
                    StrataPicker("When", selection: $left, options: StrataRefreshPolicy.choices) { $0 == 1 ? "1 day is left" : "\($0) days are left" }
                    StrataNotedToggle(title: "Also in the background", note: "If the VPN is on. iOS picks the time", isOn: $background)
                }
                Toggle("Use mobile data", isOn: $cellular)
            } }
            StrataVPNSection()
            Section { StrataPageLink { StrataVPNAutomationGuide() } label: { Label("Daily Shortcut", systemImage: "clock.badge.checkmark") } }
        }
        .navigationTitle("Refresh").navigationBarTitleDisplayMode(.inline)
        .onAppear { refresh.reloadStatus() }
        .onChange(of: enabled) { _ in refresh.settingsChanged() }
        .onChange(of: left) { _ in refresh.settingsChanged() }
        .onChange(of: background) { _ in refresh.settingsChanged() }
        .onChange(of: with) { _ in refresh.settingsChanged() }
    }
}

/// The days left, the button, and how the last one went.
private struct StrataRefreshCard: View {
    @ObservedObject private var refresh = StrataAutoRefresh.shared
    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 14) {
                HStack(spacing: 16) { ring(context.date); words(context.date); Spacer(minLength: 0) }
                button
                if !refresh.busy, refresh.result != .none { last }
            }
        }
    }
    private var expiry: Date? { refresh.installedExpiry }
    private func color(_ now: Date) -> Color {
        guard let expiry else { return .secondary }
        let left = expiry.timeIntervalSince(now)
        return left < StrataRefreshPolicy.day ? .red : left < 2 * StrataRefreshPolicy.day ? .orange : .green
    }
    private func ring(_ now: Date) -> some View {
        let left = expiry.map { max(0, $0.timeIntervalSince(now)) } ?? 0, days = Int(left / StrataRefreshPolicy.day)
        let part = min(1, left / (7 * StrataRefreshPolicy.day))
        return ZStack {
            Circle().stroke(Color(.tertiarySystemFill), lineWidth: 7)
            Circle().trim(from: 0, to: CGFloat(part)).stroke(color(now), style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
            Text(expiry == nil ? "?" : "\(days)").font(.system(size: 24, weight: .bold, design: .rounded)).minimumScaleFactor(0.6).padding(8)
        }.frame(width: 64, height: 64).accessibilityHidden(true)
    }
    private func words(_ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(expiry.map { StrataRefreshPolicy.left($0, now: now) } ?? "Time left unknown").font(.title3.weight(.semibold))
            if let expiry { Text("Until " + expiry.formatted(.dateTime.locale(StrataLanguageChoice.locale).weekday(.abbreviated).day().month(.abbreviated).hour().minute())).font(.subheadline).foregroundStyle(.secondary) }
        }
    }
    private var button: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return Button { if refresh.busy { refresh.cancel(message: "Cancelled") } else { refresh.refreshNow() } } label: {
            HStack(spacing: 9) {
                if refresh.busy { ProgressView().tint(.primary) } else { Image(systemName: "arrow.triangle.2.circlepath") }
                Text(refresh.busy ? "Refreshing… Tap to cancel" : "Refresh Now")
            }
            .font(.headline).foregroundStyle(refresh.busy ? Color.primary : .white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(refresh.busy ? Color(.tertiarySystemFill) : .blue, in: shape).contentShape(shape)
        }.buttonStyle(.strataPlain).accessibilityIdentifier("refresh.now")
    }
    private var last: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: refresh.result == .done ? "checkmark.circle.fill" : "exclamationmark.circle.fill").foregroundStyle(refresh.result == .done ? Color.green : .orange)
            if refresh.result == .done, let date = refresh.lastSuccess {
                Text("Refreshed ") + Text(date, style: .relative) + Text(" ago")
            } else { Text(refresh.status).textSelection(.enabled) }
            Spacer(minLength: 0)
        }.font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("refresh.status")
    }
}
