import SwiftUI

struct StrataVPNAutomationGuide: View {
    let confirm: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var tested = false
    var body: some View {
        NavigationView {
            Form {
                Section("One-time setup") {
                    Text("Install LocalDevVPN and connect it once.")
                    Text("Add the Set VPN shortcut. The daily automation is optional.")
                    if #available(iOS 16, *), let url = premadeURL {
                        ShareLink(item: url) { Label("Add premade Shortcut", systemImage: "plus.app") }
                        Text("Share › Shortcuts › Add Shortcut").font(.caption).foregroundStyle(.secondary)
                    }
                    Link("Open Shortcuts", destination: URL(string: "shortcuts://")!)
                }
                Section("Simple shortcut") {
                    step(1, "Connect to LocalDevVPN", "Use the native Set VPN action with Connect.")
                    step(2, "Wait 5 seconds", "Let the VPN route settle.")
                    step(3, "Refresh All Apps", "Choose Omni's bundled SideStore action. Its source waits for the refresh result before returning.")
                    step(4, "Wait 5 seconds", "Retained from your supplied shortcut.")
                    step(5, "Disconnect LocalDevVPN", "If refresh errors or iOS interrupts the shortcut, this action may not run. Disconnect manually afterward if necessary.")
                }
                Section("Optional daily automation") {
                    Text("Daily automation: Is Omni Refresh Due? › If Yes › Run Shortcut: Set VPN › End If. Choose Run Immediately.")
                    Link("Apple's automation instructions", destination: URL(string: "https://support.apple.com/guide/shortcuts/apdfbdbd7123/ios")!)
                    Link("Run Set VPN", destination: URL(string: "shortcuts://run-shortcut?name=Set%20VPN")!)
                }
                Section("Before enabling") {
                    Text("It disconnects the VPN at the end. Leave that out if you use JIT.")
                    Text("If iOS interrupts it, check the VPN and the expiry date.")
                    Toggle("I added and checked the Set VPN Shortcut", isOn: $tested).accessibilityIdentifier("vpn.setup.confirmed")
                    Button("Finish setup") { confirm() }.disabled(!tested).accessibilityIdentifier("vpn.setup.enable")
                }
            }
            .navigationTitle("VPN Shortcut").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
    private var premadeURL: URL? {
        let url = Bundle.main.bundleURL.appendingPathComponent("Automation/Set VPN.shortcut")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) { Text("\(number). \(title)").font(.headline); Text(detail).font(.subheadline).foregroundStyle(.secondary) }.padding(.vertical, 4)
    }
}
