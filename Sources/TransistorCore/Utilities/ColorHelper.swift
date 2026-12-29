// SPDX-License-Identifier: AGPL-3.0-only
//
//  ColorHelper.swift
//  TransistorCore
//
//  Extracts dominant/vibrant main colors from station artwork (matches UiHelper.getMainColor)
//  and formats ARGB integers for SwiftUI.
//

import Foundation
import UIKit

public enum ColorHelper {
    public static let defaultNeutralColor: Int = 0xFF7D7D7D
    public static let darkNeutralColor: Int = 0xFF595959

    /// Computes a representative ARGB pixel color from image data (proxy for Android Palette vibrant/muted swatch).
    public static func extractMainColorARGB(from imageData: Data, fallback: Int = defaultNeutralColor) -> Int {
        guard let image = UIImage(data: imageData),
              let cgImage = image.cgImage else {
            return fallback
        }
        let width = 16
        let height = 16
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return fallback
        }
        context.interpolationQuality = .low
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Score pixels by saturation and mid-luminance to approximate vibrant swatch selection
        var bestScore: Double = -1
        var bestR: Int = 125
        var bestG: Int = 125
        var bestB: Int = 125

        var rSum = 0, gSum = 0, bSum = 0, validCount = 0

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[i])
            let g = Int(pixels[i + 1])
            let b = Int(pixels[i + 2])
            let a = Int(pixels[i + 3])
            guard a > 32 else { continue }

            rSum += r
            gSum += g
            bSum += b
            validCount += 1

            let rf = Double(r) / 255.0
            let gf = Double(g) / 255.0
            let bf = Double(b) / 255.0
            let maxC = max(rf, gf, bf)
            let minC = min(rf, gf, bf)
            let saturation = maxC > 0 ? (maxC - minC) / maxC : 0
            let luminance = 0.299 * rf + 0.587 * gf + 0.114 * bf
            // Prefer saturated yet reasonably balanced mid-tone colors
            let lumPenalty = abs(luminance - 0.5) * 1.2
            let score = saturation * 1.5 - lumPenalty
            if score > bestScore {
                bestScore = score
                bestR = r
                bestG = g
                bestB = b
            }
        }

        if validCount == 0 { return fallback }

        // If image is nearly monochrome/gray, return average muted gray
        let finalR: Int
        let finalG: Int
        let finalB: Int
        if bestScore < 0.08 {
            finalR = rSum / validCount
            finalG = gSum / validCount
            finalB = bSum / validCount
        } else {
            finalR = bestR
            finalG = bestG
            finalB = bestB
        }

        return (0xFF << 24) | (finalR << 16) | (finalG << 8) | finalB
    }

    public static func rgbaComponents(fromARGB argb: Int) -> (r: Double, g: Double, b: Double, a: Double) {
        let a = Double((argb >> 24) & 0xFF) / 255.0
        let r = Double((argb >> 16) & 0xFF) / 255.0
        let g = Double((argb >> 8) & 0xFF) / 255.0
        let b = Double(argb & 0xFF) / 255.0
        return (r, g, b, a)
    }
}
