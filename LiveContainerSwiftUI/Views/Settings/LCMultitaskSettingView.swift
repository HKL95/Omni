//
//  LCMultitaskSettingView.swift
//  LiveContainer
//
//  Created by s s on 2026/3/21.
//

import SwiftUI
import AVKit

/// How games open, and what is at hand while one is played.
@available(iOS 16.1, *)
struct LCMultitaskSettingView: View {
    @AppStorage("LCMultitaskMode", store: LCUtils.appGroupUserDefault) var multitaskMode: MultitaskMode = .virtualWindow
    @AppStorage("LCLaunchInMultitaskMode") var launchInMultitaskMode = false
    @AppStorage("LCLaunchMultitaskMaximized") var launchMultitaskMaximized = false
    @AppStorage("LCMultitaskBottomWindowBar", store: LCUtils.appGroupUserDefault) var bottomWindowBar = false
    @AppStorage("LCAutoEndPiP", store: LCUtils.appGroupUserDefault) var autoEndPiP = false
    @AppStorage("LCRestartTerminatedApp", store: LCUtils.appGroupUserDefault) var restartTerminatedApp = false
    @AppStorage("LCMaxOneAppOnStage", store: LCUtils.appGroupUserDefault) var onlyOneAppOnStage = false
    @AppStorage("LCRedirectURLToHost", store: LCUtils.appGroupUserDefault) var redirectURLToHost = false
    @AppStorage("StrataPlayHandle", store: LCUtils.appGroupUserDefault) var handle = true
    @AppStorage("StrataSharedPad", store: LCUtils.appGroupUserDefault) var floating = false
    private var iPad: Bool { UIApplication.shared.supportsMultipleScenes }
    private var inside: Bool { !iPad || multitaskMode == .virtualWindow }

    var body: some View {
        Form {
            Section {
                Picker("Open games", selection: $launchInMultitaskMode) {
                    Text("Full screen").tag(false)
                    Text("In a window").tag(true)
                }.pickerStyle(.segmented)
                if launchInMultitaskMode {
                    if iPad {
                        Picker("Windows", selection: $multitaskMode) {
                            Text("Inside Omni").tag(MultitaskMode.virtualWindow)
                            Text("Made by iPadOS").tag(MultitaskMode.nativeWindow)
                        }
                    }
                    if inside {
                        StrataNotedToggle(title: "Start at full size", note: "Then each game opens as you left it", isOn: $launchMultitaskMaximized)
                        Toggle("Bar at the bottom", isOn: $bottomWindowBar)
                        Toggle("One full-size game at a time", isOn: $onlyOneAppOnStage)
                    }
                }
            } header: { Text("Opening") } footer: { Text("One game only: its App Settings. Games with extra memory on are always full screen.") }
            Section {
                StrataNotedToggle(title: "Handle over the game", note: "Guide, Notes, Corner, Window, Close", isOn: $handle)
                if inside { StrataNotedToggle(title: "Floating controller", note: "Tap the water drop over an open game · beta", isOn: $floating) }
                Toggle("Reopen a game that closes by itself", isOn: $restartTerminatedApp)
                Toggle("Open a game’s links in Omni", isOn: $redirectURLToHost)
                if AVPictureInPictureController.isPictureInPictureSupported() { Toggle("End picture in picture on return", isOn: $autoEndPiP) }
            } header: { Text("While playing") }
        }
        .navigationTitle("Windows & Guide").navigationBarTitleDisplayMode(.inline)
    }
}
