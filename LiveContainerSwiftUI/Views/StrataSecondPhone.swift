import SwiftUI

/// Settings › Second Phone: one page for the two roles. On the phone with the game, a switch lets another phone play as
/// player 2. On the other phone, pick the game phone and type its code. Each role has three numbered steps.
@available(iOS 16.0, *)
struct StrataSecondPhoneView: View {
    @AppStorage(StrataPadHost.onKey, store: LCUtils.appGroupUserDefault) private var accepting = false
    @ObservedObject private var host = StrataPadHost.shared
    @ObservedObject private var client = StrataPadClient.shared
    @State private var chosen: String?
    @State private var typed = ""

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $accepting) {
                    Label { Text("Let another phone play here") } icon: { badge("gamecontroller.fill", .green) }
                }
                if accepting {
                    VStack(spacing: 14) {
                        Text("Code").font(.subheadline).foregroundStyle(.secondary)
                        CodeBoxes(digits: host.code)
                        if host.linked {
                            Label("Player 2 is connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                    steps([("1.circle.fill", "Keep a game open on this phone"), ("2.circle.fill", "On the other phone, open Second Phone"),
                           ("3.circle.fill", "Pick this phone and type the code")])
                }
            } header: {
                Label("This phone has the game", systemImage: "iphone")
            } footer: {
                Text("The other phone plays player 2. Your own controls keep playing player 1.")
            }

            Section {
                if client.linked {
                    Label { Text(verbatim: client.linkedName) } icon: { badge("checkmark", .green) }
                    Button(role: .destructive) { client.disconnect() } label: { Label("Disconnect", systemImage: "xmark.circle") }
                } else {
                    if client.hosts.isEmpty {
                        HStack { ProgressView(); Text("Looking for a phone…").foregroundStyle(.secondary) }
                    }
                    ForEach(client.hosts) { found in
                        Button { chosen = found.id; typed = "" } label: {
                            HStack {
                                Label { Text(verbatim: found.name) } icon: { badge("iphone", .blue) }
                                Spacer()
                                if chosen == found.id { Image(systemName: "checkmark").foregroundStyle(.blue) }
                            }
                        }
                    }
                    if let found = client.hosts.first(where: { $0.id == chosen }) {
                        VStack(spacing: 14) {
                            CodeBoxes(digits: typed)
                            TextField("0000", text: $typed)
                                .keyboardType(.numberPad)
                                .font(.system(size: 22, weight: .semibold, design: .monospaced))
                                .multilineTextAlignment(.center)
                                .onChange(of: typed) { value in typed = String(value.filter { $0.isNumber }.prefix(4)) }
                            Button { client.connect(to: found, code: typed) } label: {
                                Label("Connect", systemImage: "link").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(typed.count != 4)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    if client.failed {
                        Label("Wrong code, or that phone isn’t ready", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    }
                    if client.connecting.isEmpty == false {
                        HStack { ProgressView(); Text(verbatim: client.connecting).foregroundStyle(.secondary) }
                    }
                }
            } header: {
                Label("This phone is the controller", systemImage: "gamecontroller")
            } footer: {
                if !client.linked {
                    steps([("1.circle.fill", "Pick the phone with the game"), ("2.circle.fill", "Type its code"), ("3.circle.fill", "Tap Connect")])
                }
            }
        }
        .navigationTitle("Second Phone").navigationBarTitleDisplayMode(.inline)
        .onAppear { if !client.linked { client.browse() } }
        .onDisappear { if !client.linked { client.stopBrowsing() } }
        .onChange(of: accepting) { _ in host.apply() }
    }

    private func badge(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 28, height: 28).background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
    private func steps(_ items: [(String, String)]) -> some View {
        ForEach(items.indices, id: \.self) { index in
            Label { Text(items[index].1) } icon: { Image(systemName: items[index].0).foregroundStyle(.secondary) }
        }
    }
}

/// The four digits of a code, one box each.
@available(iOS 16.0, *)
private struct CodeBoxes: View {
    let digits: String
    var body: some View {
        let chars = Array(digits)
        HStack(spacing: 10) {
            ForEach(0..<4, id: \.self) { index in
                Text(index < chars.count ? String(chars[index]) : "–")
                    .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                    .frame(width: 52, height: 64)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemFill)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(digits.isEmpty ? "No code" : "Code " + digits)
    }
}
