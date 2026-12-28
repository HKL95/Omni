//
//  LCMultitaskSettingView.swift
//  LiveContainer
//
//  Created by s s on 2026/3/21.
//

import SwiftUI

/// Games in windows over Omni, instead of full screen.
struct LCMultitaskSettingView: View {
    @AppStorage("LCMultitaskMode", store: LCUtils.appGroupUserDefault) var multitaskMode: MultitaskMode = .virtualWindow
    @AppStorage("LCLaunchInMultitaskMode") var launchInMultitaskMode = false
    @AppStorage("LCLaunchMultitaskMaximized") var launchMultitaskMaximized = false
    @AppStorage("LCMultitaskBottomWindowBar", store: LCUtils.appGroupUserDefault) var bottomWindowBar = false
    @AppStorage("LCAutoEndPiP", store: LCUtils.appGroupUserDefault) var autoEndPiP = false
    @AppStorage("LCSkipTerminatedScreen", store: LCUtils.appGroupUserDefault) var skipTerminatedScreen = false
    @AppStorage("LCRestartTerminatedApp", store: LCUtils.appGroupUserDefault) var restartTerminatedApp = false
    @AppStorage("LCMaxOneAppOnStage", store: LCUtils.appGroupUserDefault) var onlyOneAppOnStage = false
    @AppStorage("LCRedirectURLToHost", store: LCUtils.appGroupUserDefault) var redirectURLToHost = false

    var body: some View {
        Form {
            Section {
                StrataNotedToggle(title: "Open games in windows", note: "One game only: its App Settings", isOn: $launchInMultitaskMode)
                if UIApplication.shared.supportsMultipleScenes {
                    Picker("Windows", selection: $multitaskMode) {
                        Text("Inside Omni").tag(MultitaskMode.virtualWindow)
                        Text("Made by iPadOS").tag(MultitaskMode.nativeWindow)
                    }
                }
            } footer: { Text("Tap a window’s name to place it. Put away with –, it comes back when you open the game again.") }
            if multitaskMode == .virtualWindow {
                Section("New windows") {
                    Toggle("Start full size", isOn: $launchMultitaskMaximized)
                    if launchMultitaskMaximized { Toggle("Show one at a time", isOn: $onlyOneAppOnStage) }
                    Toggle("Bar at the bottom", isOn: $bottomWindowBar)
                }
                Section("When a game ends by itself") {
                    Toggle("Close its window", isOn: $skipTerminatedScreen)
                    if skipTerminatedScreen { Toggle("Open it again", isOn: $restartTerminatedApp) }
                }
                Section {
                    Toggle("End picture in picture on return", isOn: $autoEndPiP)
                    Toggle("Open links in Omni", isOn: $redirectURLToHost)
                }
            }
        }
        .navigationTitle("Windows").navigationBarTitleDisplayMode(.inline)
    }
}
