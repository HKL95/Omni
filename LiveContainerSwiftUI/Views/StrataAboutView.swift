import SwiftUI

struct StrataAboutView: View {
    @AppStorage(StrataHomeName.key, store: LCUtils.appGroupUserDefault) private var homeName = ""
    @State private var updating = false
    private let repository = URL(string: "https://github.com/HKL95/Omni")!
    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    if let icon = StrataAppIcon.image {
                        icon.resizable().frame(width: 80, height: 80).clipShape(RoundedRectangle(cornerRadius: 19))
                    }
                    Text(StrataName.shown(homeName)).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.6)
                    Text(StrataVersion.full).font(.subheadline).foregroundStyle(.secondary)
                    Text("Your apps. Your interface.").font(.subheadline).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 14)
            }
            StrataUpdateSection(showing: $updating)
            Section("Omni") {
                Link(destination: repository) {
                    HStack { Label("HKL95/Omni", systemImage: "chevron.left.forwardslash.chevron.right"); Spacer(minLength: 8); Text("GitHub").foregroundStyle(.secondary); Image(systemName: "arrow.up.right").font(.footnote).foregroundStyle(.secondary) }
                }.accessibilityIdentifier("strata.about.repository")
            }
            Section("Upstream Credit") {
                Link("huzaifahshahid71-ops", destination: URL(string: "https://github.com/huzaifahshahid71-ops")!).accessibilityIdentifier("strata.about.profile")
                Link("LiveContainer", destination: URL(string: "https://github.com/LiveContainer/LiveContainer")!)
                Link("SideStore", destination: URL(string: "https://github.com/SideStore/SideStore")!)
                Link("StikJIT", destination: URL(string: "https://github.com/StikDebug/StikJIT")!)
                Link("LiveExec32", destination: URL(string: "https://github.com/LiveContainer/LiveExec32")!)
                Link("StosSign", destination: URL(string: "https://github.com/stossy11/StosSign")!)
                Link("Licenses & third-party notices", destination: repository.appendingPathComponent("blob/HEAD/THIRD_PARTY_NOTICES.md"))
            }
        }.navigationTitle("About").navigationBarTitleDisplayMode(.inline)
        // Opens over Settings, so nothing has to close first.
        .sheet(isPresented: $updating) { StrataUpdateView(close: { updating = false }).preferredColorScheme(.dark).strataControllerPanel(dismiss: { updating = false }) }
    }
}

struct StrataCreditsButton: View {
    var location = "strata.about.button"
    @State private var showingAbout = false
    var body: some View {
        Button { showingAbout = true } label: {
            Label("About", systemImage: "info.circle").frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityIdentifier(location)
        .sheet(isPresented: $showingAbout) {
            NavigationView {
                StrataAboutView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingAbout = false } } }
            }.navigationViewStyle(.stack)
        }
    }
}
