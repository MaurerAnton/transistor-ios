// SPDX-License-Identifier: AGPL-3.0-only
//
//  SettingsView.swift
//  Transistor
//
//  Port of SettingsFragment.kt with all preference categories:
//  General, Maintenance (Update Images, M3U Export/Import, Backup/Restore ZIP),
//  Advanced (Large Buffer, Local Streams, Edit Stations, Edit Stream Addresses),
//  and About.
//

import SwiftUI
import UniformTypeIdentifiers
import TransistorCore

struct SettingsView: View {
    @EnvironmentObject var coordinator: CollectionCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var showAbout = false
    @State private var showRestoreConfirm = false
    @State private var showUpdateImagesConfirm = false
    @State private var showOfflineAlert = false
    @State private var pendingImportText: String?
    @State private var showM3UExportSheet = false
    @State private var exportedM3UText = ""
    @State private var exportedM3UFileURL: URL?
    @State private var showBackupSheet = false
    @State private var backupFileURL: URL?
    @State private var showM3UImporter = false
    @State private var showBackupImporter = false
    @State private var statusNote: String?

    /// Injectable clipboard handler for version-row copy.
    var onCopyText: ((String) -> Void)?

    var body: some View {
        NavigationView {
            Form {
                if let note = statusNote {
                    Section {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings_status_note")
                    }
                }

                // MARK: - General
                Section("General") {
                    Picker("App Theme", selection: Binding(
                        get: { coordinator.themeMode },
                        set: { coordinator.setThemeMode($0) }
                    )) {
                        ForEach(AppThemeMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .accessibilityIdentifier("settings_theme_picker")

                    Toggle("Dynamic Colors", isOn: Binding(
                        get: { coordinator.dynamicColorsEnabled },
                        set: { coordinator.setDynamicColors($0) }
                    ))
                    .accessibilityIdentifier("settings_dynamic_colors_toggle")

                    Toggle("User Interface Transparency Effect", isOn: Binding(
                        get: { coordinator.transparencyEffectEnabled },
                        set: { coordinator.setTransparencyEffect($0) }
                    ))
                    .accessibilityIdentifier("settings_transparency_toggle")

                    Toggle("Tap Radio Station", isOn: Binding(
                        get: { coordinator.tapAnywherePlaybackEnabled },
                        set: { coordinator.setTapAnywherePlayback($0) }
                    ))
                    .accessibilityIdentifier("settings_tap_anywhere_toggle")

                    Toggle("Report Anonymous Clicks to Radio-Browser", isOn: Binding(
                        get: { coordinator.radioBrowserClickOptIn },
                        set: { coordinator.setRadioBrowserClickOptIn($0) }
                    ))
                    .accessibilityIdentifier("settings_click_optin_toggle")
                }

                // MARK: - Maintenance
                Section("Maintenance") {
                    Button {
                        if !coordinator.isNetworkConnected {
                            showOfflineAlert = true
                            return
                        }
                        Task {
                            _ = await coordinator.updateCollectionFromServers()
                            statusNote = "Collection updated from Radio-Browser."
                        }
                    } label: {
                        Label("Update Collection", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .accessibilityIdentifier("settings_update_collection_button")

                    Button {
                        if !coordinator.isNetworkConnected {
                            showOfflineAlert = true
                            return
                        }
                        showUpdateImagesConfirm = true
                    } label: {
                        Label("Update Station Images", systemImage: "photo.on.rectangle.angled")
                    }
                    .accessibilityIdentifier("settings_update_images_button")

                    Button {
                        exportedM3UText = coordinator.exportM3UString()
                        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(TransistorKeys.collectionM3UFile)
                        try? exportedM3UText.write(to: fileURL, atomically: true, encoding: .utf8)
                        exportedM3UFileURL = fileURL
                        showM3UExportSheet = true
                    } label: {
                        Label("Export M3U", systemImage: "list.bullet.rectangle")
                    }
                    .accessibilityIdentifier("settings_export_m3u_button")

                    Button {
                        showM3UImporter = true
                    } label: {
                        Label("Import M3U / PLS", systemImage: "square.and.arrow.down")
                    }
                    .accessibilityIdentifier("settings_import_m3u_button")

                    Button {
                        createBackup()
                    } label: {
                        Label("Backup Stations (ZIP)", systemImage: "archivebox")
                    }
                    .accessibilityIdentifier("settings_backup_button")

                    Button {
                        showBackupImporter = true
                    } label: {
                        Label("Restore Stations (ZIP)", systemImage: "arrow.counterclockwise")
                    }
                    .accessibilityIdentifier("settings_restore_button")
                }

                // MARK: - Advanced
                Section("Advanced") {
                    Toggle("Use Larger Buffer", isOn: Binding(
                        get: { coordinator.largeBufferEnabled },
                        set: { coordinator.setLargeBufferEnabled($0) }
                    ))
                    .accessibilityIdentifier("settings_large_buffer_toggle")

                    Toggle("Allow Local Streams", isOn: Binding(
                        get: { coordinator.allowLocalStreamsEnabled },
                        set: { coordinator.setAllowLocalStreams($0) }
                    ))
                    .accessibilityIdentifier("settings_local_streams_toggle")

                    Toggle("Edit Stations", isOn: Binding(
                        get: { coordinator.editStationsEnabled },
                        set: { coordinator.setEditStationsEnabled($0) }
                    ))
                    .accessibilityIdentifier("settings_edit_stations_toggle")

                    Toggle("Edit Streaming Links", isOn: Binding(
                        get: { coordinator.editStreamUrisEnabled },
                        set: { coordinator.setEditStreamUrisEnabled($0) }
                    ))
                    .disabled(!coordinator.editStationsEnabled)
                    .accessibilityIdentifier("settings_edit_stream_links_toggle")
                }

                // MARK: - About
                Section("About") {
                    Button {
                        let versionString = "Transistor \(TransistorKeys.versionName) (\(TransistorKeys.appVersionName))"
                        if let handler = onCopyText {
                            handler(versionString)
                        } else {
                            coordinator.copyToClipboard(versionString)
                        }
                        statusNote = "Copied version: \(TransistorKeys.versionName) (\(TransistorKeys.appVersionName))"
                        coordinator.showToast("Copied to clipboard.")
                    } label: {
                        HStack {
                            Label("App Version", systemImage: "info.circle")
                            Spacer()
                            Text("\(TransistorKeys.versionName) (\(TransistorKeys.appVersionName))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("settings_version_row")

                    Button {
                        showAbout = true
                    } label: {
                        Label("About & Credits", systemImage: "heart.text.square")
                    }
                    .accessibilityIdentifier("settings_about_button")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .accessibilityIdentifier("settings_done_button")
                }
            }
            .alert("Offline", isPresented: $showOfflineAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Connect to the Internet.")
            }
            .confirmationDialog(
                "Download latest version of all station images?",
                isPresented: $showUpdateImagesConfirm,
                titleVisibility: .visible
            ) {
                Button("Update") {
                    if !coordinator.isNetworkConnected {
                        showOfflineAlert = true
                        return
                    }
                    Task {
                        await coordinator.updateAllStationImages()
                        statusNote = "Station images updated."
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog(
                "Replace current collection of radio stations with the radio station from backup?",
                isPresented: $showRestoreConfirm,
                titleVisibility: .visible
            ) {
                Button("Restore", role: .destructive) {
                    if let data = pendingRestoreData {
                        do {
                            let count = try coordinator.restoreBackupArchiveData(data)
                            statusNote = "Restored \(count) files from backup."
                        } catch {
                            statusNote = error.localizedDescription
                        }
                    }
                    pendingRestoreData = nil
                }
                Button("Cancel", role: .cancel) {
                    pendingRestoreData = nil
                }
            }
            .sheet(isPresented: $showAbout) {
                AboutView()
            }
            .sheet(isPresented: $showM3UExportSheet) {
                if let url = exportedM3UFileURL {
                    ExportShareSheetView(
                        title: TransistorKeys.collectionM3UFile,
                        textContent: exportedM3UText,
                        fileURL: url
                    )
                }
            }
            .sheet(isPresented: $showBackupSheet) {
                if let url = backupFileURL {
                    ExportFileShareSheetView(title: TransistorKeys.collectionBackupFile, fileURL: url)
                }
            }
            .fileImporter(
                isPresented: $showM3UImporter,
                allowedContentTypes: [.plainText, .data, .item],
                allowsMultipleSelection: false
            ) { result in
                handleM3UImport(result)
            }
            .fileImporter(
                isPresented: $showBackupImporter,
                allowedContentTypes: [.zip, .data, .item],
                allowsMultipleSelection: false
            ) { result in
                handleBackupImport(result)
            }
        }
    }

    @State private var pendingRestoreData: Data?

    private func createBackup() {
        do {
            let data = try coordinator.createBackupArchiveData()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(TransistorKeys.collectionBackupFile)
            try data.write(to: url, options: .atomic)
            backupFileURL = url
            showBackupSheet = true
            statusNote = "Backed up collection (\(data.count) bytes)."
        } catch {
            statusNote = "Backup failed: \(error.localizedDescription)"
        }
    }

    private func handleM3UImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let secured = url.startAccessingSecurityScopedResource()
            defer { if secured { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                let added = coordinator.importPlaylistFileData(data, fileName: url.lastPathComponent)
                statusNote = "Imported \(added) station(s) from \(url.lastPathComponent)."
            } else {
                statusNote = "Unable to read playlist file."
            }
        case .failure(let error):
            statusNote = "Import failed: \(error.localizedDescription)"
        }
    }

    private func handleBackupImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let secured = url.startAccessingSecurityScopedResource()
            defer { if secured { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                if coordinator.collection.stations.isEmpty {
                    do {
                        let count = try coordinator.restoreBackupArchiveData(data)
                        statusNote = "Restored \(count) files from backup."
                    } catch {
                        statusNote = error.localizedDescription
                    }
                } else {
                    pendingRestoreData = data
                    showRestoreConfirm = true
                }
            } else {
                statusNote = "Unable to read backup archive."
            }
        case .failure(let error):
            statusNote = "Restore failed: \(error.localizedDescription)"
        }
    }
}

/// Share sheet for exporting actual collection.m3u file URL with preview.
struct ExportShareSheetView: View {
    let title: String
    let textContent: String
    let fileURL: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                ShareLink(
                    item: fileURL,
                    preview: SharePreview(title)
                ) {
                    Label("Share M3U Playlist", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .padding()
                }
                .accessibilityIdentifier("export_m3u_share_link")

                ScrollView {
                    Text(textContent)
                        .font(.caption.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .accessibilityIdentifier("export_m3u_preview")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("export_m3u_done_button")
                }
            }
        }
    }
}

/// Share sheet for exporting ZIP backup file.
struct ExportFileShareSheetView: View {
    let title: String
    let fileURL: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                Image(systemName: "archivebox.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(TransistorPalette.brandAccent)
                Text("Backup ready: \(title)")
                    .font(.headline)
                ShareLink(item: fileURL) {
                    Label("Share Backup Archive", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .padding()
                }
                .accessibilityIdentifier("export_backup_share_link")
            }
            .navigationTitle("Backup Stations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("export_backup_done_button")
                }
            }
        }
    }
}
