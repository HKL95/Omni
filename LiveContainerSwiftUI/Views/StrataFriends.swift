import SwiftUI

enum StrataFriendsWay: String { case share, each }

/// Settings › Play with Friends: the two ways to play together, shown as pictures. `StrataCoopView` is one game and a
/// second phone as its controller; `StrataPlayTogetherView` is each on their own phone, in the game's own multiplayer.
@available(iOS 16.0, *)
struct StrataFriendsView: View {
    let apps: [LCAppModel]
    let play: (LCAppModel) -> Void
    @State private var way: StrataFriendsWay

    init(way: StrataFriendsWay = .share, apps: [LCAppModel], play: @escaping (LCAppModel) -> Void) {
        self.apps = apps; self.play = play
        _way = State(initialValue: way)
    }
    var body: some View {
        Group {
            if way == .share { StrataCoopView(header: AnyView(chooser)) }
            else { StrataPlayTogetherView(apps: apps, play: play, header: AnyView(chooser)) }
        }
        .navigationTitle("Play with Friends").navigationBarTitleDisplayMode(.inline)
    }

    private var chooser: some View {
        Section {
            HStack(spacing: 10) {
                choice(.share, "One game", "Their phone is your second controller", ["iphone.gen3", "arrow.left", "gamecontroller.fill"])
                choice(.each, "Each their own", "Both have the game", ["iphone.gen3", "arrow.left.and.right", "iphone.gen3"])
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)).listRowBackground(Color.clear)
            StrataSteps(steps: way == .share
                ? [("switch.2", "Game phone: allow"), ("number.square", "Friend: type the code"), ("play.fill", "Open a game")]
                : [("iphone.gen3.radiowaves.left.and.right", "Both: open this page"), ("envelope.fill", "Invite to a game"), ("person.2.fill", "Join in the game’s multiplayer")])
        } header: { Text("How do you want to play?") }
    }
    private func choice(_ value: StrataFriendsWay, _ title: String, _ note: String, _ symbols: [String]) -> some View {
        let on = way == value, shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button { way = value } label: {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: symbols[0]).font(.largeTitle)
                    Image(systemName: symbols[1]).font(.footnote.weight(.bold))
                    Image(systemName: symbols[2]).font(symbols[2] == "gamecontroller.fill" ? .title : .largeTitle)
                }.foregroundStyle(on ? Color.white : Color.accentColor).frame(height: 44)
                Text(title).font(.subheadline.weight(.bold))
                Text(note).font(.caption2).multilineTextAlignment(.center).opacity(0.8)
            }
            .foregroundStyle(on ? Color.white : Color.primary)
            .padding(10).frame(maxWidth: .infinity, minHeight: 128)
            .background(on ? Color.accentColor : Color(.secondarySystemGroupedBackground), in: shape)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Numbered pictures with a few words under each.
struct StrataSteps: View {
    let steps: [(symbol: String, text: String)]
    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                if index > 0 { Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary).padding(.top, 16) }
                VStack(spacing: 6) {
                    Image(systemName: step.symbol).font(.title3).frame(width: 44, height: 44)
                        .background(Color.accentColor.opacity(0.14), in: Circle()).foregroundStyle(Color.accentColor)
                        .overlay(alignment: .topTrailing) {
                            Text("\(index + 1)").font(.caption2.weight(.bold)).foregroundStyle(.white).frame(width: 17, height: 17).background(Color.accentColor, in: Circle())
                        }
                    Text(step.text).font(.caption2).multilineTextAlignment(.center).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity)
            }
        }.padding(.vertical, 4)
    }
}
