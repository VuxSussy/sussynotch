//
//  BetterDisplayNotificationModels.swift
//  boringNotch
//
//  Created by Alexander on 2026-02-07.
//

import Foundation

enum BetterDisplayControl: String, CaseIterable, Identifiable {
    case brightness
    case combinedBrightness
    case hardwareBrightness
    case softwareBrightness
    case hardwareContrast
    case volume

    static let displaySettings: [Self] = [.combinedBrightness, .hardwareBrightness, .softwareBrightness, .hardwareContrast]

    var id: Self { self }

    var title: String {
        switch self {
        case .brightness: String(localized: "Automatic brightness")
        case .combinedBrightness: String(localized: "Combined brightness")
        case .hardwareBrightness: String(localized: "Hardware brightness")
        case .softwareBrightness: String(localized: "Software brightness")
        case .hardwareContrast: String(localized: "Hardware contrast")
        case .volume: String(localized: "Hardware volume")
        }
    }
}

// MARK: - BetterDisplay OSD Notification Data
// Matches the struct documented at:
// https://github.com/waydabber/BetterDisplay/wiki/Integration-features,-CLI#osd-notification-dispatch-integration
struct BetterDisplayOSDNotification: Codable {
    var displayID: Int?          // Which display should show the OSD
    var systemIconID: Int?       // 1 = brightness, 3 = volume, 4 = mute, 0 = no icon
    var customSymbol: String?    // SF Symbol name if a custom icon is used
    var text: String?
    var lock: Bool?
    var controlTarget: String?   // "combinedBrightness", "hardwareBrightness", "softwareBrightness", "volume", "mute", etc.
    var value: Double?           // OSD value (scale: 0–maxValue)
    var maxValue: Double?        // max value
    var symbolFadeAfter: Int?
    var symbolSizeMultiplier: Double?
    var textFadeAfter: Int?
}

// MARK: - BetterDisplay Request Notification Data
// For sending requests to BetterDisplay via DistributedNotificationCenter
struct BetterDisplayNotificationRequestData: Codable {
    var uuid: String?
    var commands: [String] = []
    var parameters: [String: String?] = [:]
}

struct BetterDisplayNotificationResponseData: Codable {
    var uuid: String?
    var result: Bool?
    var payload: String?
}
