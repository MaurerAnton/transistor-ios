// SPDX-License-Identifier: AGPL-3.0-only
//
//  AddStationSheet.swift
//  Transistor
//
//  Port of FindStationDialog.kt and AddStationDialog.kt supporting:
//  - Radio-Browser keyword search
//  - Direct stream URL / M3U / PLS address parsing
//  - Manual station entry (name + stream URL)
//

import SwiftUI
import TransistorCore

struct AddStationSheet: View {
    @EnvironmentObject var coordinator: CollectionCoordinator
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable, Identifiable {
        case search = "Search"
        case manual = "Manual URL"
        case playlist = "Playlist URL"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .manual
    @State private var query = ""
    @State private var manualName = ""
    @State private var manualURL = ""
    @State private var playlistURL = ""

    @State private var searchResults: [Station] = []
    @State private var selectedResult: Station?
    @State private var isSearching = false
    @State private var isParsingPlaylist = false
    @State private var noResults = false
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?
    @State private var debounceTask: Task<Void, Never>?

    private var isUITest: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("--uitest") || args.contains("-UITest")
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("Add Mode", selection: $mode) {
                    ForEach(Mode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .accessibilityIdentifier("add_station_mode_picker")

                if let error = errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .accessibilityIdentifier("add_station_error")
                }

                switch mode {
                case .manual:
                    manualEntryView
                case .search:
                    searchView
                case .playlist:
                    playlistURLView
                }
            }
            .navigationTitle("Add Station")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        stopSearch()
                        dismiss()
                    }
                    .accessibilityIdentifier("add_station_cancel_button")
                }
            }
        }
    }

    // MARK: - Manual Entry

    private var manualEntryView: some View {
        Form {
            Section {
                TextField("Station name", text: $manualName)
                    .accessibilityIdentifier("add_station_manual_name_field")

                TextField("Stream address (http:// or https://)", text: $manualURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("add_station_manual_url_field")
            } header: {
                Text("Station Details")
            } footer: {
                Text("Enter a direct stream address such as an MP3, AAC, Ogg, or HLS stream.")
            }

            Section {
                Button {
                    submitManualStation()
                } label: {
                    HStack {
                        Spacer()
                        Label("Add Station", systemImage: "plus.circle.fill")
                            .font(.headline)
                        Spacer()
                    }
                }
                .disabled(manualURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("add_station_submit_button")
            }
        }
    }

    // MARK: - Radio-Browser Search

    private var searchView: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("Name or stream address", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit {
                        debounceTask?.cancel()
                        performSearch()
                    }
                    .onChange(of: query) { newValue in
                        scheduleDebouncedSearch(for: newValue)
                    }
                    .accessibilityIdentifier("add_station_search_field")

                Button {
                    performSearch()
                } label: {
                    Image(systemName: "magnifyingglass")
                        .padding(8)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("add_station_search_button")
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if isSearching {
                ProgressView("Searching...")
                    .padding(.top, 24)
                    .accessibilityIdentifier("add_station_search_progress")
            } else if noResults {
                Text("No results found.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .padding(.top, 24)
                    .accessibilityIdentifier("add_station_no_results")
            }

            List(searchResults) { station in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(station.name)
                            .font(.headline)
                        Text(station.displaySubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(station.getStreamUri())
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button("Add") {
                        addSearchResult(station)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("search_result_add_\(station.name)")
                }
                .padding(.vertical, 4)
            }
            .listStyle(.plain)
        }
    }

    // MARK: - Playlist URL

    private var playlistURLView: some View {
        Form {
            Section {
                TextField("M3U or PLS playlist URL", text: $playlistURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("add_station_playlist_url_field")
            } header: {
                Text("Playlist Address")
            } footer: {
                Text("Enter a link to an .m3u, .m3u8, or .pls playlist to import all contained stations.")
            }

            Section {
                Button {
                    parsePlaylistURL()
                } label: {
                    HStack {
                        Spacer()
                        if isParsingPlaylist {
                            ProgressView()
                        } else {
                            Label("Import Stations from Playlist", systemImage: "list.bullet")
                                .font(.headline)
                        }
                        Spacer()
                    }
                }
                .disabled(isParsingPlaylist || playlistURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("add_station_playlist_submit_button")
            }
        }
    }

    // MARK: - Actions

    private func submitManualStation() {
        errorMessage = nil
        let name = manualName.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = manualURL.trimmingCharacters(in: .whitespacesAndNewlines)

        guard StreamURLValidator.isValidURL(url) else {
            errorMessage = "Station is not valid. Enter a valid http:// or https:// stream address."
            return
        }

        if isUITest {
            let resolvedName = name.isEmpty ? url : name
            let station = Station(
                name: resolvedName,
                nameManuallySet: !name.isEmpty,
                streamUris: [url],
                stream: 0,
                streamContent: TransistorKeys.mimeTypeMpeg,
                remoteStationLocation: url,
                modificationDate: Date()
            )
            if coordinator.addStation(station) {
                dismiss()
            } else {
                errorMessage = coordinator.toastMessage
            }
            return
        }

        isParsingPlaylist = true
        Task {
            do {
                let stations = try await StationURLFactory.createStations(
                    from: url,
                    probeService: coordinator.probeService,
                    allowLocalNetwork: coordinator.allowLocalStreamsEnabled
                )
                await MainActor.run {
                    isParsingPlaylist = false
                    if stations.isEmpty {
                        // Fallback when server blocks probe or uses unusual MIME headers: allow manual add with MPEG
                        if !StreamURLValidator.isLocalNetworkURL(url) || coordinator.allowLocalStreamsEnabled {
                            let fallback = Station(
                                name: name.isEmpty ? url : name,
                                nameManuallySet: !name.isEmpty,
                                streamUris: [url],
                                stream: 0,
                                streamContent: TransistorKeys.mimeTypeMpeg,
                                remoteStationLocation: url,
                                modificationDate: Date()
                            )
                            if coordinator.addStation(fallback) {
                                dismiss()
                            }
                        } else {
                            errorMessage = "Can't connect. Local stream? Turn on Allow Local Streams in Settings."
                        }
                    } else {
                        var first = stations[0]
                        if !name.isEmpty {
                            first.name = name
                            first.nameManuallySet = true
                        }
                        if coordinator.addStation(first) {
                            dismiss()
                        } else {
                            errorMessage = coordinator.toastMessage
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    isParsingPlaylist = false
                    // Allow adding manual URL with detected/default MIME if network probe fails offline
                    let fallback = Station(
                        name: name.isEmpty ? url : name,
                        nameManuallySet: !name.isEmpty,
                        streamUris: [url],
                        stream: 0,
                        streamContent: TransistorKeys.mimeTypeMpeg,
                        remoteStationLocation: url,
                        modificationDate: Date()
                    )
                    if coordinator.addStation(fallback) {
                        dismiss()
                    } else {
                        errorMessage = error.localizedDescription
                    }
                }
            }
        }
    }

    private func performSearch() {
        errorMessage = nil
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            noResults = false
            return
        }

        if StreamURLValidator.isValidURL(trimmed) {
            isSearching = true
            noResults = false
            searchTask?.cancel()
            searchTask = Task {
                do {
                    let found = try await StationURLFactory.createStations(
                        from: trimmed,
                        probeService: coordinator.probeService,
                        allowLocalNetwork: coordinator.allowLocalStreamsEnabled
                    )
                    await MainActor.run {
                        isSearching = false
                        searchResults = found
                        noResults = found.isEmpty
                    }
                } catch {
                    await MainActor.run {
                        isSearching = false
                        searchResults = []
                        noResults = true
                        errorMessage = error.localizedDescription
                    }
                }
            }
            return
        }

        isSearching = true
        noResults = false
        searchResults = []
        searchTask?.cancel()
        searchTask = Task {
            do {
                let results = try await coordinator.radioBrowser.searchStations(query: trimmed, type: .byKeyword)
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    isSearching = false
                    searchResults = results.map { $0.toStation() }
                    noResults = searchResults.isEmpty
                }
            } catch {
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    isSearching = false
                    searchResults = []
                    noResults = true
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func addSearchResult(_ station: Station) {
        selectedResult = station
        if coordinator.addStation(station) {
            dismiss()
        } else {
            errorMessage = coordinator.toastMessage
        }
    }

    private func parsePlaylistURL() {
        errorMessage = nil
        let trimmed = playlistURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard StreamURLValidator.isValidURL(trimmed) else {
            errorMessage = "Station is not valid. Enter a valid playlist URL."
            return
        }
        isParsingPlaylist = true
        Task {
            do {
                let stations = try await StationURLFactory.createStations(
                    from: trimmed,
                    probeService: coordinator.probeService,
                    allowLocalNetwork: coordinator.allowLocalStreamsEnabled
                )
                await MainActor.run {
                    isParsingPlaylist = false
                    if stations.isEmpty {
                        errorMessage = "Station is not valid. No stations found in playlist."
                    } else {
                        var added = 0
                        for st in stations where coordinator.addStation(st) {
                            added += 1
                        }
                        if added > 0 {
                            coordinator.showToast("Added \(added) station(s).")
                            dismiss()
                        } else {
                            errorMessage = "Duplicate station."
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    isParsingPlaylist = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func scheduleDebouncedSearch(for newValue: String) {
        debounceTask?.cancel()
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchTask?.cancel()
            isSearching = false
            searchResults = []
            noResults = false
            return
        }
        debounceTask = Task { @MainActor in
            let nanos = UInt64(TransistorKeys.searchDebounceInterval * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            performSearch()
        }
    }

    private func stopSearch() {
        debounceTask?.cancel()
        searchTask?.cancel()
        coordinator.radioBrowser.stopSearch()
    }
}
