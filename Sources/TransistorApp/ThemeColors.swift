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
}
