//
//  BetterDisplayManager.swift
//  boringNotch
//
//  Created by Alexander on 2026-02-05.
//

import AppKit
import CoreGraphics
import Defaults

@Observable
final class BetterDisplayManager {
    static let shared = BetterDisplayManager()

    let betterDisplayBundleIdentifier = "pro.betterdisplay.BetterDisplay"

    private enum ControlTarget {
        case brightness
        case volume
        case mute
        case other(String)

        init(from notification: BetterDisplayOSDNotification) {
            let target = notification.controlTarget ?? ""
            let iconID = notification.systemIconID ?? -1

            if target.contains("Brightness") || target.contains("brightness") || iconID == 1 {
                self = .brightness
            } else if target == "volume" || iconID == 3 {
                self = .volume
            } else if target == "mute" || iconID == 4 {
                self = .mute
            } else {
                self = .other(target)
            }
        }
    }

    private(set) var isBetterDisplayAvailable = false
    private(set) var brightnessValue: Float = 0.0
    private(set) var lastChangeAt: Date = .distantPast

    private let visibleDuration: TimeInterval = 1.2
    private var observers: [NSObjectProtocol] = []
    private var isObserving = false
    @MainActor private var sliderWrites: [String: Task<Void, Never>] = [:]

    private init() {
        checkBetterDisplayAvailability()
    }

    deinit { stopObserving() }

    var shouldShowOverlay: Bool { Date().timeIntervalSince(lastChangeAt) < visibleDuration }

    // MARK: - BetterDisplay Detection

    private func checkBetterDisplayAvailability() {
        let workspace = NSWorkspace.shared
        let betterDisplayURL = workspace.urlForApplication(withBundleIdentifier: betterDisplayBundleIdentifier)
        isBetterDisplayAvailable = betterDisplayURL != nil && workspace.runningApplications.contains(where: {
            $0.bundleIdentifier == betterDisplayBundleIdentifier
        })
    }

    func refreshAvailability() { checkBetterDisplayAvailability() }

