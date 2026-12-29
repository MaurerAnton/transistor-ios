// SPDX-License-Identifier: AGPL-3.0-only
//
//  DateTimeHelper.swift
//  TransistorCore
//
//  Port of org.y20k.transistor.helpers.DateTimeHelper and byte formatting helpers.
//

import Foundation

public enum DateTimeHelper {
    private static let primaryFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
    private static let altNoSecondsFormat = "EEE, dd MMM yyyy HH:mm Z"
    private static let altNoZoneFormat = "EEE, dd MMM yyyy HH:mm:ss"

    private static func makeFormatter(_ format: String, timeZone: TimeZone? = nil) -> DateFormatter {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = format
        if let tz = timeZone {
            df.timeZone = tz
        }
        return df
    }

    /// Converts RFC 2822 string representation to Date (matches convertFromRfc2822).
    public static func convertFromRfc2822(_ dateString: String) -> Date {
        let trimmed = dateString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return TransistorKeys.defaultDate }

        let f1 = makeFormatter(primaryFormat)
        if let d = f1.date(from: trimmed) { return d }

        let f2 = makeFormatter(altNoSecondsFormat)
        if let d = f2.date(from: trimmed) { return d }

        let f3 = makeFormatter(altNoZoneFormat, timeZone: TimeZone.current)
        if let d = f3.date(from: trimmed) { return d }

        return TransistorKeys.defaultDate
    }

    /// Converts Date to canonical RFC 2822 string representation.
    public static func convertToRfc2822(_ date: Date) -> String {
        let f = makeFormatter(primaryFormat)
        return f.string(from: date)
    }

    /// Converts Date to upstream Android Gson date format ("M/d/yy h:mm a", en_US_POSIX),
    /// matching FileHelper.kt:407 for cross-platform collection.json compatibility.
    public static func convertToGsonFormat(_ date: Date) -> String {
        let f = makeFormatter("M/d/yy h:mm a")
        return f.string(from: date)
    }

    /// Parses upstream Android Gson date formats ("M/d/yy h:mm a", "M/d/yy hh:mm a", "M/d/yy H:mm").
    public static func convertFromGsonFormat(_ dateString: String) -> Date? {
        let trimmed = dateString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        for fmt in ["M/d/yy h:mm a", "M/d/yy hh:mm a", "M/d/yy H:mm"] {
            let f = makeFormatter(fmt)
            if let d = f.date(from: trimmed) { return d }
        }
        return nil
    }

    /// Converts milliseconds to "MM:SS" format (matches convertToMinutesAndSeconds).
    public static func convertToMinutesAndSeconds(milliseconds: Int64, negativeValue: Bool = false) -> String {
        let totalSeconds = max(0, milliseconds / 1000)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        let formatted = String(format: "%02lld:%02lld", minutes, seconds)
        return negativeValue ? "-\(formatted)" : formatted
    }

    /// Converts seconds to "MM:SS" format.
    public static func convertToMinutesAndSeconds(seconds: TimeInterval) -> String {
        convertToMinutesAndSeconds(milliseconds: Int64(max(0, seconds) * 1000))
    }

    /// Converts byte count to human-readable format (matches FileHelper.getReadableByteCount).
    public static func getReadableByteCount(bytes: Int64, si: Bool = true) -> String {
        let unit: Int64 = si ? 1000 : 1024
        if bytes < unit { return "\(bytes) B" }
        let exp = Int(log(Double(bytes)) / log(Double(unit)))
        let prefixes = si ? "kMGTPE" : "KMGTPE"
        let idx = max(0, min(exp - 1, prefixes.count - 1))
        let prefixChar = Array(prefixes)[idx]
        let suffix = si ? "" : "i"
        let result = Double(bytes) / pow(Double(unit), Double(exp))
        let formatted = String(format: "%.1f", result)
        return "\(formatted) \(prefixChar)\(suffix)B"
    }
}
