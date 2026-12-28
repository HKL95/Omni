//
//  LCMultitaskSettingView.swift
//  LiveContainer
//
//  Created by s s on 2026/3/21.
//

import SwiftUI

/// Games in windows over Omni, with a guide, notes and a corner view, instead of plain full screen.
struct LCMultitaskSettingView: View {
    @AppStorage("LCMultitaskMode", store: LCUtils.appGroupUserDefault) var multitaskMode: MultitaskMode = .virtualWindow
    @AppStorage("LCLaunchInMultitaskMode") var launchInMultitaskMode = false
    @AppStorage(StrataWindowPlace.fullKey) var startsFull = true
    @AppStorage(StrataWindowPlace.rememberKey, store: LCUtils.appGroupUserDefault) var remembers = true
    @AppStorage("LCMultitaskBottomWindowBar", store: LCUtils.appGroupUserDefault) var bottomWindowBar = false
    @AppStorage("LCAutoEndPiP", store: LCUtils.appGroupUserDefault) var autoEndPiP = false
    @AppStorage("LCRestartTerminatedApp", store: LCUtils.appGroupUserDefault) var restartTerminatedApp = false
    @AppStorage("LCRedirectURLToHost", store: LCUtils.appGroupUserDefault) var redirectURLToHost = false

    private var inside: Bool { multitaskMode == .virtualWindow || !UIApplication.shared.supportsMultipleScenes }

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
            } footer: {
                if inside { Text("Full screen: tap the grip at the edge. Smaller: tap the game’s name.") }
            }
            if inside {
                Section("Size") {
                    Picker("Opens", selection: $startsFull) {
                        Text("Full screen").tag(true)
                        Text("Smaller window").tag(false)
                    }
                    Toggle("Remember each game’s size", isOn: $remembers)
                    Toggle("Bar at the bottom", isOn: $bottomWindowBar)
                }
                Section("Behavior") {
                    Toggle("Reopen a game that ends by itself", isOn: $restartTerminatedApp)
                    Toggle("End picture in picture on return", isOn: $autoEndPiP)
                    Toggle("Open links in Omni", isOn: $redirectURLToHost)
                }
            }
        }
        .navigationTitle("Windows").navigationBarTitleDisplayMode(.inline)
    }
}
