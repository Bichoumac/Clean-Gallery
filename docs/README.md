# Documentation index

Every documentation file in the repository, with a one-line description. Start with [progress.md](progress.md) to see where the project stands.

Last updated: 2026-12-22 — Release 1.2.1

## Project

| File | Description |
| --- | --- |
| [../README.md](../README.md) | Overview, setup, build, run and test commands. |
| [../PRIVACY.md](../PRIVACY.md) | Privacy policy, French and English; the published page must match it. |
| [../LICENSE](../LICENSE) | GNU GPL v3. |
| [../AGENTS.md](../AGENTS.md) | Entry point for AI assistants: commands, architecture map, rules. |
| [../CHANGELOG.md](../CHANGELOG.md) | Changes per milestone. |
| [progress.md](progress.md) | Milestone status, known issues, next steps. |
| [working-notes.md](working-notes.md) | Where to pick up, working agreements with the product owner, development machine notes. |

## Technical reference

| File | Description |
| --- | --- |
| [architecture.md](architecture.md) | Layers, module map, tabs, data flow and dependency rules. |
| [design.md](design.md) | Design system, the Éclat Soleil identity: palette, typography, shapes, logo, motion. |
| [visual-refresh.md](visual-refresh.md) | Brief of that identity: mockups, screens, code, copy, and the choices made while building it. |
| [design-assets/](design-assets/) | Logo files, Android icon resources, mockups and their HTML sources. |
| [database.md](database.md) | Drift schema, indexes and migration history. |
| [platform-android.md](platform-android.md) | Permissions and the native Kotlin channel API. |
| [analysis-engine.md](analysis-engine.md) | Analysis algorithms (capture dates, exact duplicates, bursts, similar photos, best pick), thresholds, rationale and performance. |
| [testing.md](testing.md) | Test strategy, commands and fixtures. |
| [bug-hunt-1.2.1.md](bug-hunt-1.2.1.md) | Every bug found in 1.2.0: symptom, cause, fix, and how it was checked. |
| [release.md](release.md) | Versions, upload key and signing, release checklist, GitHub releases, F-Droid, Play Console forms. |
| [../fastlane/metadata/android/](../fastlane/metadata/android/) | Store titles, descriptions and icon in English and French, read by F-Droid. |

Planned file: `features/people.md` (M10, postponed).

## Features

| File | Description |
| --- | --- |
| [features/onboarding.md](features/onboarding.md) | First-launch flow and permission requests. |
| [features/library.md](features/library.md) | Photos and Videos timelines, Albums tab, grid. |
| [features/viewer.md](features/viewer.md) | Full-screen viewer and video playback. |
| [features/favorites.md](features/favorites.md) | System favorites. |
| [features/sharing.md](features/sharing.md) | Share sheet and location removal. |
| [features/trash.md](features/trash.md) | The two trashes (Android's, the default, and Clean Gallery's), retention and purge. |
| [features/settings.md](features/settings.md) | Settings tab. |
| [features/about.md](features/about.md) | About page, privacy policy link, licenses and credits. |
| [features/duplicates.md](features/duplicates.md) | Duplicates tile and screen: certain and similar groups, Best badge, Not duplicates, cleaning. |
| [features/stats.md](features/stats.md) | Stats tab: storage dashboard. |
| [features/cleanup.md](features/cleanup.md) | Cleanup lists: old screenshots, large videos, blurry photos. |
| [features/swipe.md](features/swipe.md) | Sort mode: swipe left to trash, right to keep, undo, resumable sessions. |
| [features/map.md](features/map.md) | Map of located photos, clusters, area grid, info panel mini map. |
| [features/editor.md](features/editor.md) | Photo editor: crop, straighten, adjustments, Enhance, vignette, pencil, blur, pixelate, texts, saving. |
| [features/scan.md](features/scan.md) | Document scanner: page corners, perspective, color / gray / black and white. |
| [features/search.md](features/search.md) | Search: file name, type, favorites, folder, area picked on the map, dates. |
| [features/user-albums.md](features/user-albums.md) | User albums: create, add from a selection or the viewer, remove, cover, rename, delete; no file is ever moved. |
| [features/slideshow.md](features/slideshow.md) | Slideshows: entry points, options, music, player, saved slideshows. |
| [features/memories.md](features/memories.md) | Memories ("This week, 1 year ago"), memory card and list, rituals, notifications without background work. |

