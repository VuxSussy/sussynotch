//
//  OSDSettingsView.swift
//  boringNotch
//
//  Created by Alexander on 2026-02-07.
//

import SwiftUI
import Defaults
import CoreGraphics

struct OSDSettings: View {
    // Defaults-backed storage
    @Default(.osdReplacement) private var osdReplacementDefault
    @Default(.showOpenNotchOSD) private var showOpenNotchOSDDefault
    @Default(.optionKeyAction) private var optionKeyActionDefault
    @Default(.osdBrightnessSource) private var osdBrightnessSourceDefault
    @Default(.osdVolumeSource) private var osdVolumeSourceDefault
    @Default(.systemOSDDuration) private var displayDuration
    @Default(.systemOSDVolumeStep) private var volumeStep
    @Default(.systemOSDBrightnessStep) private var brightnessStep
    @ObservedObject private var xpcClient = XPCHelperClient.shared

    var body: some View {
        Form {
            Section(header: Text("General")) {
                Defaults.Toggle(key: .osdReplacement) {
                    Text("Replace System OSD")
                }
                if osdReplacementDefault {
                    Defaults.Toggle(key: .inlineOSD) {
                        Text("Use inline style")
                    }
                }
            }

            if osdReplacementDefault {
                Section(header: Text("Control Sources"), footer: Text("Select which provider to use for system controls. BetterDisplay and Lunar require their respective apps to be installed and running.")) {
                    Picker("Brightness Source", selection: $osdBrightnessSourceDefault) {
                        ForEach(OSDControlSource.allCases) { source in
                            Text(source.localizedString).tag(source)
                        }
                    }
                    if osdBrightnessSourceDefault == .builtin {
                        HelpText("Only Apple displays are supported. In multi-display setups, the brightness OSD appears on the active display if supported, or on another supported display otherwise.")
                    }
                    if osdBrightnessSourceDefault == .betterDisplay && !BetterDisplayManager.shared.isBetterDisplayAvailable {
                        HelpText("BetterDisplay is not installed or not running")
                    }
                    if osdBrightnessSourceDefault == .lunar && !LunarManager.shared.isLunarAvailable {
                        HelpText("Lunar is not installed or not reachable")
                    }

                    Picker("Volume Source", selection: $osdVolumeSourceDefault) {
                        // Lunar does not support volume control so hide it from the picker
                        ForEach(OSDControlSource.allCases.filter { $0 != .lunar }) { source in
                            Text(source.localizedString).tag(source)
                        }
                    }
                    if osdVolumeSourceDefault == .betterDisplay && !BetterDisplayManager.shared.isBetterDisplayAvailable {
                        HelpText("BetterDisplay is not installed or not running")
                    }

                    LabeledContent("Keyboard Source") {
                        Text(OSDControlSource.builtin.localizedString)
                            .foregroundStyle(.secondary)
                    }
                    HelpText("Keyboard brightness currently supports the built-in source only.")
                    if !xpcClient.helperAvailable {
                        HStack(alignment: .center, spacing: 12) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.title)
                                .foregroundStyle(.yellow)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(localized: "Helper Service Unavailable"))
                                    .font(.headline)
                                Text(String(localized: "The background helper crashed or was closed by macOS. It restarts automatically on the next OSD event."))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                    if !MediaKeyInterceptor.shared.isTapActive {
                        HStack(alignment: .center, spacing: 12) {
                            Image(systemName: AccessibilityPermission.systemImageName)
                                .font(.title)
                                .foregroundStyle(Color.effectiveAccent)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Media-key replacement is inactive")
                                    .font(.headline)
                                Text("Allow Boring Notch Personal in \(AccessibilityPermission.displayName) to intercept media keys.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Grant Access") {
                                Task {
                                    await MediaKeyInterceptor.shared.start(promptIfNeeded: true)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section(header: Text("Appearance")) {
                    Defaults.Toggle(key: .enableGradient) {
                        Text("Enable gradient")
                    }
                    Defaults.Toggle(key: .systemEventIndicatorShadow) {
                        Text("Show shadow")
                    }
                    Defaults.Toggle(key: .systemEventIndicatorUseAccent) {
                        Text("Use accent color")
                    }
                }

                Section(header: Text("Visibility")) {
                    Slider(value: $displayDuration, in: 0.5...4, step: 0.25) {
                        LabeledContent("HUD duration", value: displayDuration.formatted(.number.precision(.fractionLength(0...2))) + " s")
                    }
                    Defaults.Toggle(key: .showOpenNotchOSD) {
                        Text("Show OSD in open notch")
                    }
                    if showOpenNotchOSDDefault {
                        Defaults.Toggle(key: .showOpenNotchOSDPercentage) {
                            Text("Show percentage (open notch)")
                        }
                    }
                    Defaults.Toggle(key: .showClosedNotchOSDPercentage) {
                        Text("Show percentage (closed notch)")
                    }
                }

                Section(header: Text("Interaction")) {
                    Stepper(value: $volumeStep, in: 1...20, step: 0.25) {
                        LabeledContent("Built-in volume key step", value: (volumeStep / 100).formatted(.percent.precision(.fractionLength(0...2))))
                    }
                    Stepper(value: $brightnessStep, in: 1...20, step: 0.25) {
                        LabeledContent("Built-in brightness key step", value: (brightnessStep / 100).formatted(.percent.precision(.fractionLength(0...2))))
                    }
                    Picker("Option (⌥) Key Behavior", selection: $optionKeyActionDefault) {
                        ForEach(OptionKeyAction.allCases) { action in
                            Text(action.localizedString).tag(action)
                        }
                    }
                    HelpText("Define what happens when you hold the Option key while pressing media keys.")
                }
            }
            ExternalDisplaySettings()
        }
        .formStyle(.grouped)
        .accentColor(.effectiveAccent)
    }
}

private struct ExternalDisplaySettings: View {
    private let provider = BetterDisplayManager.shared
    @State private var displayID: CGDirectDisplayID?
    @State private var screens = NSScreen.screens.filter(\.isExternalDisplay)
    @State private var values: [BetterDisplayControl: Double] = [:]
    @State private var maxima: [BetterDisplayControl: Double] = [:]
    @State private var writeFailed = false
    @State private var isLoading = false

    var body: some View {
        Section("External displays") {
            Picker("Display", selection: $displayID) {
                ForEach(screens, id: \.cgDisplayID) { screen in
                    Text(screen.localizedName).tag(screen.cgDisplayID)
                }
            }
            if !provider.isBetterDisplayAvailable {
                Button("Open BetterDisplay") { provider.openBetterDisplay() }
                HelpText("BetterDisplay provides hardware and software control for external displays.")
            } else if isLoading && values.isEmpty {
                ProgressView("Reading display controls…")
            } else if values.isEmpty {
                HelpText("No brightness controls are available for the selected display.")
            }

            ForEach(BetterDisplayControl.displaySettings) { control in
                if let value = values[control], let maxValue = maxima[control], displayID != nil {
                    Slider(
                        value: Binding(get: { values[control] ?? value }, set: { values[control] = $0 }),
                        in: 0...maxValue,
                        step: 0.01
                    ) {
                        LabeledContent(control.title, value: value.formatted(.percent.precision(.fractionLength(0))))
                    } onEditingChanged: { editing in
                        if !editing { save(control) }
                    }
                }
            }
            if writeFailed { HelpText("The display rejected that change. Its current value has been reloaded.") }
        }
        .onAppear { refreshScreens() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            refreshScreens()
        }
        .task(id: DisplaySelection(displayID: displayID, providerRunning: provider.isBetterDisplayAvailable)) {
            values = [:]
            maxima = [:]
            writeFailed = false
            isLoading = false
            guard let displayID, provider.isBetterDisplayAvailable else { return }
            isLoading = true
            defer { if !Task.isCancelled { isLoading = false } }
            for control in BetterDisplayControl.displaySettings {
                async let read = provider.displayValue(control, displayID: displayID)
                async let maximum = provider.displayValue(control, displayID: displayID, maximum: true)
                if let value = await read, let limit = await maximum, limit > 0, !Task.isCancelled {
                    maxima[control] = limit
                    values[control] = min(limit, max(0, value))
                }
            }
        }
    }

    private struct DisplaySelection: Equatable {
        let displayID: CGDirectDisplayID?
        let providerRunning: Bool
    }

    private func refreshScreens() {
        screens = NSScreen.screens.filter(\.isExternalDisplay)
        if !screens.contains(where: { $0.cgDisplayID == displayID }) {
            displayID = screens.first?.cgDisplayID
        }
        provider.refreshAvailability()
    }

    private func save(_ control: BetterDisplayControl) {
        guard let displayID, let value = values[control] else { return }
        Task {
            let success = await provider.setDisplayValue(value, for: control, displayID: displayID)
            guard self.displayID == displayID else { return }
            writeFailed = !success
            if !success, let measured = await provider.displayValue(control, displayID: displayID),
               self.displayID == displayID {
                values[control] = measured
            }
        }
    }
}

#Preview {
    OSDSettings()
        .frame(width: 500, height: 600)
}
