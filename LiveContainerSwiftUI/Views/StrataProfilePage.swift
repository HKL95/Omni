import SwiftUI

/// Everything that needs a sign-in, a key of your own or holds your data, in one place. Apple ID first.
struct StrataProfilePage: View {
    let apps: [LCAppModel]
    var body: some View {
        Form {
            Section("Apple ID") {
                if #available(iOS 16.0, *) {
                    StrataPageLink { StrataAppleAccountView() } label: { row("Apple ID & signing", "Refresh Omni and sign added apps", "person.badge.key.fill", .blue) }
                    StrataPageLink { StrataIdentitySettings() } label: { row("Signing identity", "Your certificate", "signature", .mint) }
                } else { Text("Requires iOS 16 or later.").foregroundStyle(.secondary) }
            }
            Section("Your keys") {
                StrataPageLink { StrataArtworkFillPage(apps: apps) } label: { row("Game Artwork", "Your free SteamGridDB key, then fetch icons and backgrounds", "photo.stack.fill", .indigo) }
            }
            Section {
                StrataPageLink { StrataSavesView() } label: { row("Backup & Saves", "Your iCloud folder, saves and devices", "externaldrive.fill.badge.icloud", .blue) }
                StrataPageLink { StrataPlaytimeView(apps: apps) } label: { row("Playtime", "What you played, and for how long", "clock.fill", .cyan) }
            } header: { Text("Your data") } footer: { Text("Sign-ins and keys stay on this device. They are not part of the backup.") }
        }
        .navigationTitle("Profile").navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ title: String, _ detail: String, _ symbol: String, _ tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 30, height: 30).background(tint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1) { Text(title); Text(detail).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
