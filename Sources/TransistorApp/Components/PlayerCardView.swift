// SPDX-License-Identifier: AGPL-3.0-only
//
//  PlayerCardView.swift
//  Transistor
//
//  Floating expandable player card matching card_player.xml and MainActivityLayoutHolder.kt.
//

import SwiftUI
import UIKit
import TransistorCore

struct PlayerCardView: View {
    @EnvironmentObject var coordinator: CollectionCoordinator
    let station: Station
    var isDimmed: Bool = false
    @State private var isExpanded = false
    @State private var copiedFeedback = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isExpanded {
                expandedContent
            } else {
                collapsedContent
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(playerBackgroundColor)
                .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 4)
        )
        .opacity(isDimmed ? 0.5 : 1.0)
        .animation(.easeInOut(duration: 0.25), value: isDimmed)
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player_card")
    }

    private var playerBackgroundColor: Color {
        Color(.secondarySystemBackground)
    }

    private var collapsedContent: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    StationArtworkView(station: station, size: 52, store: coordinator.store)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(station.name)
                            .font(.headline)
                            .lineLimit(1)
                            .accessibilityIdentifier("player_station_name")

                        Text(activeMetadataText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .accessibilityIdentifier("player_station_metadata")
                    }

                    Spacer(minLength: 4)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("player_expand_button")
            .accessibilityLabel("Expand player details")

            if coordinator.sleepTimerRunning && coordinator.sleepTimerRemaining > 0 {
                Text(DateTimeHelper.convertToMinutesAndSeconds(seconds: coordinator.sleepTimerRemaining))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("player_collapsed_sleep_time")
            }

            playPauseButton
        }
    }

    private var expandedContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header row
            HStack(spacing: 12) {
                StationArtworkView(station: station, size: 52, store: coordinator.store)

                VStack(alignment: .leading, spacing: 2) {
                    Text(station.name)
                        .font(.headline)
                        .lineLimit(1)
                        .accessibilityIdentifier("player_station_name")

                    Text(activeMetadataText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("player_station_metadata")
                }

                Spacer(minLength: 4)

                playPauseButton
            }

            Divider()

            // Streaming link
            VStack(alignment: .leading, spacing: 4) {
                Label("Streaming link", systemImage: "music.note")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Button {
                    copyStreamURL()
                } label: {
                    HStack {
                        Text(station.getStreamUri())
                            .font(.caption.monospaced())
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Image(systemName: copiedFeedback ? "checkmark.circle.fill" : "doc.on.doc")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("player_stream_url_copy")
            }

            // Currently playing metadata history
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Currently playing")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        copyMetadataHistory()
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.subheadline)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("player_metadata_copy_button")
                    .accessibilityLabel("Copy metadata history")
                }

                HStack(spacing: 8) {
                    Button {
                        coordinator.previousMetadataEntry()
                    } label: {
                        Image(systemName: "chevron.left")
                            .padding(6)
                    }
                    .buttonStyle(.plain)
                    .disabled(coordinator.metadataHistory.isEmpty)
                    .accessibilityIdentifier("player_metadata_prev_button")
                    .accessibilityLabel("Previous now playing metadata entry")

                    Text(activeMetadataText)
                        .font(.caption)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                        .onLongPressGesture(minimumDuration: 0.4) {
                            copyMetadataHistory()
                        }
                        .accessibilityIdentifier("player_metadata_history_text")

                    Button {
                        coordinator.nextMetadataEntry()
                    } label: {
                        Image(systemName: "chevron.right")
                            .padding(6)
                    }
                    .buttonStyle(.plain)
                    .disabled(coordinator.metadataHistory.isEmpty)
                    .accessibilityIdentifier("player_metadata_next_button")
                    .accessibilityLabel("Next now playing metadata entry")
                }
            }

            // Sleep Timer controls
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sleep Timer")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if coordinator.sleepTimerRunning && coordinator.sleepTimerRemaining > 0 {
                        Text(DateTimeHelper.convertToMinutesAndSeconds(seconds: coordinator.sleepTimerRemaining))
                            .font(.subheadline.monospacedDigit().weight(.medium))
                            .accessibilityIdentifier("player_sleep_timer_remaining")
                            .accessibilityLabel("Time remaining on sleep timer: \(DateTimeHelper.convertToMinutesAndSeconds(seconds: coordinator.sleepTimerRemaining))")
                    } else {
                        Text("Off (tap +15m)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("player_sleep_timer_off")
                    }
                }

                Spacer()

                if coordinator.sleepTimerRunning {
                    Button {
                        coordinator.cancelSleepTimer()
                    } label: {
                        Image(systemName: "xmark.circle")
                            .font(.title3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("player_sleep_timer_cancel_button")
                    .accessibilityLabel("Cancel sleep timer")
                }

                Button {
                    coordinator.startOrExtendSleepTimer()
                } label: {
                    Label(coordinator.sleepTimerRunning ? "+15m" : "Start", systemImage: "moon.zzz")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("player_sleep_timer_start_button")
                .accessibilityLabel("Start sleep timer")
            }

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded = false
                }
            } label: {
                HStack {
                    Spacer()
                    Text("Collapse")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("player_collapse_button")
        }
    }

    private var playPauseButton: some View {
        ZStack {
            if coordinator.playbackStatus == .buffering && isCurrentlyPlaying {
                ProgressView()
                    .progressViewStyle(.circular)
                    .frame(width: 44, height: 44)
            } else {
                Button {
                    coordinator.togglePlayback(for: station)
                } label: {
                    Image(systemName: isCurrentlyPlaying ? "stop.fill" : "play.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.resolveAccent(dynamicEnabled: coordinator.dynamicColorsEnabled, station: coordinator.currentStation)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("player_play_pause_button")
                .accessibilityLabel(isCurrentlyPlaying ? "Stop playback" : "Play playback")
            }
        }
    }

    private var activeMetadataText: String {
        if !coordinator.currentMetadata.isEmpty {
            return coordinator.currentMetadata
        }
        return station.name
    }

    private var isCurrentlyPlaying: Bool {
        coordinator.currentlyPlayingStationUuid == station.uuid && coordinator.isPlaying
    }

    private func copyStreamURL() {
        coordinator.copyToClipboard(station.getStreamUri())
        flashCopied()
    }

    private func copyMetadataHistory() {
        coordinator.copyMetadataHistoryToClipboard()
        flashCopied()
    }

    private func flashCopied() {
        copiedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            copiedFeedback = false
        }
    }
}
