// SPDX-License-Identifier: AGPL-3.0-only
//
//  ThemeColors.swift
//  Transistor
//
//  Color tokens and helpers inspired by Transistor's Material 3 theme
//  and UiHelper.getMainColor palette extraction.
//

import SwiftUI
import TransistorCore

enum TransistorPalette {
    static let brandAccent = Color(red: 0.875, green: 0.459, blue: 0.608)
    static let brandAccentSecondary = Color(red: 0.95, green: 0.72, blue: 0.80)
    static let starColor = Color(red: 0.96, green: 0.74, blue: 0.16)
    static let defaultStationBackground = Color(red: 0.49, green: 0.49, blue: 0.49)
    static let playerCardLight = Color(red: 0.96, green: 0.84, blue: 0.89)
    static let playerCardDark = Color(red: 0.25, green: 0.16, blue: 0.20)
    static let destructiveRed = Color.red
}

extension Color {
    /// Creates a Color from an Android-style ARGB Int (-1 means unset).
    init(argb: Int, fallback: Color = TransistorPalette.defaultStationBackground) {
        guard argb != -1 else {
            self = fallback
            return
        }
        let comps = ColorHelper.rgbaComponents(fromARGB: argb)
        self = Color(red: comps.r, green: comps.g, blue: comps.b, opacity: comps.a)
    }

    /// Resolves the active accent tint: static brand accent when disabled, or a dynamic
    /// station artwork/system-derived color when Dynamic Colors is enabled.
    static func resolveAccent(dynamicEnabled: Bool, station: Station?) -> Color {
        let brandARGB = 0xFFDF759B
        guard dynamicEnabled else {
            return TransistorPalette.brandAccent
        }
        if let station = station, station.imageColor != -1 {
            return Color(argb: station.imageColor, fallback: TransistorPalette.brandAccent)
        }
        if let station = station {
            let seed = station.uuid.isEmpty ? station.name : station.uuid
            var hash: UInt32 = 2166136261
            for byte in seed.utf8 {
                hash ^= UInt32(byte)
                hash = hash &* 16777619
            }
            let hue = Double(hash % 360) / 360.0
            let derivedARGB = (0xFF << 24) | (Int(0.55 + 0.35 * cos(hue * 2.0 * .pi)) * 255 << 16) | (Int(0.55 + 0.35 * cos((hue + 0.33) * 2.0 * .pi)) * 255 << 8) | (Int(0.55 + 0.35 * cos((hue + 0.67) * 2.0 * .pi)) * 255)
            return derivedARGB == brandARGB
                ? Color(red: 0.23, green: 0.61, blue: 0.86)
                : Color(argb: derivedARGB, fallback: TransistorPalette.brandAccent)
        }
        return Color(red: 0.23, green: 0.61, blue: 0.86)
    }
}
