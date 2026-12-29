import Foundation
func path(_ asked: Bool? = nil, jit: Bool = false, host: Bool = false, helpers: Bool = false, classic: Bool = false, windowed: Bool = false, stays: Bool = true, store: Bool = false) -> StrataLaunchPath {
    .choose(asked: asked, builtInJIT: jit, hostJITChosen: host, helpers: helpers, classic: classic, windowed: windowed, staysOpen: stays, sideStore: store)
}
// The normal launch stays open behind Omni; with built-in JIT too.
precondition(path() == StrataLaunchPath(seamless: true))
precondition(path(jit: true) == StrataLaunchPath(fullJIT: true, seamless: true))
precondition(path(stays: false) == StrataLaunchPath() && path(store: true) == StrataLaunchPath() && path(false) == StrataLaunchPath())
// A window when asked for, or when that is the setting.
precondition(path(true) == StrataLaunchPath(window: true) && path(windowed: true) == StrataLaunchPath(window: true))
precondition(path(true, jit: true, host: true) == StrataLaunchPath(window: true))
// Also with built-in JIT: such games used to open full screen whatever the setting said.
precondition(path(jit: true, windowed: true) == StrataLaunchPath(window: true))
// HostJIT and Classic Mode run inside Omni.
precondition(path(jit: true, host: true) == StrataLaunchPath(hostJIT: true) && path(host: true) == StrataLaunchPath(seamless: true))
precondition(!path(classic: true).ownProcess && !path(true, classic: true).ownProcess)
// Helper processes only work inside Omni, whatever the default is, with and without JIT.
precondition(!path(helpers: true).ownProcess && !path(helpers: true, windowed: true).ownProcess && !path(helpers: true).hostJIT)
precondition(path(jit: true, helpers: true) == StrataLaunchPath(hostJIT: true))
// In a window, when that is asked for with the launch.
precondition(path(true, helpers: true) == StrataLaunchPath(window: true) && path(true, jit: true, helpers: true) == StrataLaunchPath(window: true))
print("Every launch takes the right path.")