    func openBetterDisplay() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: betterDisplayBundleIdentifier) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { [weak self] _, _ in
            Task { @MainActor in self?.checkBetterDisplayAvailability() }
        }
    }

    // MARK: - Notification Observing

    func startObserving() {
        guard !isObserving else { return }
        isObserving = true
        checkBetterDisplayAvailability()
        configureBetterDisplayIntegration(enabled: true)

        let osdObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.betterdisplay.BetterDisplay.osd"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { await self?.handleOsdNotification(notification) }
        }
        observers.append(osdObserver)

        let launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.bundleIdentifier == self?.betterDisplayBundleIdentifier {
                self?.checkBetterDisplayAvailability()
                self?.configureBetterDisplayIntegration(enabled: true)
            }
        }
        observers.append(launchObserver)

        let quitObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.bundleIdentifier == self?.betterDisplayBundleIdentifier {
                self?.isBetterDisplayAvailable = false
            }
        }
        observers.append(quitObserver)
    }

    func stopObserving() {
        guard isObserving else { return }
        isObserving = false
        configureBetterDisplayIntegration(enabled: false)
        guard !observers.isEmpty else { return }
        let distributed = DistributedNotificationCenter.default()
        let workspace = NSWorkspace.shared.notificationCenter
        observers.forEach {
            distributed.removeObserver($0)
            workspace.removeObserver($0)
        }
        observers.removeAll()
    }

    // MARK: - OSD Notification Handler

    private func handleOsdNotification(_ notification: Notification) async {
        guard let jsonString = notification.object as? String,
              let data = jsonString.data(using: .utf8) else { return }

        let osd: BetterDisplayOSDNotification
        do {
            osd = try JSONDecoder().decode(BetterDisplayOSDNotification.self, from: data)
        } catch { return }

        let targetType = ControlTarget(from: osd)
        guard let rawValue = osd.value else { return }
        let maxVal = osd.maxValue ?? 1.0
        let targetScreenUUID = NSScreen.screens.first { $0.cgDisplayID.map(Int.init) == osd.displayID }?.displayUUID

        switch targetType {
        case .brightness:
            guard Defaults[.osdBrightnessSource] == .betterDisplay, rawValue.isFinite else { return }
            await MainActor.run {
                brightnessValue = Float(rawValue)
                lastChangeAt = Date()
                NotchUIEventBus.events.send(.sneakPeek(
                    type: .brightness,
                    value: CGFloat(maxVal.isFinite && maxVal > 0 ? min(1, max(0, rawValue / maxVal)) : 0),
                    targetScreenUUID: targetScreenUUID
                ))
            }

        case .volume:
            guard Defaults[.osdVolumeSource] == .betterDisplay else { return }
            let normalized = maxVal > 0 ? Float(rawValue / maxVal) : Float(rawValue)
            await MainActor.run {
                NotchUIEventBus.events.send(.sneakPeek(type: .volume, value: CGFloat(normalized), targetScreenUUID: targetScreenUUID))
            }

        case .mute:
            guard Defaults[.osdVolumeSource] == .betterDisplay else { return }
            await MainActor.run {
                NotchUIEventBus.events.send(.sneakPeek(type: .volume, value: CGFloat(rawValue), targetScreenUUID: targetScreenUUID))
            }

        case .other:
            return
        }
    }

    // MARK: - Control Methods

    @MainActor
    func displayValue(_ control: BetterDisplayControl, displayID: CGDirectDisplayID, maximum: Bool = false) async -> Double? {
        var parameters: [String: String?] = ["displayID": String(displayID)]
        parameters.updateValue(nil, forKey: control.rawValue)
        if maximum { parameters.updateValue(nil, forKey: "max") }
        guard let response = await request(command: "get", parameters: parameters),
              let value = response.payload.flatMap(Double.init), value.isFinite else { return nil }
        return value
    }

    @MainActor
    func setDisplayValue(_ value: Double, for control: BetterDisplayControl, displayID: CGDirectDisplayID) async -> Bool {
        guard value.isFinite, value >= 0 else { return false }
        let parameters = ["displayID": String(displayID), control.rawValue: String(value)]
        return await request(command: "set", parameters: parameters)?.result == true
    }

    @MainActor
    func setSlider(_ value: Double, for control: BetterDisplayControl, displayID: CGDirectDisplayID) {
        let key = "\(displayID)-\(control.rawValue)"
        sliderWrites[key]?.cancel()
        sliderWrites[key] = Task {
            try? await Task.sleep(for: .milliseconds(65))
            guard !Task.isCancelled else { return }
            sliderWrites[key] = nil
            _ = await setDisplayValue(value, for: control, displayID: displayID)
        }
    }

    private final class ResponseWaiter {
        var token: NSObjectProtocol?
        var continuation: CheckedContinuation<BetterDisplayNotificationResponseData?, Never>?

        @MainActor
        func finish(_ response: BetterDisplayNotificationResponseData?) {
            if let token { DistributedNotificationCenter.default().removeObserver(token) }
            token = nil
            continuation?.resume(returning: response)
            continuation = nil
        }
    }

    @MainActor
    private func request(command: String, parameters: [String: String?]) async -> BetterDisplayNotificationResponseData? {
        checkBetterDisplayAvailability()
        guard isBetterDisplayAvailable, !Task.isCancelled else { return nil }
        let identifier = UUID().uuidString
        return await withCheckedContinuation { continuation in
            let waiter = ResponseWaiter()
            waiter.continuation = continuation
            waiter.token = DistributedNotificationCenter.default().addObserver(
                forName: .init("com.betterdisplay.BetterDisplay.response"), object: nil, queue: .main
            ) { notification in
                guard let json = notification.object as? String,
                      let response = try? JSONDecoder().decode(BetterDisplayNotificationResponseData.self, from: Data(json.utf8)),
                      response.uuid == identifier else { return }
                Task { @MainActor in waiter.finish(response.result == true ? response : nil) }
            }
            sendIntegrationRequest(commands: [command], parameters: parameters, identifier: identifier)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                waiter.finish(nil)
            }
        }
    }

    func adjustBrightness(by delta: Float) {
        guard isBetterDisplayAvailable else { return }
        setBrightness(max(0, min(64, brightnessValue + delta)))
    }

    func setBrightness(_ value: Float) {
        guard isBetterDisplayAvailable else { return }
        let normalizedValue = max(0, min(64, value))
        sendIntegrationRequest(commands: ["set"], parameters: ["brightness": "\(normalizedValue)"])
        DispatchQueue.main.async { [weak self] in
            self?.brightnessValue = normalizedValue
            self?.lastChangeAt = Date()
        }
    }

    // MARK: - Integration Configuration

    func configureBetterDisplayIntegration(enabled: Bool) {
        guard isBetterDisplayAvailable else { return }
        sendIntegrationRequest(commands: ["set"], parameters: enabled
            ? ["osdShowBasic": "off", "osdIntegrationNotification": "on"]
            : ["osdShowBasic": "on", "osdIntegrationNotification": "off"]
        )
    }

    private func sendIntegrationRequest(commands: [String], parameters: [String: String?], identifier: String = UUID().uuidString) {
        let request = BetterDisplayNotificationRequestData(
            uuid: identifier,
            commands: commands,
            parameters: parameters
        )
        do {
            let encodedData = try JSONEncoder().encode(request)
            if let jsonString = String(data: encodedData, encoding: .utf8) {
                DistributedNotificationCenter.default().postNotificationName(
                    NSNotification.Name("com.betterdisplay.BetterDisplay.request"),
                    object: jsonString,
                    userInfo: nil,
                    deliverImmediately: true
                )
            }
        } catch {
            Log.osd.error("Failed to encode integration request: \(error)")
        }
    }
}
