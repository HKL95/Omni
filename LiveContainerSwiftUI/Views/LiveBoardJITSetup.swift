import SwiftUI
import UniformTypeIdentifiers

struct LiveBoardJITSetup: View {
    /// Inside Omni's Settings, which has the navigation already; on its own it is a window with Done.
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    @AppStorage("LCJITEnablerType", store: LCUtils.appGroupUserDefault) private var provider = JITEnablerType.BuiltIn.rawValue
    @AppStorage("StrataJITDeviceAddress", store: LCUtils.appGroupUserDefault) private var deviceAddress = "10.7.0.1"
    @AppStorage("StrataJITRemotePairPort", store: LCUtils.appGroupUserDefault) private var remotePairPort = "49152"
    @AppStorage("LCSideJITServerAddress", store: LCUtils.appGroupUserDefault) private var serverAddress = ""
    @AppStorage("LCDeviceUDID", store: LCUtils.appGroupUserDefault) private var deviceUDID = ""
    @ObservedObject private var session = LiveBoardJITSession.shared
    @ObservedObject private var vpn = StrataVPNStatus.shared
    @State private var importing = false
    @State private var hasPairing = FileManager.default.fileExists(atPath: LiveBoardBuiltInJIT.pairingURL.path)
    @State private var fromSideStore = LiveBoardBuiltInJIT.sideStorePairing
    private var builtIn: Bool { provider == JITEnablerType.BuiltIn.rawValue }
    var body: some View {
        if embedded { form } else { NavigationView { form }.navigationViewStyle(.stack) }
    }
    private var form: some View {
            Form {
                Section {
                    Picker("Enable JIT using", selection: $provider) {
                        ForEach(JITEnablerType.allCases) { Text($0.displayName).tag($0.rawValue) }
                    }
                } footer: { Text("Turn JIT on for a game in its menu, under Performance. It helps only games made for it, such as emulators.") }
                if builtIn { setup } else { external }
            }.navigationTitle("JIT setup")
                .toolbar { ToolbarItem(placement: .confirmationAction) { if !embedded { Button("Done") { dismiss() } } } }
                .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
                    do { use(try result.get()) }
                    catch { session.message = error.localizedDescription }
                }
                .task { await vpn.look() }
    }
    @ViewBuilder private var setup: some View {
        Section("Ready to use") {
            check("Pairing file", hasPairing)
            check("Debugging permission", LCUtils.strataCanDebug())
            check("VPN", vpn.state == .on)
            Button("Test connection") { perform("prepare") }.disabled(session.busy || !hasPairing)
            if session.busy {
                ProgressView("Working…")
                Button("Cancel") { session.cancel() }
            }
            if let succeeded = session.success {
                Label(succeeded ? "Completed" : "Could not complete", systemImage: succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(succeeded ? .green : .orange)
            }
            if !session.message.isEmpty { Text(session.message).font(.footnote).textSelection(.enabled).accessibilityIdentifier("jit.status") }
        }
        Section {
            if #available(iOS 27.0, *) { StrataPairingRows { hasPairing = true } }
            if let fromSideStore { Button("Use SideStore’s pairing file") { use(fromSideStore) } }
            Button(hasPairing ? "Replace pairing file" : "Import remote pairing file") { importing = true }
        } header: { Text("Pairing file") } footer: { Text("On iOS 27, Omni can make one on this iPhone: Developer Mode must be on, and allow Local Network if asked.") }
        Section {
            DisclosureGroup("Advanced") {
                TextField("Device IP (without /32)", text: $deviceAddress)
                    .keyboardType(.decimalPad).autocorrectionDisabled()
                TextField("Remote pairing port", text: $remotePairPort)
                    .keyboardType(.numberPad)
                Button("Reset developer disk image cache") { perform("reset") }.disabled(session.busy || !hasPairing)
                if hasPairing {
                    Button("Remove pairing file", role: .destructive) {
                        do { try FileManager.default.removeItem(at: LiveBoardBuiltInJIT.pairingURL); hasPairing = false; session.message = "Pairing file removed." }
                        catch { session.message = error.localizedDescription }
                    }
                }
            }
        }
    }
    @ViewBuilder private var external: some View {
        Section("External provider") {
            Text("Set it up in your provider, then turn on JIT on the game’s Performance page.")
            if provider == JITEnablerType.SideJITServer.rawValue || provider == JITEnablerType.JITStreamerEBLegacy.rawValue {
                TextField(provider == JITEnablerType.SideJITServer.rawValue ? "Address, http://x.x.x.x:8080" : "Address, http://[fd00::]:9172", text: $serverAddress)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            if provider == JITEnablerType.SideJITServer.rawValue {
                TextField("This iPhone’s UDID", text: $deviceUDID).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
        }
        if !session.message.isEmpty { Section { Text(session.message) } }
    }
    private func check(_ title: String, _ done: Bool) -> some View {
        HStack {
            Text(title.ui)
            Spacer(minLength: 8)
            Image(systemName: done ? "checkmark.circle.fill" : "xmark.circle").foregroundStyle(done ? Color.green : .orange)
        }.accessibilityElement(children: .combine).accessibilityValue(done ? "On" : "Off")
    }
    private func use(_ url: URL) {
        do {
            try LiveBoardBuiltInJIT.importPairing(url)
            hasPairing = true
            session.message = "Pairing file imported. Now launch an app with JIT."
        } catch { session.message = error.localizedDescription }
    }
    private func perform(_ operation: String) { session.start(operation) }
}
