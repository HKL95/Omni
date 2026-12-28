import SwiftUI

/// Refreshing once a day without opening Omni: a Shortcut connects the VPN, refreshes and disconnects.
struct StrataVPNAutomationGuide: View {
    var body: some View {
        Form {
            Section {
                if #available(iOS 16, *), let url = premadeURL {
                    ShareLink(item: url) { Label("Add the Shortcut", systemImage: "plus.app") }
                }
            } footer: { Text("Choose Shortcuts › Add Shortcut. It is made for LocalDevVPN; pick your own VPN in both VPN actions if you use another.") }
            Section("Every day by itself") {
                step(1, "Shortcuts › Automation › +, Time of Day, Run Immediately")
                step(2, "Add “Is Omni Refresh Due?”")
                step(3, "Add If Yes › Run Shortcut › Set VPN")
                Link("Apple’s guide to automations", destination: URL(string: "https://support.apple.com/guide/shortcuts/apdfbdbd7123/ios")!)
            }
            Section {
                Link("Try it now", destination: URL(string: "shortcuts://run-shortcut?name=Set%20VPN")!)
            } footer: { Text("It switches the VPN off at the end. Remove that step if you use JIT.") }
        }
        .navigationTitle("Daily Shortcut").navigationBarTitleDisplayMode(.inline)
    }
    private var premadeURL: URL? {
        let url = Bundle.main.bundleURL.appendingPathComponent("Automation/Set VPN.shortcut")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    private func step(_ number: Int, _ title: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) { Text("\(number)").font(.headline).foregroundStyle(.secondary); Text(title) }
    }
}
