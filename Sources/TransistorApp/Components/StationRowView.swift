// SPDX-License-Identifier: AGPL-3.0-only
//
//  StationRowView.swift
//  Transistor
//
//  Station card matching card_station.xml with inline editing, star toggle,
//  play/pause control, and swipe actions.
//

import SwiftUI
import PhotosUI
import TransistorCore

struct StationRowView: View {
    @EnvironmentObject var coordinator: CollectionCoordinator
    let station: Station
    let isCurrentlyPlaying: Bool
    let onPlayTapped: () -> Void

    @State private var isEditing = false
    @State private var editName = ""
    @State private var editStreamUri = ""
    @State private var validatedStreamContent: String?
    @State private var isProbingUri = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showEditSheet = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                // Artwork + optional change-image overlay in edit mode
                ZStack(alignment: .center) {
                    StationArtworkView(station: station, size: 64, store: coordinator.store)
                    if isEditing {
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            ZStack {
                                Circle().fill(Color.black.opacity(0.55))
                                Image(systemName: "photo")
                                    .font(.title3)
                                    .foregroundStyle(.white)
                            }
                            .frame(width: 64, height: 64)
                        }
                        .accessibilityIdentifier("station_change_image_button")
                        .accessibilityLabel("Change station image")
                    }
                }

                if isEditing {
                    inlineEditControls
                } else {
                    normalControls
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 16)
        .background(Color(.systemBackground))
        .contentShape(Rectangle())
        .onTapGesture {
            if coordinator.tapAnywherePlaybackEnabled {
                onPlayTapped()
            }
        }
        .onLongPressGesture(minimumDuration: 0.4) {
            if coordinator.editStationsEnabled {
                beginEditing()
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 30)
                .onEnded { value in
                    let horizontal = value.translation.width
                    let vertical = value.translation.height
                    if abs(horizontal) > abs(vertical) {
                        if horizontal < -80 {
                            coordinator.deleteStation(uuid: station.uuid)
                        } else if horizontal > 80 {
                            coordinator.toggleStarredStation(uuid: station.uuid)
                        }
                    }
                }
        )
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                coordinator.toggleStarredStation(uuid: station.uuid)
            } label: {
                Label(station.starred ? "Unstar" : "Star", systemImage: station.starred ? "star.slash.fill" : "star.fill")
            }
            .tint(TransistorPalette.starColor)
            .accessibilityIdentifier("station_swipe_star_\(station.name)")
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                coordinator.deleteStation(uuid: station.uuid)
            } label: {
                Label("Remove", systemImage: "trash")
            }
            .accessibilityIdentifier("station_swipe_delete_\(station.name)")
        }
        .onChange(of: selectedPhotoItem) { newItem in
            guard let newItem = newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    await MainActor.run {
                        coordinator.setCustomStationImage(uuid: station.uuid, imageData: data)
                        selectedPhotoItem = nil
                    }
                }
            }
        }
        .sheet(isPresented: $showEditSheet) {
            EditStationSheet(station: station)
                .environmentObject(coordinator)
        }
    }

    private var normalControls: some View {
        HStack(spacing: 8) {
            if station.starred {
                Image(systemName: "star.fill")
                    .foregroundStyle(TransistorPalette.starColor)
                    .accessibilityLabel("Starred station")
                    .accessibilityIdentifier("station_star_icon_\(station.name)")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(station.name)
                    .font(.headline)
                    .lineLimit(1)
                    .accessibilityIdentifier("station_name_\(station.name)")

                if !station.displaySubtitle.isEmpty && station.displaySubtitle != station.name {
                    Text(station.displaySubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if coordinator.editStationsEnabled {
                Button {
                    showEditSheet = true
                } label: {
                    Image(systemName: "pencil")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("station_edit_menu_\(station.name)")
                .accessibilityLabel("Edit \(station.name)")
            }

            Button {
                coordinator.toggleStarredStation(uuid: station.uuid)
            } label: {
                Image(systemName: station.starred ? "star.fill" : "star")
                    .foregroundStyle(station.starred ? TransistorPalette.starColor : .secondary)
                    .padding(6)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("station_star_button_\(station.name)")
            .accessibilityLabel(station.starred ? "Unstar \(station.name)" : "Star \(station.name)")

            Button {
                onPlayTapped()
            } label: {
                Image(systemName: currentPlayIconName)
                    .font(.system(size: 28))
                    .foregroundStyle(isCurrentlyPlaying ? TransistorPalette.brandAccent : .primary)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("station_play_button_\(station.name)")
            .accessibilityLabel(isCurrentlyPlaying ? "Stop \(station.name)" : "Play \(station.name)")
        }
    }

    private var inlineEditControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Station name", text: $editName)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("station_edit_name_field")

            if coordinator.editStreamUrisEnabled {
                TextField("Stream address", text: $editStreamUri)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("station_edit_url_field")
                    .onChange(of: editStreamUri) { newValue in
                        handleStreamURITextChange(newValue)
                    }
            }

            if isProbingUri {
                HStack(spacing: 6) {
                    ProgressView().scaleEffect(0.7)
                    Text("Checking stream address...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    isEditing = false
                }
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("station_cancel_button")

                Button("Save") {
                    let contentToSave: String?
                    if coordinator.editStreamUrisEnabled {
                        contentToSave = validatedStreamContent ?? station.streamContent
                    } else {
                        contentToSave = station.streamContent
                    }
                    coordinator.updateStation(
                        uuid: station.uuid,
                        newName: editName,
                        newStreamUri: coordinator.editStreamUrisEnabled ? editStreamUri : nil,
                        newStreamContent: contentToSave,
                        markNameManuallySet: true
                    )
                    isEditing = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSaveInlineEdit)
                .accessibilityIdentifier("station_save_button")
            }
        }
    }

    private var currentPlayIconName: String {
        if isCurrentlyPlaying {
            return coordinator.playbackStatus == .buffering ? "hourglass.circle.fill" : "stop.circle.fill"
        }
        return "play.circle"
    }

    private var canSaveInlineEdit: Bool {
        if isProbingUri { return false }
        if coordinator.editStreamUrisEnabled && editStreamUri != station.getStreamUri() && validatedStreamContent == nil {
            return false
        }
        return !editName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func beginEditing() {
        editName = station.name
        editStreamUri = station.getStreamUri()
        validatedStreamContent = station.streamContent
        isEditing = true
    }

    private func handleStreamURITextChange(_ newValue: String) {
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == station.getStreamUri() {
            validatedStreamContent = station.streamContent
            isProbingUri = false
            return
        }
        validatedStreamContent = nil
        guard StreamURLValidator.isValidURL(trimmed) else { return }

        isProbingUri = true
        Task {
            do {
                let result = try await coordinator.probeService.probeURL(
                    trimmed,
                    allowLocalNetwork: coordinator.allowLocalStreamsEnabled
                )
                let mime = result.contentType.type.lowercased()
                await MainActor.run {
                    if TransistorKeys.isSupportedStreamMimeType(mime) {
                        validatedStreamContent = mime
                    } else {
                        validatedStreamContent = nil
                    }
                    isProbingUri = false
                }
            } catch {
                await MainActor.run {
                    validatedStreamContent = nil
                    isProbingUri = false
                }
            }
        }
    }
}
