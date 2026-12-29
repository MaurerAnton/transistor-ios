// SPDX-License-Identifier: AGPL-3.0-only
//
//  StationListView.swift
//  Transistor
//
//  Main station collection screen matching MainFragment.kt and fragment_main.xml.
//

import SwiftUI
import TransistorCore

struct StationListView: View {
    @EnvironmentObject var coordinator: CollectionCoordinator
    @State private var showAddStation = false
    @State private var showSettings = false
    @State private var showAbout = false

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                topActionBar

                if coordinator.collection.stations.isEmpty {
                    onboardingView
                } else {
                    stationListScroll
                }
            }

            // Bottom floating Player Card + Undo Banner
            VStack(spacing: 6) {
                if let deleted = coordinator.lastDeletedStation {
                    undoBanner(stationName: deleted.station.name)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if let current = coordinator.currentStation {
                    PlayerCardView(station: current)
                }
            }
            .padding(.bottom, 4)
        }
        .overlay(alignment: .top) {
            if let toast = coordinator.toastMessage {
                toastOverlay(toast)
            }
        }
        .sheet(isPresented: $showAddStation) {
            AddStationSheet()
                .environmentObject(coordinator)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(coordinator)
        }
        .sheet(isPresented: $showAbout) {
            AboutView()
        }
    }

    private var topActionBar: some View {
        HStack(spacing: 12) {
            Button {
                showAddStation = true
            } label: {
                Label("Add Station", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("add_station_button")

            Spacer()

            if coordinator.isManagingImages {
                ProgressView()
                    .scaleEffect(0.9)
                    .accessibilityIdentifier("image_refresh_indicator")
            }

            Button {
                showSettings = true
            } label: {
                Label("Settings", systemImage: "gearshape")
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("open_settings_button")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.systemBackground))
    }

    private var onboardingView: some View {
        VStack(spacing: 16) {
            Spacer()

            VStack(spacing: 6) {
                HStack(spacing: 20) {
                    Image(systemName: "arrow.up.left")
                        .font(.title2)
                        .foregroundStyle(TransistorPalette.brandAccent)
                    Text("Get started")
                        .font(.title2.weight(.bold))
                    Image(systemName: "arrow.up.right")
                        .font(.title2)
                        .foregroundStyle(TransistorPalette.brandAccent)
                }

                Image(systemName: "radio")
                    .font(.system(size: 72))
                    .foregroundStyle(.white)
                    .frame(width: 112, height: 112)
                    .background(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(TransistorPalette.brandAccent)
                    )
                    .padding(.top, 16)
                    .accessibilityLabel("App icon depicting an old radio")
                    .accessibilityIdentifier("onboarding_app_icon")

                Text("Transistor")
                    .font(.largeTitle.weight(.bold))
                    .padding(.top, 8)

                Text("Radio App")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(spacing: 4) {
                Text("It started out with butterflies")
                    .italic()
                Text("On a velvet afternoon")
                    .italic()
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.bottom, 32)
            .accessibilityIdentifier("onboarding_quotes")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }

    private var stationListScroll: some View {
        List {
            ForEach(coordinator.collection.stations) { station in
                StationRowView(
                    station: station,
                    isCurrentlyPlaying: coordinator.currentlyPlayingStationUuid == station.uuid && coordinator.isPlaying,
                    onPlayTapped: {
                        coordinator.togglePlayback(for: station)
                    }
                )
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowSeparator(.visible)
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    Button {
                        coordinator.toggleStarredStation(uuid: station.uuid)
                    } label: {
                        Label(station.starred ? "Unstar" : "Star", systemImage: station.starred ? "star.slash.fill" : "star.fill")
                    }
                    .tint(TransistorPalette.starColor)
                    .accessibilityIdentifier("station_swipe_star_\(station.name)")
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        coordinator.deleteStation(uuid: station.uuid)
                    } label: {
                        Label("Remove", systemImage: "trash")
                    }
                    .accessibilityIdentifier("station_swipe_delete_\(station.name)")
                }
            }

            // Bottom inset spacer so final row is not covered by floating PlayerCardView
            Color.clear
                .frame(height: 180)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .accessibilityIdentifier("station_list_scroll")
    }

    private func undoBanner(stationName: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "trash")
                .foregroundStyle(.white)
            Text("Removed \(stationName)")
                .font(.footnote)
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer()
            Button("Undo") {
                withAnimation {
                    coordinator.undoLastDelete()
                }
            }
            .font(.footnote.weight(.bold))
            .foregroundStyle(.yellow)
            .accessibilityIdentifier("undo_delete_button")

            Button {
                coordinator.dismissUndo()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("dismiss_undo_button")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.black.opacity(0.85))
        )
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
    }

    private func toastOverlay(_ message: String) -> some View {
        HStack(spacing: 8) {
            Text(message)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .accessibilityIdentifier("toast_banner")
            Spacer(minLength: 4)
            Button {
                coordinator.toastMessage = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            Capsule().fill(Color.black.opacity(0.86))
        )
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                if coordinator.toastMessage == message {
                    coordinator.toastMessage = nil
                }
            }
        }
    }
}
