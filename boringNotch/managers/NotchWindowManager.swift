//
//  NotchWindowManager.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Extracted from AppDelegate: all notch-window, per-screen view-model and
//  drag-detector lifecycle in one place. AppDelegate keeps app-lifecycle
//  glue (shortcuts, onboarding, termination) and forwards to this manager.
//

import CoreGraphics
import Defaults
import SwiftUI

@MainActor
final class NotchWindowManager {
    /// All per-screen state in one value — replaces the parallel
    /// windows/viewModels/dragDetectors dictionaries that previously had
    /// to be mutated in lockstep (a missed mutation leaked observers).
    struct ScreenContext {
        let viewModel: BoringViewModel
        var window: BoringNotchSkyLightWindow?
        var dragDetector: DragDetector?
    }

    private(set) var contexts: [String: ScreenContext] = [:] // UUID -> ScreenContext
    private(set) var primaryWindow: BoringNotchSkyLightWindow?
    let primaryViewModel: BoringViewModel
    private var primaryDragDetector: DragDetector?

    private(set) var isScreenLocked: Bool = false
    private var windowScreenDidChangeObserver: Any?
    private var previousScreens: [NSScreen]?
    private var missionControlTimer: Timer?
    private var lastMissionControlSeen: ContinuousClock.Instant?

    init(camera: CameraModel) {
        // Migrate saved heights before the initial view model reads notch sizing.
        LegacyNonNotchHeightMigration.applyIfNeeded()
        primaryViewModel = BoringViewModel(camera: camera)
    }

    // MARK: - Public lookups (preserve AppDelegate's old API shape)

    var windows: [String: NSWindow] {
        contexts.compactMapValues { $0.window }
    }

    var viewModels: [String: BoringViewModel] {
        contexts.mapValues { $0.viewModel }
    }

    var window: NSWindow? { primaryWindow }

    // MARK: - Screen lock / unlock

    func screenLocked() {
        isScreenLocked = true
        updateMissionControlVisibility()
        if !Defaults[.showOnLockScreen] {
            cleanupWindows()
        } else {
            enableSkyLightOnAllWindows()
        }
    }

    func screenUnlocked() {
        isScreenLocked = false
        if !Defaults[.showOnLockScreen] {
            adjustWindowPosition(changeAlpha: true)
            setupDragDetectors()
        } else {
            disableSkyLightOnAllWindows()
        }
    }

    private func enableSkyLightOnAllWindows() {
        if Defaults[.displayMode] == .allDisplays {
            contexts.values.forEach { context in
                context.window?.enableSkyLight()
            }
        } else {
            primaryWindow?.enableSkyLight()
        }
    }

