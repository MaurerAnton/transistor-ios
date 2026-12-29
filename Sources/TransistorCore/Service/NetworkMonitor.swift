// SPDX-License-Identifier: AGPL-3.0-only
//
//  NetworkMonitor.swift
//  TransistorCore
//
//  Network reachability and Radio-Browser mirror discovery ported from
//  NetworkHelper.kt (wifi/cellular/vpn checks and getRadioBrowserServer).
//

import Foundation
import Network

public enum NetworkConnectionType: Equatable {
    case unavailable
    case wifi
    case cellular
    case wired
    case other
}

public protocol NetworkMonitoringProtocol: AnyObject {
    var isConnected: Bool { get }
    var connectionType: NetworkConnectionType { get }
    var onStatusChange: ((Bool, NetworkConnectionType) -> Void)? { get set }
    func start()
    func stop()
}

public final class NetworkMonitor: NetworkMonitoringProtocol {
    private let monitor: NWPathMonitor
    private let queue: DispatchQueue
    public private(set) var isConnected: Bool = true
    public private(set) var connectionType: NetworkConnectionType = .wifi
    public var onStatusChange: ((Bool, NetworkConnectionType) -> Void)?

    public init() {
        self.monitor = NWPathMonitor()
        self.queue = DispatchQueue(label: "com.maureranton.transistor.network-monitor")
    }

    public func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            let connected = (path.status == .satisfied)
            let kind: NetworkConnectionType
            if !connected {
                kind = .unavailable
            } else if path.usesInterfaceType(.wifi) {
                kind = .wifi
            } else if path.usesInterfaceType(.cellular) {
                kind = .cellular
            } else if path.usesInterfaceType(.wiredEthernet) {
                kind = .wired
            } else {
                kind = .other
            }
            self.isConnected = connected
            self.connectionType = kind
            self.onStatusChange?(connected, kind)
        }
        monitor.start(queue: queue)
    }

    public func stop() {
        monitor.cancel()
    }
}

/// Resolves Radio-Browser API server via DNS lookup with fallback to default mirror,
/// mirroring NetworkHelper.getRadioBrowserServer().
public enum RadioBrowserMirrorDiscovery {
    public static func discoverServers(hostname: String = TransistorKeys.radioBrowserApiBase) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM

        var res: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(hostname, nil, &hints, &res)
        defer {
            if let res = res { freeaddrinfo(res) }
        }
        guard status == 0, let first = res else {
            return [TransistorKeys.radioBrowserApiDefault]
        }

        var results: [String] = []
        var pointer: UnsafeMutablePointer<addrinfo>? = first
        while let current = pointer {
            var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(current.pointee.ai_addr, current.pointee.ai_addrlen, &hostBuffer, socklen_t(hostBuffer.count), nil, 0, NI_NAMEREQD) == 0 {
                let host = String(cString: hostBuffer)
                if !host.isEmpty && !results.contains(host) {
                    results.append(host)
                }
            }
            pointer = current.pointee.ai_next
        }
        return results.isEmpty ? [TransistorKeys.radioBrowserApiDefault] : results
    }

    public static func selectRandomServer() -> String {
        let servers = discoverServers()
        return servers.randomElement() ?? TransistorKeys.radioBrowserApiDefault
    }
}

/// Describes quick action / deep-link launch commands (port of ShortcutHelper + intent handling).
public enum TransistorLaunchAction: Equatable {
    case playLastStation
    case playStation(uuid: String)
    case addPlaylistURL(String)
    case none

    public static func parseShortcutType(_ type: String?) -> TransistorLaunchAction {
        guard let type = type else { return .none }
        if type == "com.maureranton.transistor.playLastStation" {
            return .playLastStation
        }
        if type.hasPrefix("com.maureranton.transistor.playStation.") {
            let uuid = String(type.dropFirst("com.maureranton.transistor.playStation.".count))
            return uuid.isEmpty ? .none : .playStation(uuid: uuid)
        }
        return .none
    }

    /// Parses a `transistor://` deep link URL into a launch action.
    /// Supported forms:
    /// - `transistor://play-last` / `transistor://playLastStation`
    /// - `transistor://play-station/<uuid>` / `transistor://playStation/<uuid>`
    /// - `transistor://playlist?url=<encoded>` / `transistor://add-playlist?url=<encoded>`
    public static func parseURL(_ url: URL?) -> TransistorLaunchAction {
        guard let url = url, url.scheme?.lowercased() == "transistor" else { return .none }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return .none }
        let host = (components.host ?? "").lowercased()
        let pathParts = components.path.split(separator: "/").map(String.init)

        if host == "play-last" || host == "playlaststation" || host == "play_last_station" {
            return .playLastStation
        }
        if host == "play-station" || host == "playstation" || host == "play_station" {
            let uuid = pathParts.first ?? components.queryItems?.first(where: { $0.name == "uuid" })?.value ?? ""
            return uuid.isEmpty ? .none : .playStation(uuid: uuid)
        }
        if host == "playlist" || host == "add-playlist" || host == "addplaylist" || host == "add_playlist" {
            let rawTarget = components.queryItems?.first(where: { $0.name == "url" })?.value
                ?? pathParts.joined(separator: "/")
            let trimmed = rawTarget.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? .none : .addPlaylistURL(trimmed)
        }
        return .none
    }

    /// Builds a shareable shortcut URL for a given station UUID.
    public static func shortcutURL(forStationUuid uuid: String) -> URL {
        URL(string: "transistor://play-station/\(uuid)")!
    }
}
