import SwiftUI
import AVFoundation

// On-device pairing, adapted from Strata 5.0 by huzaifahshahid71-ops (https://github.com/huzaifahshahid71-ops/Strata), AGPL-3.0.
// iOS 27 lets Settings pair with a "computer" on the same iPhone; idevice (MIT) plays that computer.

@MainActor final class StrataPairingSession: NSObject, ObservableObject, NetServiceDelegate {
    static let shared = StrataPairingSession()
    @Published var message = ""
    @Published var pin: String?
    @Published var running = false
    /// Counts the pairing files made, so the page can look again.
    @Published var made = 0
    private let host = StrataPairingHost()
    private var service: NetService?
    private var engine: AVAudioEngine?

    func start() {
        guard !running else { return }
        running = true; pin = nil; message = "Starting…"
        stayAwake()
        host.start(withName: "Omni", ready: { [weak self] id, port, txt in
            guard let self else { return }
            let service = NetService(domain: "local.", type: "_remotepairing-pairable-host._tcp.", name: id, port: Int32(port))
            service.delegate = self
            service.setTXTRecord(NetService.data(fromTXTRecord: txt))
            service.publish()
            self.service = service
            self.message = "In the Settings app, open Privacy & Security › Developer Mode and choose “Pair with Omni”. Then come back here for the code."
        }, pin: { [weak self] pin in
            self?.pin = pin
            self?.message = "Go back to the Settings app and type this code there."
        }, completion: { [weak self] data, _, error in
            guard let self else { return }
            self.stop()
            guard let data else { self.message = error?.localizedDescription ?? "Pairing failed."; return }
            do {
                try StrataPairingRecord.validate(data)
                try FileManager.default.createDirectory(at: LiveBoardBuiltInJIT.pairingURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: LiveBoardBuiltInJIT.pairingURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                self.made += 1
                self.message = "This iPhone is paired."
            } catch { self.message = error.localizedDescription }
        })
    }
    func cancel() { host.cancel(); stop(); message = "" }
    private func stop() {
        service?.stop(); service = nil
        engine?.stop(); engine = nil
        running = false; pin = nil
    }
    /// Silent audio, so Omni keeps listening while the code is typed in the Settings app.
    private func stayAwake() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: [.mixWithOthers])
        try? session.setActive(true)
        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        engine.attach(player)
        let format = engine.mainMixerNode.outputFormat(forBus: 0)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate)) else { return }
        buffer.frameLength = buffer.frameCapacity
        do { try engine.start() } catch { return }
        player.scheduleBuffer(buffer, at: nil, options: .loops)
        player.play()
        self.engine = engine
    }
    nonisolated func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
        Task { @MainActor in self.message = "Omni couldn’t show itself to Settings. Allow Local Network for Omni in Settings." }
    }
}

/// The button, the code and the steps, inside the JIT page's pairing section.
struct StrataPairingRows: View {
    @ObservedObject private var pairing = StrataPairingSession.shared
    var paired: () -> Void
    var body: some View {
        Group {
            if pairing.running {
                if let pin = pairing.pin { Text(verbatim: pin).font(.system(size: 36, weight: .bold, design: .monospaced)).frame(maxWidth: .infinity).textSelection(.enabled) }
                Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                Button("Cancel", role: .destructive) { pairing.cancel() }
            } else {
                Button("Pair this iPhone") { pairing.start() }.accessibilityIdentifier("pairing.start")
            }
            if !pairing.message.isEmpty { Text(pairing.message.ui).font(.footnote) }
        }
        .onChange(of: pairing.made) { _ in paired() }
    }
}
