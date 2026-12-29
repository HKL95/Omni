import SwiftUI
import UIKit

/// Where each open game has its icon in Omni, so its window can shrink into it and grow out of it.
@MainActor @objc final class StrataOpenSpots: NSObject {
    fileprivate final class Marker: UIView { var game = "" }
    fileprivate static let markers = NSHashTable<Marker>.weakObjects()
    /// In the window. Null when the icon isn't on screen.
    @objc(spotFor:) static func spot(_ game: String) -> CGRect {
        for marker in markers.allObjects where marker.game == game && marker.bounds.width > 1 {
            guard let window = marker.window else { continue }
            let place = marker.convert(marker.bounds, to: nil)
            if window.bounds.contains(CGPoint(x: place.midX, y: place.midY)) { return place }
        }
        return .null
    }
}
private struct StrataOpenSpot: UIViewRepresentable {
    let game: String
    func makeUIView(context: Context) -> StrataOpenSpots.Marker {
        let view = StrataOpenSpots.Marker()
        view.isUserInteractionEnabled = false; view.game = game
        StrataOpenSpots.markers.add(view)
        return view
    }
    func updateUIView(_ view: StrataOpenSpots.Marker, context: Context) { view.game = game }
}

/// The games that are open, as icons beside Omni's own buttons. One tap returns to the game. Nothing when none is open.
struct StrataOpenGames: View {
    var side: CGFloat = 30
    var body: some View { if #available(iOS 16.0, *) { StrataOpenGamesRow(side: side) } }
}
@available(iOS 16.0, *)
private struct StrataOpenGamesRow: View {
    let side: CGFloat
    @ObservedObject private var manager = MultitaskDockManager.shared
    @AppStorage("darkModeIcon", store: LCUtils.appGroupUserDefault) private var dark = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The last three; more would push the buttons away.
    private var games: [DockAppModel] { Array(manager.apps.filter { $0.view != nil }.suffix(3)) }
    var body: some View {
        let games = self.games
        HStack(spacing: max(6, side * 0.24)) {
            ForEach(games, id: \.appUUID) { game in
                Button { _ = manager.bringMultitaskViewToFront(uuid: game.appUUID) } label: { icon(game) }
                    .buttonStyle(.strataPlain).accessibilityLabel(("Back to " + game.appName).ui).accessibilityIdentifier("open." + game.appUUID)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }.animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.78), value: games.map(\.appUUID))
    }
    private func icon(_ game: DockAppModel) -> some View {
        Group {
            if let app = Self.model(game) { LiveBoardIconImage(app: app, dark: dark).strataIcon(radius: side * 0.23, size: side) }
            else { Image(systemName: "gamecontroller.fill").font(.system(size: side * 0.46)).foregroundStyle(.white).frame(width: side, height: side).background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: side * 0.23, style: .continuous)) }
        }
        .frame(width: side, height: side)
        .background(StrataOpenSpot(game: game.appUUID))
        .overlay(alignment: .bottomTrailing) {
            Circle().fill(Color.green).frame(width: side * 0.3, height: side * 0.3)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.65), lineWidth: max(1, side * 0.045))).offset(x: side * 0.09, y: side * 0.09)
        }
        // Larger under the finger than it looks.
        .contentShape(Rectangle().inset(by: -max(4, (44 - side) / 2)))
    }
    private static func model(_ game: DockAppModel) -> LCAppModel? {
        (DataManager.shared.model.apps + DataManager.shared.model.hiddenApps).first { $0.appInfo.containers.contains { $0.folderName == game.appUUID } }
    }
}
