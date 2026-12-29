// SPDX-License-Identifier: AGPL-3.0-only
//
//  StationUpdater.swift
//  TransistorCore
//
//  Port of org.y20k.transistor.helpers.UpdateHelper for refreshing station
//  metadata from Radio-Browser.info by UUID or via remote playlist locations.
//

import Foundation

public struct StationUpdateOutcome: Equatable {
    public let updatedCount: Int
    public let failedCount: Int
}

public final class StationUpdater {
    private let radioBrowser: RadioBrowserServiceProtocol
    private let probeService: StreamProbingProtocol
    private let preferences: PreferencesStoring

    public init(
        radioBrowser: RadioBrowserServiceProtocol,
        probeService: StreamProbingProtocol,
        preferences: PreferencesStoring
    ) {
        self.radioBrowser = radioBrowser
        self.probeService = probeService
        self.preferences = preferences
    }

    /// Refreshes stations that came from Radio-Browser by querying by station UUID.
    public func updateCollection(_ collection: Collection) async -> (Collection, StationUpdateOutcome) {
        preferences.saveLastUpdateCollection(Date())
        var updated = collection
        var updatedCount = 0
        var failedCount = 0

        for index in updated.stations.indices {
            let station = updated.stations[index]
            if !station.radioBrowserStationUuid.isEmpty {
                do {
                    let results = try await radioBrowser.searchStations(query: station.radioBrowserStationUuid, type: .byUuid)
                    if let first = results.first {
                        let fresh = first.toStation()
                        if let pos = updated.stations.firstIndex(where: { $0.radioBrowserStationUuid == fresh.radioBrowserStationUuid }) {
                            var target = updated.stations[pos]
                            target.modificationDate = Date()
                            let streamIdx = target.stream < target.streamUris.count ? target.stream : 0
                            if !target.streamUris.isEmpty {
                                target.streamUris[streamIdx] = fresh.getStreamUri()
                            } else {
                                target.streamUris = [fresh.getStreamUri()]
                            }
                            if !target.nameManuallySet {
                                target.name = fresh.name
                            }
                            target.homepage = fresh.homepage
                            target.remoteImageLocation = fresh.remoteImageLocation
                            target.remoteStationLocation = fresh.remoteStationLocation
                            target.codec = fresh.codec
                            target.bitrate = fresh.bitrate
                            // Preserve streamContent if fresh didn't infer one
                            if fresh.streamContent != TransistorKeys.mimeTypeUnsupported {
                                target.streamContent = fresh.streamContent
                            } else if target.streamContent == TransistorKeys.mimeTypeUnsupported {
                                if let probe = try? await probeService.probeURL(fresh.getStreamUri(), allowLocalNetwork: true) {
                                    target.streamContent = probe.contentType.type
                                }
                            }
                            updated.stations[pos] = target
                            updatedCount += 1
                        }
                    }
                } catch {
                    failedCount += 1
                }
            } else if !station.remoteStationLocation.isEmpty {
                // Refresh via remote playlist URL
                do {
                    let stations = try await StationURLFactory.createStations(
                        from: station.remoteStationLocation,
                        probeService: probeService,
                        allowLocalNetwork: true
                    )
                    if let fresh = stations.first,
                       let pos = updated.stations.firstIndex(where: { $0.remoteStationLocation == station.remoteStationLocation }) {
                        var target = updated.stations[pos]
                        target.modificationDate = Date()
                        let streamIdx = target.stream < target.streamUris.count ? target.stream : 0
                        if !target.streamUris.isEmpty {
                            target.streamUris[streamIdx] = fresh.getStreamUri()
                        }
                        if !target.nameManuallySet {
                            target.name = fresh.name
                        }
                        if fresh.streamContent != TransistorKeys.mimeTypeUnsupported {
                            target.streamContent = fresh.streamContent
                        }
                        updated.stations[pos] = target
                        updatedCount += 1
                    }
                } catch {
                    failedCount += 1
                }
            }
        }

        updated = updated.sorted()
        return (updated, StationUpdateOutcome(updatedCount: updatedCount, failedCount: failedCount))
    }
}
