// SPDX-License-Identifier: AGPL-3.0-only
//
//  PlayerState.swift
//  TransistorCore
//
//  Port of org.y20k.transistor.ui.PlayerState and UI settings enums.
//

import Foundation
import SwiftUI

public struct PlayerState: Codable, Equatable {
    public var stationPosition: Int
    public var stationUuid: String
    public var isPlaying: Bool
    public var sleepTimerRunning: Bool

    public init(
        stationPosition: Int = -1,
        stationUuid: String = "",
        isPlaying: Bool = false,
        sleepTimerRunning: Bool = false
    ) {
        self.stationPosition = stationPosition
        self.stationUuid = stationUuid
        self.isPlaying = isPlaying
        self.sleepTimerRunning = sleepTimerRunning
    }
}

public enum PlaybackStatus: String, Equatable {
    case idle
    case buffering
    case playing
    case paused
    case error
}

public enum AppThemeMode: String, CaseIterable, Identifiable {
    case followSystem = "stateFollowSystem"
    case light = "stateLightMode"
    case dark = "stateDarkMode"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .followSystem: return "Same as device"
        case .light: return "Light mode"
        case .dark: return "Dark mode"
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .followSystem: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
