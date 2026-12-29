// SPDX-License-Identifier: AGPL-3.0-only
//
//  StationArtworkView.swift
//  Transistor
//
//  Displays cached station artwork with colored circular background fallback,
//  matching card_station.xml and card_player.xml.
//

import SwiftUI
import UIKit
import TransistorCore

struct StationArtworkView: View {
    let station: Station
    let size: CGFloat
    let store: CollectionStorageProtocol
    @State private var loadedImage: UIImage?

    init(station: Station, size: CGFloat, store: CollectionStorageProtocol) {
        self.station = station
        self.size = size
        self.store = store
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(argb: station.imageColor))
                .frame(width: size, height: size)

            if let uiImage = loadedImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                Image(systemName: "radio")
                    .font(.system(size: size * 0.42, weight: .medium))
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel("Station image: \(station.name)")
        .onAppear {
            reloadImage()
        }
        .onChange(of: station.image) { _ in
            reloadImage()
        }
        .onChange(of: station.smallImage) { _ in
            reloadImage()
        }
    }

    private func reloadImage() {
        if let data = store.loadStationImageData(for: station, small: true) {
            loadedImage = UIImage(data: data)
        } else {
            loadedImage = nil
        }
    }
}