One file per feature is added as each feature is built.

## Decisions

| ADR | Decision |
| --- | --- |
| [0001](decisions/0001-flutter-and-package-stack.md) | Flutter version and package stack |
| [0002](decisions/0002-layered-architecture.md) | Layered architecture with platform interfaces |
| [0003](decisions/0003-riverpod-and-go-router.md) | Riverpod with code generation, and go_router |
| [0004](decisions/0004-drift-database.md) | Drift on a background isolate |
| [0005](decisions/0005-lints.md) | `very_good_analysis` lints and exceptions |
| [0006](decisions/0006-permissions.md) | Permission handling and `minSdk 30` |
| [0007](decisions/0007-android-toolchain.md) | Android toolchain: AGP 9.4.1, Gradle 9.6.0, `compileSdk 37` |
| [0008](decisions/0008-navigation-and-visual-identity.md) | Five-tab navigation and own visual identity |
| [0009](decisions/0009-media-access.md) | Media access with `photo_manager` and own image providers |
| [0010](decisions/0010-photo-zoom.md) | Own photo zoom instead of `photo_view` or `InteractiveViewer` |
| [0011](decisions/0011-video-playback.md) | Video playback with `video_player` and own controls |
| [0012](decisions/0012-sort-and-date-filter.md) | Sorting and date filter in every timeline |
| [0013](decisions/0013-trash-purge-without-background-job.md) | Trash purge at launch and resume, without a background job |
| [0014](decisions/0014-native-sharing.md) | Sharing with native intents instead of `share_plus` |
| [0015](decisions/0015-persistent-media-index.md) | Persistent media index in Drift |
| [0016](decisions/0016-capture-dates-at-index-time.md) | Capture dates resolved at index time, without reading files |
| [0017](decisions/0017-exact-duplicates-sha256.md) | Exact duplicates with SHA-256 on size collisions |
| [0018](decisions/0018-perceptual-hashes-from-thumbnails.md) | Perceptual hashes from grayscale thumbnails, computed in Dart |
| [0019](decisions/0019-similar-photo-search.md) | Similar photo search with multi-index hashing instead of a BK-tree |
| [0020](decisions/0020-blur-and-brightness-with-the-hashes.md) | Blur and brightness measured with the hashes, on 256-pixel thumbnails |
| [0021](decisions/0021-hazy-photos-are-not-blurry.md) | Hazy photos are not blurry: sharpness relative to contrast |
| [0022](decisions/0022-map-tiles-and-grid-clusters.md) | Map: OpenStreetMap tiles with flutter_map, clusters on a grid |
| [0023](decisions/0023-editor-color-matrix-preview.md) | Editor: the edit as data, one paint function for preview and saving |
| [0024](decisions/0024-document-scanner.md) | Document scanner: Otsu threshold, perspective on the canvas |
| [0025](decisions/0025-user-albums-in-the-database.md) | User albums in the database, never as folders |
| [0026](decisions/0026-saved-slideshows-without-video.md) | Slideshows played live, saved as lists |
| [0027](decisions/0027-notifications-without-background-work.md) | Memory and ritual notifications without background work |
| [0028](decisions/0028-warm-eclat-identity.md) | Warm Éclat Soleil visual identity |
| [0029](decisions/0029-face-model.md) | Face detection and recognition models (postponed) |
| [0030](decisions/0030-ads-and-purchase.md) | Ads and purchase behind two interfaces (superseded by 0032) |
| [0031](decisions/0031-page-transitions.md) | Page transitions of our own |
| [0032](decisions/0032-open-source-without-ads.md) | Open source, without ads |
| [0033](decisions/0033-release-signing.md) | Release signing from a key outside the repository |
| [0034](decisions/0034-wider-similarity-tolerance.md) | Wider similarity tolerance, through the time window |
| [0035](decisions/0035-manual-duplicate-groups-in-the-database.md) | Manual duplicate groups in their own tables |
| [0036](decisions/0036-opt-in-release-check.md) | Opt-in weekly check for a newer release |
| [0037](decisions/0037-use-the-system-trash.md) | Use the system trash when available |
| [0038](decisions/0038-ungroup-what-the-app-found.md) | Ungroup what the app found |
