# Feature & Source Parity Mapping — Transistor iOS

<!-- SPDX-License-Identifier: AGPL-3.0-only -->

Upstream repository: `https://codeberg.org/y20k/transistor` (commit `ade4b11`, MIT License)  
Target repository: `https://github.com/MaurerAnton/transistor-ios` (AGPL-3.0-only)

## Upstream Kotlin / Resource to Swift Mapping

| Upstream File | Swift Counterpart | Status |
|---|---|---|
| `Keys.kt` | `Sources/TransistorCore/Models/TransistorKeys.swift` | Complete |
| `core/Station.kt` | `Sources/TransistorCore/Models/Station.swift` | Complete |
| `core/Collection.kt` | `Sources/TransistorCore/Models/Collection.swift` | Complete |
| `ui/PlayerState.kt` | `Sources/TransistorCore/Models/PlayerState.swift` | Complete |
| `ui/MainActivityLayoutHolder.kt` | `Sources/TransistorApp/Components/PlayerCardView.swift` | Complete |
| `ui/MainFragmentLayoutHolder.kt` | `Sources/TransistorApp/Views/StationListView.swift` | Complete |
| `BaseMainActivity.kt` / `MainActivity.kt` | `Sources/TransistorCore/Service/CollectionCoordinator.swift`, `Sources/TransistorApp/TransistorApp.swift` | Complete |
| `BasePlayerService.kt` / `PlayerService.kt` | `Sources/TransistorCore/Audio/AudioPlayerEngine.swift` (`AVStreamPlayer`), `Sources/TransistorCore/Audio/SleepTimer.swift` | Complete |
| `MainFragment.kt` | `Sources/TransistorApp/Views/StationListView.swift` | Complete |
| `collection/CollectionViewModel.kt` | `Sources/TransistorCore/Service/CollectionCoordinator.swift` | Complete |
| `collection/CollectionAdapter.kt` | `Sources/TransistorApp/Components/StationRowView.swift` | Complete |
| `dialogs/FindStationDialog.kt` | `Sources/TransistorApp/Sheets/AddStationSheet.swift` | Complete |
| `dialogs/AddStationDialog.kt` | `Sources/TransistorApp/Sheets/AddStationSheet.swift` | Complete |
| `dialogs/YesNoDialog.kt` / `ErrorDialog.kt` | `SettingsView.swift`, `StationListView.swift` (confirmation dialogs / toast banners) | Complete |
| `SettingsFragment.kt` | `Sources/TransistorApp/Views/SettingsView.swift`, `Sources/TransistorApp/Views/AboutView.swift` | Complete |
| `helpers/CollectionHelper.kt` | `Collection.swift`, `M3UParser.swift`, `PLSParser.swift`, `CollectionCoordinator.swift` | Complete |
| `helpers/FileHelper.kt` | `Sources/TransistorCore/Storage/CollectionStore.swift` | Complete |
| `helpers/BackupHelper.kt` | `Sources/TransistorCore/Storage/BackupArchiveService.swift` | Complete |
| `helpers/ImportHelper.kt` | `Station.swift`, `CollectionStore.swift`, `CollectionCoordinator.swift` | Complete |
| `helpers/PreferencesHelper.kt` | `Sources/TransistorCore/Storage/PreferencesStore.swift` | Complete |
| `helpers/NetworkHelper.kt` | `Sources/TransistorCore/Service/StreamProbeService.swift`, `Sources/TransistorCore/Service/NetworkMonitor.swift` | Complete |
| `helpers/DownloadHelper.kt` | `Sources/TransistorCore/Storage/StationImageService.swift`, `CollectionCoordinator.swift` | Complete |
| `helpers/UpdateHelper.kt` | `Sources/TransistorCore/Service/StationUpdater.swift` | Complete |
| `helpers/AudioHelper.kt` | `Sources/TransistorCore/Audio/ICYParser.swift`, `AudioPlayerEngine.swift` | Complete |
| `helpers/DateTimeHelper.kt` | `Sources/TransistorCore/Parsers/DateTimeHelper.swift` | Complete |
| `helpers/UiHelper.kt` | `Sources/TransistorCore/Utilities/ColorHelper.swift`, `StationArtworkView.swift` | Complete |
| `helpers/AppThemeHelper.kt` | `PlayerState.swift` (`AppThemeMode`), `TransistorApp.swift` | Complete |
| `helpers/ShortcutHelper.kt` | `Sources/TransistorCore/Service/NetworkMonitor.swift` (`TransistorLaunchAction`) | Complete |
| `search/DirectInputCheck.kt` | `Sources/TransistorCore/Service/StreamProbeService.swift` | Complete |
| `search/RadioBrowserResult.kt` | `Sources/TransistorCore/Service/RadioBrowserService.swift` | Complete |
| `search/RadioBrowserSearch.kt` | `Sources/TransistorCore/Service/RadioBrowserService.swift` | Complete |
| `search/SearchResultAdapter.kt` | `Sources/TransistorApp/Sheets/AddStationSheet.swift` | Complete |

## Functional Parity Checklist

- [x] **Station & Collection model**: Full JSON `collection.json` Codable compatibility including legacy Gson date formats (`M/d/yy h:mm a`) and RFC 2822 fallback.
- [x] **Playlist parsers**: Extended M3U/M3U8 (`#EXTINF`, comments, BOM, CRLF, relative URLs, fallback URLs) and PLS (`FileN`, `TitleN`, `LengthN`, case-insensitive, relative URLs), plus M3U/PLS export.
- [x] **Stream URL validation & probing**: Content-type header parsing, redirect following (max 5), `application/octet-stream` Content-Disposition resolution, HLS mislabelled-as-M3U detection, ICY `icy-name`/`icy-br` extraction, local network blocking.
- [x] **Radio-Browser.info API**: Keyword search, UUID lookup, mirror failover, click opt-in privacy control, and deterministic `URLProtocol`-testable `URLSession` client.
- [x] **Streaming Playback Engine**: `AVPlayer` + `AVAudioSession.Category.playback` + `UIBackgroundModes: [audio]` + ICY timed metadata output + automatic reconnection (5s interval, up to 20 attempts) + buffer multiplier (1x / 8x).
- [x] **Lock Screen / Control Center**: `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter` play/pause/toggle/next/previous/stop.
- [x] **Sleep Timer**: Start (+15 min), extend (+15 min), pause/resume with playback, cancel, live countdown (`MM:SS`), auto-pause on expiry.
- [x] **Station Management**: Add via search, manual URL, playlist URL; edit name/stream/image; star/unstar with sort; swipe-to-delete with Undo banner; custom image picking via PhotosPicker; clipboard copy of stream URL and metadata history.
- [x] **Backup & Restore**: M3U export/import via file picker and ShareLink; full collection + artwork ZIP backup/restore with zip-slip protection.
- [x] **Settings & Themes**: Follow System / Light / Dark theme, Dynamic Colors, UI transparency, Tap Radio Station, Update Collection, Update Station Images, Larger Buffer, Allow Local Streams, Edit Stations, Edit Stream Links, About & Credits with upstream MIT attribution.
- [x] **Upstream App Icon**: Converted to 1024x1024 iOS AppIcon with MIT attribution in `NOTICE`.
