// SPDX-License-Identifier: AGPL-3.0-only
//
//  EditStationSheet.swift
//  Transistor
//
//  Modal editor for station name, optional streaming link, and custom station
//  artwork via PhotosPicker (ported from CollectionAdapter inline edit + MainFragment image picker).
//

import SwiftUI
import PhotosUI
import TransistorCore

struct EditStationSheet: View {
    @EnvironmentObject var coordinator: CollectionCoordinator
    @Environment(\.dismiss) private var dismiss
    let station: Station

    @State private var name: String = ""
    @State private var streamUri: String = ""
    @State private var selectedPhotoItem: PhotosPickerItem?

    init(station: Station) {
        self.station = station
        _name = State(initialValue: station.name)
        _streamUri = State(initialValue: station.getStreamUri())
    }

    var body: some View {
        NavigationView {
            Form {
                Section("Station") {
                    HStack(spacing: 8) {
                        TextField("Station name", text: $name)
                            .accessibilityIdentifier("edit_station_name_field")

                        if !name.isEmpty {
                            Button {
                                name = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("edit_station_clear_name_button")
                            .accessibilityLabel("Clear station name")
                        }
                    }

                    if coordinator.editStreamUrisEnabled {
                        TextField("Stream address", text: $streamUri)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("edit_station_stream_field")
                    }
                }

                Section("Station Image") {
                    HStack(spacing: 16) {
                        StationArtworkView(station: station, size: 64, store: coordinator.store)
                        VStack(alignment: .leading, spacing: 8) {
                            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                                Label("Choose Custom Image", systemImage: "photo.on.rectangle")
                            }
                            .accessibilityIdentifier("edit_station_photo_picker")

                            Text("Pick an image from your photo library to replace the station artwork.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Streaming Link") {
                    Text(station.getStreamUri())
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)

                    Button {
                        coordinator.copyToClipboard(station.getStreamUri())
                        coordinator.showToast("Copied to clipboard.")
                    } label: {
                        Label("Copy Stream URL", systemImage: "doc.on.doc")
                    }
                    .accessibilityIdentifier("edit_station_copy_url_button")

                    Button {
                        let shortcutURL = TransistorLaunchAction.shortcutURL(forStationUuid: station.uuid)
                        coordinator.copyToClipboard(shortcutURL.absoluteString)
                        coordinator.showToast("Copied shortcut URL.")
                    } label: {
                        Label("Copy Shortcut URL", systemImage: "link")
                    }
                    .accessibilityIdentifier("edit_station_copy_shortcut_button")
                }
            }
            .navigationTitle("Edit Station")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .accessibilityIdentifier("edit_station_cancel_button")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save Changes") {
                        coordinator.updateStation(
                            uuid: station.uuid,
                            newName: name,
                            newStreamUri: coordinator.editStreamUrisEnabled ? streamUri : nil,
                            newStreamContent: station.streamContent,
                            markNameManuallySet: true
                        )
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("edit_station_save_button")
                }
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
        }
    }
}
