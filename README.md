# Transistor iOS

<!-- SPDX-License-Identifier: AGPL-3.0-only -->

A native iOS port of **Transistor - Simple Radio App** (by [Y20K.org](https://codeberg.org/y20k/transistor)), built with **Swift**, **SwiftUI**, **AVFoundation**, and **MediaPlayer**.

Version 1.0.0 ("The Width of a Circle")

## Features

- **Minimalist Internet Radio Player**: Play MP3, AAC, Ogg/Opus, and HLS radio streams with automatic reconnection, larger buffer option, and background audio playback (`UIBackgroundModes: [audio]`).
- **Lock Screen & Control Center**: Live Now Playing metadata via `MPNowPlayingInfoCenter` with play, pause, next station, previous station, and stop controls via `MPRemoteCommandCenter`.
- **Live Track Info (ICY Metadata)**: Displays current artist/track title streamed via ICY metadata with scrollable/deduplicated history, copy-to-clipboard, and Lock Screen updates.
- **Sleep Timer**: Start (+15 min), extend (+15 min), pause/resume with playback, cancel, live `MM:SS` countdown, and automatic pause on expiry.
- **Station Search & Add**:
  - Search stations on [radio-browser.info](https://www.radio-browser.info) with automatic mirror failover.
  - Enter direct stream URLs, or import `.m3u` / `.m3u8` / `.pls` playlists from remote URLs or local files.
  - Add stations manually with custom name and stream address.
- **Collection & Curation**:
  - JSON persistence compatible with Transistor's `collection.json` format.
  - Star/unstar stations (starred stations sorted first, then case-insensitive name).
  - Edit station names, streaming links, and custom artwork via PhotosPicker.
  - Delete stations via swipe with an Undo banner.
  - Export and import M3U playlists, and full ZIP backup/restore including station artwork with zip-slip protection.
- **Settings & About**: Dark / Light / System theme, Dynamic Colors, UI transparency effect, Tap Radio Station playback, Larger Buffer, Allow Local Streams, Edit Stations, Edit Streaming Links, Update Collection, Update Station Images, and About & Credits.

## Architecture

- `Sources/TransistorCore` (`TransistorCore` static library): All models, M3U/PLS parsers, stream URL/MIME validator, Radio-Browser API client, stream probe service, JSON collection store, ZIP backup/restore codec, ICY metadata parser, sleep timer, AVPlayer streaming engine, station image processor, network monitor, preferences store, and `CollectionCoordinator`.
- `Sources/TransistorApp` (`Transistor` app target): Native SwiftUI interface (`StationListView`, `PlayerCardView`, `StationRowView`, `AddStationSheet`, `EditStationSheet`, `SettingsView`, `AboutView`).
- `Tests/TransistorTests`: Unit and integration tests linking `TransistorCore`.
- `UITests/TransistorUITests`: End-to-end XCUITest flows on iOS Simulator.

## Upstream Attribution & License

- Upstream Android project: [y20k/transistor](https://codeberg.org/y20k/transistor) (commit `ade4b11`), licensed under the **MIT License** (`Copyright (c) 2015-26 - Y20K.org`). See [NOTICE](NOTICE) for the preserved MIT notice.
- This native iOS port is licensed under **AGPL-3.0-only**. See [LICENSE](LICENSE).
- See [PARITY.md](PARITY.md) for the full upstream-to-Swift mapping.
