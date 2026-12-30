import Foundation

// Shared UI preflight extracted from LCAppBannerViewController. The runtime stays in runApp.
extension LCAppModel {
    @MainActor
    func launchFromLibrary(multitask: Bool? = nil, reuseExistingWindow: Bool = true, forceJIT: Bool = false, gameMode: Bool = false, metalHUD: Bool = false) async throws {
        if (gameMode || metalHUD), #available(iOS 16.0, *), let folder = uiSelectedContainer?.folderName, MultitaskManager.isUsing(container: folder) {
            throw "Close this running app from Omni controls, then choose the launch option again."
        }
        if #available(iOS 16.0, *), reuseExistingWindow,
           let folder = uiSelectedContainer?.folderName,
           MultitaskManager.isUsing(container: folder) {
            var found = false
            if #available(iOS 16.1, *) {
                found = MultitaskWindowManager.openExistingAppWindow(dataUUID: folder)
            }
            if !found { found = MultitaskDockManager.shared.bringMultitaskViewToFront(uuid: folder, window: multitask ?? shouldLaunchInMultitaskMode) }
            if found { return }
        }
        // Extra memory can't run in a window, so a window launch of such a game would silently open full screen.
        var launchAs = multitask, leaveOut = false
        if #available(iOS 16.0, *), multitask == nil, !gameMode, shouldLaunchInMultitaskMode, appInfo.defaultClassicMode == 0, StrataPerformance.isOn(.helpers, self) {
            switch await StrataPerformance.askMemoryChoice() {
            case .windowWithout: leaveOut = true
            case .keepMemory: launchAs = false
            case nil: return
            }
        }
        if appInfo.isLocked && !DataManager.shared.model.isHiddenAppUnlocked {
            guard try await LCUtils.authenticateUser() else { return }
        }
        var hud = LCUtils.appGroupUserDefault.dictionary(forKey: "StrataMetalHUDApps") as? [String: Bool] ?? [:]
        hud[liveBoardAppKey(self)] = metalHUD || StrataPerformance.isOn(.hud, self)
        LCUtils.appGroupUserDefault.set(hud, forKey: "StrataMetalHUDApps")
        if leaveOut, #available(iOS 16.0, *) { StrataPerformance.leaveOutOnce(self) }
        do { try await runApp(multitask: gameMode ? false : launchAs, forceJIT: forceJIT ? true : nil) }
        catch {
            var pending = LCUtils.appGroupUserDefault.dictionary(forKey: "StrataMetalHUDApps") as? [String: Bool] ?? [:]
            pending.removeValue(forKey: liveBoardAppKey(self)); LCUtils.appGroupUserDefault.set(pending, forKey: "StrataMetalHUDApps")
            throw error
        }
    }
}
