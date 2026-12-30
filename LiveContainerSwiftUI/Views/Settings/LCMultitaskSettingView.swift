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
    @AppStorage(StrataPadHost.onKey, store: LCUtils.appGroupUserDefault) var acceptPad = false
    @ObservedObject private var pads = StrataPadHost.shared
    @ObservedObject private var linkedPad = StrataPadClient.shared
    @State private var chosenHost: String?
    @State private var typedCode = ""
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
            Section {
                Toggle("Accept a controller", isOn: $acceptPad)
                if acceptPad {
                    HStack { Text("Code"); Spacer(); Text(verbatim: pads.code).font(.body.monospacedDigit()).foregroundStyle(.secondary) }
                }
            } header: { Text("Controller from another phone") } footer: {
                Text("Another phone with Omni can play the game in front here. It enters this code.")
            }
            Section {
                if linkedPad.linked {
                    HStack { Text("Connected to"); Spacer(); Text(verbatim: linkedPad.linkedName).foregroundStyle(.secondary) }
                    Button("Disconnect", role: .destructive) { linkedPad.disconnect() }
                } else {
                    if linkedPad.hosts.isEmpty { Text("Looking for another phone with Omni…").foregroundStyle(.secondary) }
                    ForEach(linkedPad.hosts) { host in
                        Button { chosenHost = host.id; typedCode = "" } label: {
                            HStack { Text(verbatim: host.name); Spacer(); if chosenHost == host.id { Image(systemName: "checkmark") } }
                        }
                    }
                    if let host = linkedPad.hosts.first(where: { $0.id == chosenHost }) {
                        TextField("Code", text: $typedCode).keyboardType(.numberPad)
                        Button("Connect") { linkedPad.connect(to: host, code: typedCode) }
                            .disabled(typedCode.count != StrataPadLinkWire.codeSize)
                    }
                    if linkedPad.failed { Text("Could not connect. Check the code and that the other phone accepts a controller.").foregroundStyle(.red) }
                }
            } header: { Text("Use another phone as controller") } footer: {
                Text("Your floating controller plays the game in front on the other phone.")
            }
        }
        .navigationTitle("Windows & Guide").navigationBarTitleDisplayMode(.inline)
        .onAppear { linkedPad.browse() }
        .onDisappear { linkedPad.stopBrowsing() }
        .onChange(of: acceptPad) { _ in pads.apply() }
    }
}
