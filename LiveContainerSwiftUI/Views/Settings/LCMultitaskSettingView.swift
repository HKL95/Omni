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
                HStack(spacing: 12) {
                    way(false, "Full screen", "One game fills the screen")
                    way(true, "Windows", "Games float over Omni")
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)).listRowBackground(Color.clear)
                if launchInMultitaskMode && iPad {
                    Picker("Windows", selection: $multitaskMode) {
                        Text("Inside Omni").tag(MultitaskMode.virtualWindow)
                        Text("Made by iPadOS").tag(MultitaskMode.nativeWindow)
                    }.pickerStyle(.segmented)
                }
            } header: { Text("Games open in") }
            Section("While playing") {
                tiles {
                    tile("capsule.portrait.fill", "Handle", $handle)
                    if inside { tile("drop.fill", "Floating controller", $floating) }
                    tile("arrow.clockwise", "Reopen if it closes", $restartTerminatedApp)
                    tile("link", "Links open in Omni", $redirectURLToHost)
                    if AVPictureInPictureController.isPictureInPictureSupported() { tile("pip.exit", "Close PiP on return", $autoEndPiP) }
                }
            }
            if launchInMultitaskMode && inside {
                Section("Windows") {
                    tiles {
                        tile("arrow.up.left.and.arrow.down.right", "Start full size", $launchMultitaskMaximized)
                        tile("dock.rectangle", "Bar at bottom", $bottomWindowBar)
                        tile("rectangle.stack", "One full game at a time", $onlyOneAppOnStage)
                    }
                }
            }
        }
        .navigationTitle("Multitask Mode").navigationBarTitleDisplayMode(.inline)
    }

    /// A small phone showing what opening a game looks like.
    private func way(_ windows: Bool, _ title: String, _ note: String) -> some View {
        let on = launchInMultitaskMode == windows, shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button { launchInMultitaskMode = windows } label: {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? Color.white : Color.secondary, lineWidth: 2)
                    if windows {
                        RoundedRectangle(cornerRadius: 5).fill(on ? Color.white.opacity(0.9) : Color.secondary.opacity(0.6)).frame(width: 30, height: 34).offset(x: -9, y: -14)
                        RoundedRectangle(cornerRadius: 5).fill(on ? Color.white.opacity(0.55) : Color.secondary.opacity(0.35)).frame(width: 30, height: 34).offset(x: 9, y: 16)
                    } else {
                        RoundedRectangle(cornerRadius: 8).fill(on ? Color.white.opacity(0.9) : Color.secondary.opacity(0.6)).padding(6)
                    }
                }.frame(width: 60, height: 92)
                Text(title).font(.subheadline.weight(.bold))
                Text(note).font(.caption2).multilineTextAlignment(.center).opacity(0.8)
            }
            .foregroundStyle(on ? Color.white : Color.primary)
            .padding(10).frame(maxWidth: .infinity)
            .background(on ? Color.teal : Color(.secondarySystemGroupedBackground), in: shape)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
    private func tiles<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8, content: content)
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
    }
    /// On is filled; a tap turns it over.
    private func tile(_ symbol: String, _ title: String, _ value: Binding<Bool>) -> some View {
        let on = value.wrappedValue
        return Button { value.wrappedValue.toggle() } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title3).frame(height: 26)
                Text(title).font(.caption.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2).frame(height: 32)
            }
            .foregroundStyle(on ? Color.white : Color.primary)
            .padding(.vertical, 10).frame(maxWidth: .infinity)
            .background(on ? Color.teal : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title).accessibilityValue(on ? "On" : "Off")
    }
}
