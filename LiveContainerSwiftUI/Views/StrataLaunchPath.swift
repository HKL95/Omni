import Foundation

/// Where a game runs: inside Omni itself, or in a process of its own, full screen or in a window.
struct StrataLaunchPath: Equatable {
    /// Built-in JIT for a game inside Omni itself.
    var hostJIT = false
    var window = false
    /// Built-in JIT for a full-screen game in its own process.
    var fullJIT = false
    /// Full screen in its own process, so that it stays open behind Omni.
    var seamless = false
    var ownProcess: Bool { window || fullJIT || seamless }

    /// - asked: a window (true) or inside Omni (false) was asked for with this launch.
    /// - helpers: the game's Helper Process Support. LiveContainer only starts a game's helper processes, which some
    ///   emulators borrow memory from, when the game runs inside Omni itself. In its own process the option did nothing.
    static func choose(asked: Bool?, builtInJIT: Bool, hostJITChosen: Bool, helpers: Bool, classic: Bool, windowed: Bool, staysOpen: Bool, sideStore: Bool) -> StrataLaunchPath {
        var path = StrataLaunchPath()
        let inside = helpers && !classic && asked != true
        path.hostJIT = builtInJIT && (hostJITChosen || inside) && asked != true && !classic
        if !path.hostJIT && !inside && !classic { path.window = asked ?? (builtInJIT ? false : windowed) }
        path.fullJIT = builtInJIT && !path.hostJIT && !path.window
        // The built-in SideStore can't run in a process of its own.
        path.seamless = staysOpen && !path.hostJIT && !inside && !classic && asked == nil && !path.window && !sideStore
        return path
    }
}
