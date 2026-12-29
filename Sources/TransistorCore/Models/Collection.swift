// SPDX-License-Identifier: AGPL-3.0-only
//
//  Collection.swift
//  TransistorCore
//
//  Port of org.y20k.transistor.core.Collection.
//

import Foundation

public struct Collection: Codable, Equatable {
    public var version: Int
    public var stations: [Station]
    public var modificationDate: Date

    private enum CodingKeys: String, CodingKey {
        case version
        case stations
        case modificationDate
    }

    public init(
        version: Int = TransistorKeys.currentCollectionClassVersionNumber,
        stations: [Station] = [],
        modificationDate: Date = Date()
    ) {
        self.version = version
        self.stations = stations
        self.modificationDate = modificationDate
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try c.decodeIfPresent(Int.self, forKey: .version)
            ?? TransistorKeys.currentCollectionClassVersionNumber
        self.stations = try c.decodeIfPresent([Station].self, forKey: .stations) ?? []
        if let date = try c.decodeIfPresent(Date.self, forKey: .modificationDate) {
            self.modificationDate = date
        } else if let str = try c.decodeIfPresent(String.self, forKey: .modificationDate) {
            self.modificationDate = DateTimeHelper.convertFromRfc2822(str)
        } else {
            self.modificationDate = Date(timeIntervalSince1970: 0)
        }
    }

    public func deepCopy() -> Collection {
        Collection(
            version: version,
            stations: stations.map { $0.deepCopy() },
            modificationDate: modificationDate
        )
    }

    /// Sorts stations by starred first, then case-insensitive station name (matches CollectionHelper.sortCollection).
    public func sorted() -> Collection {
        var copy = self
        copy.stations.sort { lhs, rhs in
            if lhs.starred != rhs.starred {
                return lhs.starred && !rhs.starred
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        return copy
    }

    public func station(withUuid uuid: String) -> Station? {
        stations.first { $0.uuid == uuid }
    }

    public func stationIndex(forUuid uuid: String) -> Int? {
        stations.firstIndex { $0.uuid == uuid }
    }

    public func stationIndex(forRadioBrowserUuid rbUuid: String) -> Int? {
        stations.firstIndex { $0.radioBrowserStationUuid == rbUuid }
    }

    public func station(withStreamUri uri: String) -> Station? {
        stations.first { $0.getStreamUri() == uri }
    }
}
