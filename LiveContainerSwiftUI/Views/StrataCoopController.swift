import SwiftUI

/// Settings › Co-op Controller. One role at a time: the game phone accepts controllers, or the controller phone joins one.
/// Paired phones are listed, connect by themselves, and can be removed.
@available(iOS 16.0, *)
struct StrataCoopView: View {
    enum Role: String, CaseIterable, Identifiable {
        case game, controller
        var id: String { rawValue }
    }

    @AppStorage(StrataPadHost.onKey, store: LCUtils.appGroupUserDefault) private var allowing = false
    @ObservedObject private var host = StrataPadHost.shared
    @ObservedObject private var client = StrataPadClient.shared
    @State private var role: Role = .controller
    @State private var picked: StrataPadClient.Host?
    @State private var typed = ""

    var body: some View {
        Form {
            Section {
                Picker("Role", selection: $role) {
                    Text("Game phone").tag(Role.game)
                    Text("Controller").tag(Role.controller)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(role == .game ? "This phone runs the game. Controllers play with it."
                                   : "This phone plays a game that runs on another phone.")
            }
            if role == .game { gamePhone } else { controllerPhone }
        }
        .navigationTitle("Co-op Controller").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let hasPairs = !host.trusted.isEmpty || allowing
            role = (!hasPairs && !client.saved.isEmpty) ? .controller : (hasPairs ? .game : .controller)
            client.browse()
        }
        .onDisappear { client.stopBrowsing() }
        .onChange(of: allowing) { _ in host.apply() }
    }

    // MARK: Game phone

    @ViewBuilder private var gamePhone: some View {
        Section {
            Toggle(isOn: $allowing) { Label("Allow controllers", systemImage: "gamecontroller.fill") }
        } footer: {
            Text("Paired controllers connect by themselves. A new one needs the code below.")
        }
        if allowing {
            Section {
                if host.linked {
                    Label { Text("Player 2: \(host.linkedName)") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                } else {
                    HStack(spacing: 10) { ProgressView(); Text("Waiting for a controller").foregroundStyle(.secondary) }
                }
            } footer: {
                Text("Leave this on and open a game. While a controller is connected, games run in their own process. A Classic Mode game runs inside Omni and ends the connection.")
            }
            Section {
                VStack(spacing: 12) {
                    CodeBoxes(digits: host.code)
                    Label("Type this code on the controller", systemImage: "keyboard").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6)
            } header: {
                Label("New controller", systemImage: "plus.circle")
            }
        }
        Section {
            if host.trusted.isEmpty {
                Label("No controllers yet", systemImage: "person.slash").foregroundStyle(.secondary)
            }
            ForEach(host.trusted) { phone in
                HStack {
                    Label { Text(verbatim: phone.name) } icon: { Image(systemName: "gamecontroller") }
                    Spacer()
                    if host.linked && host.linkedName == phone.name {
                        Label("Playing", systemImage: "checkmark.circle.fill").labelStyle(.iconOnly).foregroundStyle(.green)
                    }
                }
                .swipeActions {
                    Button(role: .destructive) { host.forget(phone) } label: { Label("Remove", systemImage: "trash") }
                }
            }
        } header: {
            Label("Paired controllers", systemImage: "link")
        }
    }

    // MARK: Controller phone

    @ViewBuilder private var controllerPhone: some View {
        if client.blocked {
            Section {
                Label("iOS is not letting Omni look for phones on this network.", systemImage: "wifi.exclamationmark").foregroundStyle(.red)
                Button("Open iOS Settings") {
                    if let link = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(link) }
                }
            } footer: { Text("Turn on Local Network for Omni, then come back.") }
        }
        if !client.saved.isEmpty {
            Section {
                ForEach(client.saved) { phone in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: phone.name)
                            let nearby = client.hosts.contains { $0.id == phone.id }
                            Label(nearby ? "Nearby" : "Not found yet", systemImage: nearby ? "dot.radiowaves.left.and.right" : "moon.zzz")
                                .font(.caption).foregroundStyle(nearby ? Color.green : Color.secondary)
                        }
                        Spacer()
                        Button { client.open(phone) } label: { Label("Play", systemImage: "gamecontroller.fill") }
                            .buttonStyle(.borderedProminent)
                    }
                    .swipeActions {
                        Button(role: .destructive) { client.forget(phone) } label: { Label("Remove", systemImage: "trash") }
                    }
                }
            } header: {
                Label("My game phones", systemImage: "bookmark.fill")
            } footer: {
                Text("Play opens the controller screen. It connects by itself and stays until you tap Exit, even after Omni is closed.")
            }
        }
        let fresh = client.hosts.filter { found in !client.saved.contains { $0.id == found.id } }
        Section {
            if !client.pairing.isEmpty {
                HStack(spacing: 10) { ProgressView(); Text("Pairing with \(client.pairing)") }
            } else if fresh.isEmpty {
                HStack(spacing: 10) { ProgressView(); Text("Looking for a game phone").foregroundStyle(.secondary) }
            }
            ForEach(fresh) { found in
                Button { picked = found; typed = "" } label: {
                    HStack {
                        Label { Text(verbatim: found.name) } icon: { Image(systemName: "iphone") }
                        Spacer()
                        Image(systemName: picked == found ? "chevron.down" : "chevron.right").foregroundStyle(.tertiary)
                    }
                }
            }
            if let found = picked, fresh.contains(found) {
                VStack(spacing: 14) {
                    CodeBoxes(digits: typed)
                    StrataKeypad(text: $typed)
                    Button { client.pair(found, code: typed); picked = nil } label: {
                        Label("Pair", systemImage: "link").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(typed.count != StrataPadLinkWire.codeSize)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            if client.pairFailed {
                Label("Couldn’t pair. Check the code, and that Allow controllers is on.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
        } header: {
            Label("Add a game phone", systemImage: "plus.circle")
        } footer: {
            Text("On the game phone, turn on Allow controllers and read its four digits. When pairing works, the controller screen opens.")
        }
    }
}

/// Number keys drawn in Omni, so the code can always be typed, whatever the keyboard does.
@available(iOS 16.0, *)
private struct StrataKeypad: View {
    @Binding var text: String
    private let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["", "0", "⌫"]]
    var body: some View {
        VStack(spacing: 10) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(row, id: \.self) { key in keyButton(key) }
                }
            }
        }
    }
    private func keyButton(_ key: String) -> some View {
        Button { tap(key) } label: {
            Group {
                if key == "⌫" { Image(systemName: "delete.left") } else { Text(key) }
            }
            .font(.title2.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(key.isEmpty ? Color.clear : Color(.secondarySystemFill)))
        }
        .buttonStyle(.plain)
        .disabled(key.isEmpty)
        .accessibilityLabel(key == "⌫" ? "Delete" : key)
    }
    private func tap(_ key: String) {
        if key == "⌫" { if !text.isEmpty { text.removeLast() } }
        else if text.count < StrataPadLinkWire.codeSize { text += key }
    }
}

/// The four digits of a code, one box each.
@available(iOS 16.0, *)
struct CodeBoxes: View {
    let digits: String
    var body: some View {
        let chars = Array(digits)
        HStack(spacing: 10) {
            ForEach(0..<StrataPadLinkWire.codeSize, id: \.self) { index in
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
