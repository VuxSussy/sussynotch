//
//  BoringNotchSkyLightWindow.swift
//  boringNotch
//
//  Created by Alexander on 2025-10-20.
//

import Cocoa
import QuartzCore
import SkyLightWindow
import Defaults
import Combine

extension SkyLightOperator {
    func undelegateWindow(_ window: NSWindow) {
        typealias F_SLSRemoveWindowsFromSpaces = @convention(c) (Int32, CFArray, CFArray) -> Int32

        let handler = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW)
        guard let SLSRemoveWindowsFromSpaces = unsafeBitCast(
            dlsym(handler, "SLSRemoveWindowsFromSpaces"),
            to: F_SLSRemoveWindowsFromSpaces?.self
        ) else {
            return
        }

        // Remove the window from the SkyLight space
        _ = SLSRemoveWindowsFromSpaces(
            connection,
            [window.windowNumber] as CFArray,
            [space] as CFArray
        )
    }
}

class BoringNotchSkyLightWindow: NSPanel {
    private var isSkyLightEnabled: Bool = false
    private var isFullyHiddenForMissionControl = false
    private var missionControlAnimationID: UUID?
    private weak var notchContentView: NSView?

    var isOnExternalDisplay = false
    var notchAlpha: CGFloat = 1 {
        didSet { updateNotchVisibility() }
    }
    var isHiddenForMissionControl = false {
        didSet {
            guard oldValue != isHiddenForMissionControl else { return }
            updateMissionControlVisibility()
        }
    }

    func setNotchContent(_ view: NSView) {
        guard let container = contentView else { return }
        container.clipsToBounds = true
        container.wantsLayer = true
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
        notchContentView = view
    }

    private func updateMissionControlVisibility() {
        guard let notchContentView else { return }
        let hidden = isHiddenForMissionControl
        let animationID = UUID()
        missionControlAnimationID = animationID
        ignoresMouseEvents = true

        let distance = min(notchContentView.bounds.height, notchContentView.fittingSize.height + shadowPadding)
        let aboveScreen = NSPoint(x: 0, y: distance)

        if !hidden {
            if isFullyHiddenForMissionControl {
                notchContentView.setFrameOrigin(aboveScreen)
            }
            isFullyHiddenForMissionControl = false
            updateNotchVisibility()
        }

        let shouldAnimate = isVisible && notchAlpha > 0
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        // Move the host view without changing the SwiftUI layout that drives mouse hover.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = shouldAnimate ? (hidden ? 0.20 : 0.26) * Defaults[.missionControlAnimationScale] : 0
            context.timingFunction = CAMediaTimingFunction(name: hidden ? .easeIn : .easeOut)
            notchContentView.animator().setFrameOrigin(hidden ? aboveScreen : .zero)
        } completionHandler: { [weak self] in
            guard let self, self.missionControlAnimationID == animationID else { return }
            self.isFullyHiddenForMissionControl = hidden
            self.ignoresMouseEvents = hidden
            self.updateNotchVisibility()
        }
    }

    private func updateNotchVisibility() {
        alphaValue = isFullyHiddenForMissionControl ? 0 : notchAlpha
    }


    override init(
        contentRect: NSRect,
        styleMask: NSWindow.StyleMask,
        backing: NSWindow.BackingStoreType,
        defer flag: Bool
    ) {
        super.init(
            contentRect: contentRect,
            styleMask: styleMask,
            backing: backing,
            defer: flag
        )

        configureWindow()
        setupObservers()
    }

    private func configureWindow() {
        isFloatingPanel = true
        isOpaque = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        backgroundColor = .clear
        isMovable = false
        level = .mainMenu + 3
        hasShadow = false
        isReleasedWhenClosed = false

        // Force dark appearance regardless of system setting
        appearance = NSAppearance(named: .darkAqua)

        collectionBehavior = [.fullScreenAuxiliary, .stationary, .canJoinAllSpaces, .ignoresCycle]

        // Apply initial sharing type setting
        updateSharingType()
    }

    private func setupObservers() {
        // Listen for changes to the hideFromScreenRecording setting
        Defaults.publisher(.hideFromScreenRecording)
            .sink { [weak self] _ in
                self?.updateSharingType()
            }
            .store(in: &observers)

        NotificationCenter.default.publisher(for: NSWindow.willCloseNotification, object: self)
            .sink { [weak self] _ in
                self?.cleanupObservers()
            }
            .store(in: &observers)
    }

    private func updateSharingType() {
        if Defaults[.hideFromScreenRecording] {
            sharingType = .none
        } else {
            sharingType = .readWrite
        }
    }

    func enableSkyLight() {
        if !isSkyLightEnabled {
            SkyLightOperator.shared.delegateWindow(self)
            isSkyLightEnabled = true
        }
    }

    func disableSkyLight() {
        if isSkyLightEnabled {
            SkyLightOperator.shared.undelegateWindow(self)
            isSkyLightEnabled = false
        }
    }

    private var observers: Set<AnyCancellable> = []

    private func cleanupObservers() {
        Task { @MainActor in
            self.observers.forEach { $0.cancel() }
            self.observers.removeAll()
        }
    }

    /// False by default so a click on the notch never activates the app or
    /// steals focus from whatever is frontmost — load-bearing for every
    /// normal interaction (hover-to-open, music controls, OSD). A text field
    /// needs this flipped on for the moment it's actually being typed into,
    /// and back off the instant it isn't — never left permanently true.
    ///
    /// This is the window class actually instantiated for the notch
    /// (createBoringNotchWindow uses BoringNotchSkyLightWindow, not the
    /// separate, unused BoringNotchWindow class) — an earlier fix targeted
    /// that unused class and silently did nothing.
    var wantsKeyForTextInput = false {
        didSet {
            guard wantsKeyForTextInput != oldValue else { return }
            if wantsKeyForTextInput {
                makeKey()
            }
        }
    }

    override var canBecomeKey: Bool { wantsKeyForTextInput }
    override var canBecomeMain: Bool { false }
}