    private func disableSkyLightOnAllWindows() {
        // Delay disabling SkyLight to avoid flicker during unlock transition
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            await MainActor.run {
                if Defaults[.displayMode] == .allDisplays {
                    contexts.values.forEach { context in
                        context.window?.disableSkyLight()
                    }
                } else {
                    primaryWindow?.disableSkyLight()
                }
            }
        }
    }

    // MARK: - Window lifecycle

    func cleanupWindows(shouldInvert: Bool = false) {
        let shouldCleanupMulti = shouldInvert ? Defaults[.displayMode] != .allDisplays : Defaults[.displayMode] == .allDisplays

        if shouldCleanupMulti {
            for (uuid, context) in contexts {
                context.window?.close()
                if let window = context.window {
                    NotchSpaceManager.shared.notchSpace.windows.remove(window)
                }
                context.dragDetector?.stopMonitoring()
                contexts.removeValue(forKey: uuid)
            }
        } else {
            primaryDragDetector?.stopMonitoring()
            primaryDragDetector = nil
            if let window = primaryWindow {
                window.close()
                NotchSpaceManager.shared.notchSpace.windows.remove(window)
            }
            if let obs = windowScreenDidChangeObserver {
                NotificationCenter.default.removeObserver(obs)
                windowScreenDidChangeObserver = nil
            }
            primaryWindow = nil
        }

        // ensure OSD integration reflects the current window state
        BoringViewCoordinator.shared.applyOSDSources()
    }

    private func createBoringNotchWindow(for screen: NSScreen, with viewModel: BoringViewModel) -> BoringNotchSkyLightWindow {
        let rect = NSRect(x: 0, y: 0, width: windowSize.width, height: windowSize.height)
        let styleMask: NSWindow.StyleMask = [.borderless, .nonactivatingPanel, .utilityWindow, .hudWindow]

        let window = BoringNotchSkyLightWindow(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)

        // Enable SkyLight only when screen is locked
        if isScreenLocked {
            window.enableSkyLight()
        } else {
            window.disableSkyLight()
        }

        window.setNotchContent(NSHostingView(rootView: ContentView().environmentObject(viewModel)))

        positionWindow(window, on: screen)
        window.orderFrontRegardless()
        NotchSpaceManager.shared.notchSpace.windows.insert(window)

        // Observe when the window's screen changes so we can update drag detectors.
        // Remove any previous observer first — recreating windows used to
        // overwrite the token and leak the earlier observer each cycle.
        if let obs = windowScreenDidChangeObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        windowScreenDidChangeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeScreenNotification,
            object: window,
            queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.setupDragDetectors()
                }
        }
        return window
    }

    private func positionWindow(_ window: BoringNotchSkyLightWindow, on screen: NSScreen, changeAlpha: Bool = false) {
        window.isOnExternalDisplay = screen.isExternalDisplay
        window.isHiddenForMissionControl = window.isOnExternalDisplay && lastMissionControlSeen != nil
        if changeAlpha {
            window.notchAlpha = 0
        }

        let screenFrame = screen.frame
        window.setFrameOrigin(
            NSPoint(
                x: screenFrame.origin.x + (screenFrame.width / 2) - window.frame.width / 2,
                y: screenFrame.origin.y + screenFrame.height - window.frame.height
            ))
        window.notchAlpha = 1
    }

    private func updateMissionControlVisibility() {
        let externalWindows = (contexts.values.compactMap(\.window) + [primaryWindow].compactMap { $0 })
            .filter(\.isOnExternalDisplay)
        let now = ContinuousClock.now

        if Defaults[.hideNonNotchedFromMissionControl], !isScreenLocked,
           externalWindows.contains(where: { $0.notchAlpha > 0 }) {
            if Self.isMissionControlVisible() {
                lastMissionControlSeen = now
            } else if let lastSeen = lastMissionControlSeen,
                      now - lastSeen >= .milliseconds(250) {
                lastMissionControlSeen = nil
            }
        } else {
            lastMissionControlSeen = nil
        }

        // The notch's custom Space stays above Mission Control, even for transient windows.
        for window in externalWindows {
            window.isHiddenForMissionControl = lastMissionControlSeen != nil
        }
    }

    private static func isMissionControlVisible() -> Bool {
        // macOS 27 moved the Mission Control surface from Dock to WindowManager.
        let owner = if #available(macOS 27, *) { "com.apple.WindowManager" } else { "com.apple.dock" }
        let layer = if #available(macOS 27, *) { 19 } else { 18 }
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: owner).first?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
                as? [[String: Any]] else { return false }

        return windows.contains {
            $0[kCGWindowOwnerPID as String] as? pid_t == pid
                && $0[kCGWindowLayer as String] as? Int == layer
        }
    }

    func adjustWindowPosition(changeAlpha: Bool = false) {
        let coordinator = BoringViewCoordinator.shared
        if Defaults[.displayMode] == .allDisplays {
            let currentScreenUUIDs = Set(NSScreen.screens.compactMap { $0.displayUUID })

            // Remove windows for screens that no longer exist
            for uuid in contexts.keys where !currentScreenUUIDs.contains(uuid) {
                if let window = contexts[uuid]?.window {
                    window.close()
                    NotchSpaceManager.shared.notchSpace.windows.remove(window)
                }
                contexts[uuid]?.dragDetector?.stopMonitoring()
                contexts.removeValue(forKey: uuid)
            }

            // Create or update windows for all screens
            for screen in NSScreen.screens {
                guard let uuid = screen.displayUUID else { continue }

                if contexts[uuid] == nil {
                    contexts[uuid] = ScreenContext(
                        viewModel: BoringViewModel(screenUUID: uuid, camera: primaryViewModel.camera),
                        window: nil,
                        dragDetector: nil
                    )
                }

                if contexts[uuid]?.window == nil {
                    let viewModel = contexts[uuid]!.viewModel
                    let window = createBoringNotchWindow(for: screen, with: viewModel)
                    contexts[uuid]?.window = window
                }

                if let window = contexts[uuid]?.window {
                    let viewModel = contexts[uuid]!.viewModel
                    positionWindow(window, on: screen, changeAlpha: changeAlpha)

                    viewModel.refreshClosedNotchSize()
                }
            }
        } else {
            let displayMode = Defaults[.displayMode]
            let selectedScreen: NSScreen?

            switch displayMode {
            case .preferredDisplay:
                selectedScreen = NSScreen.screen(withUUID: coordinator.preferredScreenUUID ?? "")
            case .fallbackIfPreferredUnavailable:
                selectedScreen = NSScreen.screen(withUUID: coordinator.preferredScreenUUID ?? "")
                    ?? NSScreen.main
            case .activeDisplay:
                selectedScreen = NSScreen.main
            case .allDisplays:
                return
            }

            guard let selectedScreen, let selectedUUID = selectedScreen.displayUUID else {
                if let window = primaryWindow {
                    window.notchAlpha = 0
                }
                return
            }

            coordinator.selectedScreenUUID = selectedUUID

            primaryViewModel.screenUUID = selectedScreen.displayUUID
            primaryViewModel.refreshClosedNotchSize()

            if primaryWindow == nil {
                primaryWindow = createBoringNotchWindow(for: selectedScreen, with: primaryViewModel)
            }

            if let window = primaryWindow {
                positionWindow(window, on: selectedScreen, changeAlpha: changeAlpha)

            }
        }

        // windows might have been added/removed during the earlier logic –
        // update the OSD subsystems accordingly.
        coordinator.applyOSDSources()
    }

    func screenConfigurationDidChange() {
        let currentScreens = NSScreen.screens

        let screensChanged =
            currentScreens.count != previousScreens?.count
            || Set(currentScreens.compactMap { $0.displayUUID })
                != Set(previousScreens?.compactMap { $0.displayUUID } ?? [])
            || Set(currentScreens.map { $0.frame }) != Set(previousScreens?.map { $0.frame } ?? [])

        previousScreens = currentScreens

        if screensChanged {
            DispatchQueue.main.async { [weak self] in
                // Sync notch height with real value if mode is matchRealNotchSize
                syncNotchHeightIfNeeded()

                self?.cleanupWindows()
                self?.adjustWindowPosition()
                self?.setupDragDetectors()
            }
        }
    }

    func noteInitialScreens() {
        previousScreens = NSScreen.screens
    }

    // MARK: - Drag detection

    func cleanupDragDetectors() {
        primaryDragDetector?.stopMonitoring()
        primaryDragDetector = nil
        for uuid in contexts.keys {
            contexts[uuid]?.dragDetector?.stopMonitoring()
            contexts[uuid]?.dragDetector = nil
        }
    }

    func setupDragDetectors() {
        cleanupDragDetectors()

        guard Defaults[.expandedDragDetection] else { return }

        if Defaults[.displayMode] == .allDisplays {
            for screen in NSScreen.screens {
                setupDragDetectorForScreen(screen)
            }
        } else {
            let preferredScreen: NSScreen? = primaryWindow?.screen
                ?? NSScreen.screen(withUUID: BoringViewCoordinator.shared.selectedScreenUUID)
                ?? NSScreen.main

            if let screen = preferredScreen {
                setupDragDetectorForScreen(screen)
            }
        }
    }

    private func setupDragDetectorForScreen(_ screen: NSScreen) {
        guard let uuid = screen.displayUUID else { return }
        // Per-display detectors belong to windows created by adjustWindowPosition.
        guard Defaults[.displayMode] != .allDisplays || contexts[uuid]?.window != nil else { return }

        let screenFrame = screen.frame
        let notchHeight = openNotchSize.height
        let notchWidth = openNotchSize.width

        // Create notch region at the top-center of the screen where an open notch would occupy
        let notchRegion = CGRect(
            x: screenFrame.midX - notchWidth / 2,
            y: screenFrame.maxY - notchHeight,
            width: notchWidth,
            height: notchHeight
        )

        let detector = DragDetector(notchRegion: notchRegion)

        detector.onDragEntersNotchRegion = { [weak self] in
            Task { @MainActor in
                self?.handleDragEntersNotchRegion(onScreen: screen)
            }
        }

        if Defaults[.displayMode] == .allDisplays {
            contexts[uuid]?.dragDetector = detector
        } else {
            primaryDragDetector = detector
        }
        detector.startMonitoring()
    }

    private func handleDragEntersNotchRegion(onScreen screen: NSScreen) {
        guard Defaults[.boringShelf], let uuid = screen.displayUUID,
              lastMissionControlSeen == nil || !screen.isExternalDisplay else { return }

        let coordinator = BoringViewCoordinator.shared
        if Defaults[.displayMode] == .allDisplays, let viewModel = contexts[uuid]?.viewModel {
            if viewModel.open() {
                coordinator.currentView = .shelf
            }
        } else if Defaults[.displayMode] != .allDisplays, let windowScreen = primaryWindow?.screen, screen == windowScreen {
            if primaryViewModel.open() {
                coordinator.currentView = .shelf
            }
        }
    }

    // MARK: - Initial setup

    /// Creates the windows for the current configuration (previously inlined
    /// in applicationDidFinishLaunching).
    func prepareInitialWindows() {
        if Defaults[.displayMode] != .allDisplays {
            let viewModel = primaryViewModel
            if let screen = NSScreen.main ?? NSScreen.screens.first {
                primaryWindow = createBoringNotchWindow(for: screen, with: viewModel)
            }
            adjustWindowPosition(changeAlpha: true)
        } else {
            adjustWindowPosition(changeAlpha: true)
        }

        setupDragDetectors()
        noteInitialScreens()

        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateMissionControlVisibility() }
        }
        timer.tolerance = 0.025
        RunLoop.main.add(timer, forMode: .common)
        missionControlTimer = timer
    }

    func togglePopover(_ sender: Any?) {
        if primaryWindow?.isVisible == true {
            primaryWindow?.orderOut(nil)
        } else {
            primaryWindow?.orderFrontRegardless()
        }
    }

    func cleanup() {
        missionControlTimer?.invalidate()
        missionControlTimer = nil
        cleanupDragDetectors()
        cleanupWindows()
    }
}
