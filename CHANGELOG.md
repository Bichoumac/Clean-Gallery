# Changelog

All notable changes to this project are documented here: one section per milestone until 1.0.0, then one per release. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

Last updated: 2026-12-22 — Release 1.2.1

## [Unreleased]

## [1.2.1] — 2026-12-22

A bug hunt through the whole app, a new bottom bar in the viewer, and grouping made easy. Every bug, with its cause and how the fix was checked: [bug-hunt-1.2.1.md](docs/bug-hunt-1.2.1.md).

### Added

- **Group and Ungroup in one tap** ([ADR 0038](docs/decisions/0038-ungroup-what-the-app-found.md)): both buttons show as soon as photos are selected. *Remove* and *Ungroup* are also in the viewer and on every card of the Duplicates screen, for identical copies and bursts too, which could not be ungrouped before. All have an *Undo*, no file changes, and a new analysis does not bring the group back.

### Changed

- **The viewer's bottom bar** is redone for groups: one gradient, centred thumbnails, a small petal on the best photo, buttons with words. In clean mode only the thumbnails stay, at the very bottom.
- **Android 14 and later is what is supported.** The app still installs from Android 11, without a promise.

### Fixed

- **No photo showed on Android 11 and 12**: access was refused without being asked.
- **Saving an edited or scanned photo** from `Download/` and similar folders failed; the copy now goes to `Pictures/`.
- **The slideshow and its music** went on after leaving the app.
- **The editor and the scanner** loaded for ever on an unreadable photo.
- **Sort mode**: quick swipes could miss Android's trash, and *Undo* could take back the wrong card.
- **Viewer**: swiping blocked after trashing a zoomed photo; another photo shown when a new one arrived; photos left sideways after a turned video.
- **Very large libraries**: lists and favorites with thousands of items.
- **Selections and the Trash** kept items deleted elsewhere; a partial restore was announced as complete.
- **Dates** a day off around the change to summer or winter time.
- **The chosen filter** was white on yellow in the light theme; it is dark now.
- **Small screens, landscape and large text**: overflows in Duplicates, the map, sort mode and several sheets. Numbers follow the language (1,5° in French).

## [1.2.0] — 2026-12-14

Third release: manual duplicate groups, a clearer viewer strip and trash, Android's trash as a setting, and an opt-in check for new releases.

### Added

- **Android's trash as a setting** ([issue #28](https://github.com/Bichoumac/Clean-Gallery/issues/28), [ADR 0037](docs/decisions/0037-use-the-system-trash.md)): *Settings → Trash → Move deleted items to* is shown and offers Android's trash (the default) or Clean Gallery's trash. Android's trash is the one other gallery apps see too. With Android's trash the system asks to confirm each time (none with Media management on Android 12 and later), and Android decides how long items stay (typically 30 days); the retention in Settings and the purge apply to Clean Gallery's trash only. When Android's trash is chosen, the Trash screen also lists the items in Android's trash with their days left, to restore or delete for good, with its own *Empty Android's trash* button; with Clean Gallery's trash chosen the Trash screen and the Albums count show the app trash only. A declined take-out of Android's trash (Undo, group strip, swipe Undo) changes nothing and says so; deleting for good in several requests says how many items went if one is declined; the swipe Undo no longer removes the previous card's decision. The setting is available (the constant `systemTrashEnabled` is `true`) since the owner confirmed the checks on Samsung and Xiaomi phones on 2026-12-13, see [testing.md](docs/testing.md#issue-28--androids-trash-to-verify-on-a-device). Privacy policy updated.
- **Opt-in check for new releases** ([issue #27](https://github.com/Bichoumac/Clean-Gallery/issues/27), [ADR 0036](docs/decisions/0036-opt-in-release-check.md)): *Settings → Updates → Check for new releases*, off by default. When on, the app asks GitHub once a week at most, at launch or on return to the app (no background job), for the latest release tag, and shows a pop-up with the version and a *View release* button when it is newer than the installed one. Without a network the check is skipped and not retried for a week; a version already shown is not shown again. Nothing but the request for the tag is sent. The privacy policy (French and English) and the INTERNET permission notes now say the network has this second use.
- **Manual duplicate groups** ([issue #24](https://github.com/Bichoumac/Clean-Gallery/issues/24), [ADR 0035](docs/decisions/0035-manual-duplicate-groups-in-the-database.md)): select photos in a grid and tap *Compare* to group them by hand, *Add to a group* to add photos to a group, and merge two or more groups from the duplicates screen. Manual groups are saved, so a new analysis leaves them alone; they have their own **Manual** chip and section, are reviewed like the others (Best, picks, trash with Undo), and ignore the period and the "Not duplicates" pairs. They stack in the timelines like the automatic groups. The best photo is chosen by the same rule as for the automatic groups. A photo can be removed from a manual group (on its card or in the viewer's strip) and some photos of a group split into a new one; *Ungroup*, merging, removing and splitting have an *Undo*; *Compare* on photos that already form a group opens that group.

### Changed

- **The default trash destination is Android's trash** ([issue #28](https://github.com/Bichoumac/Clean-Gallery/issues/28), [ADR 0037](docs/decisions/0037-use-the-system-trash.md) amendment of 2026-12-13): a new install sends deleted items to Android's trash by default, and the setting *Move deleted items to* is shown. A user who updates keeps Clean Gallery's trash (their current configuration, owner's decision) unless they change it in Settings. Privacy policy (French and English) updated.
- **The Trash behaves like a regular album** ([issue #26](https://github.com/Bichoumac/Clean-Gallery/issues/26)): a tap on a trashed item opens it full screen in the viewer, with swipe, zoom and the details panel, which now shows the days left before it is deleted for good. Swiping browses the trash items only. The viewer's action bar offers *Restore* and *Delete for good* (with the usual confirmation) instead of share, edit and move to trash; after either, the viewer moves to the next trashed item, or closes when the trash is empty. Selecting several items (Restore, Delete for good) moves to a long press; taps then toggle the selection, as in the albums. *Empty trash* is unchanged.
- **Group thumbnails stay in the viewer's clean mode** ([issue #25](https://github.com/Bichoumac/Clean-Gallery/issues/25)): tapping a photo hid the whole group strip, so the user could not switch between the photos of its group. The strip's thumbnails now stay on screen in clean mode, and a tap on one shows that photo; Keep, Trash, Undo and Remove from group stay hidden until the controls come back; a tap on the band where the bar was reaches the photo.

### Fixed

- **Follow-ups of the viewer strip and the trash** ([issue #41](https://github.com/Bichoumac/Clean-Gallery/issues/41)): a move to a photo that never came no longer blocks the group strip, a Trash from the strip lands on the right photo, an action-bar trash of a strip member takes it out of the strip, a quick second Undo works with the app's trash, Restore of an item already gone from the Trash says so, an item in both trashes shows once, Undo goes to the trash it came from, and the strip drops its thumbnails at large text sizes instead of crowding the snackbar.
- **Undo snackbar over the top bar in landscape** ([issue #30](https://github.com/Bichoumac/Clean-Gallery/issues/30)): on a short screen (under 500 dp high, a phone in landscape) with a duplicate group, the group strip and the action bar left no room, so the snackbar covered the back button and Flutter reported "Floating SnackBar presented off screen". The strip now shows only its title and the Trash and Keep row there, without the thumbnails; taller screens are unchanged. In clean mode on a short screen the whole bottom block fades, and the strip's title no longer says "tap to compare".
- **Group strip after a trash** ([issue #31](https://github.com/Bichoumac/Clean-Gallery/issues/31)): after *Move to trash* in the viewer, the next photo was shown but its duplicate-group strip only appeared after a swipe, because the viewer's group lookup was not redone when the list shrank. The group of the photo now shown is looked up again at once (and a strip left by the trashed photo no longer shows on a photo outside its group). After a Trash from the strip itself with nothing left to sort, the strip of the old group is kept for Undo (the landing photo's own group, if any, is hidden) until the next change of the photo shown; a next photo to sort that the viewer does not list no longer blocks the lookup.
- **The Trash viewer follows the item, not the position**: when an item before the one shown left the trash (the daily purge on return to the app, a sync dropping an item deleted by another app), the viewer kept its position and silently skipped to the next item. It now stays on the item shown; after Restore or Delete for good it still moves to the next one.
- **Deleting for good now cleans the saved slideshows**: `MediaActions.deleteForever` forgot the trash, albums and manual groups but not the slideshows, so a slideshow kept rows for items deleted for good. Every delete for good (viewer, Trash screen, purge at launch) now removes them, as the slideshow documentation already said.
- **Undo snackbar over the viewer's action bar** ([issue #23](https://github.com/Bichoumac/Clean-Gallery/issues/23)): after *Move to trash* in the viewer, the *Moved to trash · Undo* snackbar hid the trash button, so several photos could not be trashed in a row. The group strip and the action bar are now the viewer's bottom bar, and the snackbar floats above them.

## [1.1.0] — 2026-11-11

Second release: issue #19, sharper thumbnails and more colors in the editor.

### Added

- **Any color in the editor**: 16 swatches for the pen, the text and its background, and a precise picker (shade square, hue bar, hex code).
- **Period analyzed** for duplicates ([issue #19](https://github.com/Bichoumac/Clean-Gallery/issues/19)): in Settings → Analysis, a first and a last day, each optional, limit duplicates and similar photos to the items taken in that period, everywhere in the app. The duplicates screen shows the period in a chip that resets it.

### Changed

- **Similar photos: wider tolerance** ([issue #19](https://github.com/Bichoumac/Clean-Gallery/issues/19), [ADR 0034](docs/decisions/0034-wider-similarity-tolerance.md)): High now groups the same scene reframed or with a moved subject, taken up to 10 minutes apart (loose distance 18, strict 10); Medium accepts 14 within a minute, Low 10 within 10 s. The advanced mode goes up to 24 and 30 minutes.
- Settings call the presets a **tolerance threshold**, with a description of the one picked.

### Fixed

- **Sliders stuck at zero** (issue #19): in the editor, a slider at zero only moved a step, then had to be tapped first; its theme changed once the value left zero, which rebuilt the slider and ended the drag.
- **Sliders lagging on a fast drag** (issue #19): Material sliders with steps ease their thumb towards each value. Every slider is now `SteadySlider`, continuous, rounding its values itself.
- Screen readers can pick the editor's color swatches again: their tap was hidden with the rest of their semantics.
- **Blurry thumbnails**: thumbnails asked for a fixed size (256 pixels at four columns, 512 on memory cards, 768 on album covers) and MediaStore's cache stops at 512 on Samsung phones. They now ask for the size they are shown at. The cached thumbnail shows at once, and when it is too small, the photo decoded from its file fades in over it, in a lane of its own so the grid never waits for it.

## [1.0.0] — 2026-11-09 — First public release

The first public release, on GitHub releases and IzzyOnDroid ([docs/release.md](docs/release.md)), with M12 and everything since M9. M10 People is postponed ([ADR 0029](docs/decisions/0029-face-model.md)). The app becomes open source, without ads ([ADR 0032](docs/decisions/0032-open-source-without-ads.md)).

### Added

- **About** ([about.md](docs/features/about.md)), from a new last section of Settings that also links the privacy policy: version, promise, source code, issues, license, the licenses of the libraries and bundled fonts, OpenStreetMap credit. `PlatformBridge` gains `openLink` and `appVersion`.
- **Release signing** from a key kept out of the repository ([ADR 0033](docs/decisions/0033-release-signing.md)) and [docs/release.md](docs/release.md): versions, key, checklist, GitHub releases, F-Droid, Play Console forms. Store texts in English and French in `fastlane/metadata/android/`.
- **Accessibility test** of the main screens in both themes (tap targets, labels, contrast).
- `LICENSE`: the app is free software under the GNU GPL v3.
- [PRIVACY.md](PRIVACY.md): the privacy policy in French and English, without ads or purchase.
- **Video gestures** ([viewer.md](docs/features/viewer.md)): slide on the left for brightness, on the right for volume, in the top band for speed (0.25× to 2×); double tap on the right or left to jump 10 s forward or back. `PlatformBridge` gains window brightness and media volume.
- **Page transitions** ([docs/design.md](docs/design.md#motion), [ADR 0031](docs/decisions/0031-page-transitions.md)): tabs slide like a carousel; pages slide in over the previous one, which recedes and darkens; a page opened from a tile grows out of it and shrinks back into it; Android's back gesture moves the page with the finger. All instant under reduced motion.
- **Éclat Soleil identity** ([docs/design.md](docs/design.md), [ADR 0028](docs/decisions/0028-warm-eclat-identity.md)): golden citron accent `#E8E24C` on warm surfaces, neutral photo grids, Bricolage Grotesque titles over Manrope (bundled, nothing downloaded).
- **Logo and icons**: adaptive launcher icon with a themed layer, rosace in the status bar, launch screen in the surface of the system theme.
- **Rosace everywhere there are no photos**: onboarding poster appearing petal by petal, empty states, a gauge on the Stats card (screen readers hear a sentence), a petal on the *Best* pill, the reward at the end of a sort.
- **Mosaics** on the Stats and Albums tabs. Every category and action stays.
- **Pull a photo down** at 1× zoom to return to the grid.
- Motion tokens; every animation becomes instant when the system asks for reduced motion.

### Changed

- Version 1.0.0; `pubspec.yaml` describes the app.
- Onboarding no longer says the app works entirely offline (the map loads its tiles); it says the photos are sorted and cleaned on the phone.

- Translucent floating bars with a thin line; white play button and slider over videos; round glass buttons in the slideshow player.
- Sort session: the card fills the screen, floating buttons, stamps *Keep* and *Trash* in sentence case; always dark.
- The slideshow end screen shows the first photo fading into the surface.
- **Albums → Slideshows** is now a page opened by a tile of the mosaic, no longer a section of the tab.
- Empty trash: *Nothing to throw away*, with the retention set in Settings.
- Feature documents say "accent" instead of naming a color.
- Grid to viewer: the cropped thumbnail now flies to the photo's own frame in the middle of the screen, instead of a full-screen box, so the picture no longer jumps when it opens.
- **Theme change**: the new theme is revealed by a circle growing from the finger, instead of a blend that stuttered.

### Removed

- **Ads and the *Remove ads* purchase**, built in M11 and never released: the Albums banner, the Stats card, the ad before a manual slideshow, Google's consent form, the purchase, its offer and the *Ads* section of Settings. The `google_mobile_ads` and `in_app_purchase` packages and the AdMob application ID are gone; a test keeps any ads, purchase or tracking package out.

### Fixed

- Screen readers: thumbnails can be selected with their long press (the grid's sliding long press was an unlabelled node over the whole grid); the photo and video of the viewer have a label and a tap hint.

- **Viewer controls stuttering as they hid**: hiding them also hides the system bars, which Android removes in steps; the controls, laid out above the bars, moved down with them, stopping and starting. The viewer keeps the bars' room while they are hidden.
- **Video speed slide did nothing on the phone**: the page swipe, which uses the device's smaller slop, always took the slide first. The speed band now uses half that slop. A single tap on a video also toggles the controls at once instead of waiting 300 ms for a possible double tap.
- **Photo landing high from the search**: with the search's keyboard open, the viewer was laid out above it, so the photo flew to the top then jumped down. The viewer ignores the keyboard, and opening a photo closes it.
- **Hitch as a photo opened**: the previews of the neighboring photos, the library's duplicate groups and the viewer's theme were all loaded during the photo's flight. The neighbors now wait for the end of the flight, and the groups and theme are kept.
- **Video slider under the viewer's buttons**: with a system navigation bar, the progress bar slid under the action bar (share, details…) and was hard to drag. It now sits 16 dp above it.
- **Pages opened without any transition**: go_router did not recognize the app as a Material app and gave every route a page without transition. Routes now ask for a Material page themselves.
- CI no longer uploads the debug APK and release bundle as artifacts: they filled the GitHub artifact storage quota. Both are still built.
- Filled buttons used the system font instead of Manrope.
- **Thumbnails missing in runs**, after a fast scroll: a request dropped by the native loader stayed in Flutter's image cache as a failure until the app restarted. Failures are no longer kept, and cells on screen ask again.
- Map: the duplicate scan no longer competes with the markers' thumbnails, and a thumbnail that fails is asked for again.

## [M9] — 2026-11-04 — Slideshows and memories

### Added

- **Slideshows** from every album page (folders, All media, Favorites, user albums, search results, map areas), a selection (More → *Slideshow*) or a period (Albums → Slideshows → *Slideshow*): options sheet remembered for the next time (3 / 5 / 8 s per photo, crossfade or slow zoom, by date or shuffled, muted videos of 10 s at most, skipping duplicates and blurry photos, music); full-screen player with the screen kept on, controls on a tap, replay at the end ([docs/features/slideshow.md](docs/features/slideshow.md)).
- **Custom slideshow**: Albums → Slideshows → *Slideshow* picks an album (all media, Favorites, a user album or a folder) and a period.
- **Music**: a track from the phone through the system file picker, without any audio permission; it loops, pauses with the slideshow and fades out.
- **Saved slideshows** (*Save*, in the player or at its end): listed in Albums → Slideshows, played again with their own order and options, renamed, deleted with Undo. No video file is written ([ADR 0026](docs/decisions/0026-saved-slideshows-without-video.md)).
- **Memories**: "On this day" and "This week, N years ago", from the camera's good photos, as cards at the top of the Camera tab (play, ✕ with Undo) and a *Memories* list ([docs/features/memories.md](docs/features/memories.md)).
- **Rituals**: recurring slideshows (the week's photos, the month's photos, a saved slideshow, an album), every week or month at a set time, with a notification; Settings → *Slideshows and memories* (memories off / weekly / monthly, memories notification with its day and time, rituals, slideshow defaults). Nothing runs in the background: the app plans the notifications, Android only shows them and sets them again after a reboot ([ADR 0027](docs/decisions/0027-notifications-without-background-work.md)).
- Permissions `POST_NOTIFICATIONS` (asked when a notification is turned on) and `RECEIVE_BOOT_COMPLETED`.
- Database schema version 7: `slideshows`, `slideshow_items`, `memories`, `rituals`.
- `MusicPlayer` and `ReminderService` platform interfaces; channel methods for music, the file picker, keeping the screen on and notifications ([docs/platform-android.md](docs/platform-android.md)).

## [M8] — 2026-11-01 — User albums

### Added

- **User albums** (*My albums* in the Albums tab): create, add a selection or the photo of the viewer to a new or existing album, remove from the album with Undo, use as cover, rename, delete with Undo. An album is only a list in the database: no file is moved, copied or deleted, and an item can be in several albums ([docs/features/user-albums.md](docs/features/user-albums.md), [ADR 0025](docs/decisions/0025-user-albums-in-the-database.md)).
- Database schema version 6: `user_albums`, `user_album_items`.
- Specification of M9 (slideshows, saved slideshows, memories, rituals) and M10 (People, on-device face recognition with merging), with the product owner's decisions ([docs/progress.md](docs/progress.md#new-features--decisions-2026-11-01)).

### Changed

- The selection bar keeps three buttons (share, favorite, trash) and puts the other actions in a **More** menu: add to album, select all, and a page's own actions. *Select all* is always offered there.
- Milestones renumbered: monetization is now M11, polish M12.

### Fixed

- Snackbars with a button (Undo, Open) close by themselves after a few seconds instead of staying until closed and covering the selection bar (Flutter keeps them by default; product owner, 2026-11-01).

## [M7] — 2026-10-30 — Search, and the M6 filters

The map, planned in M7, came with M6.

### Added

- **Search**, from a magnifier in the Camera, Videos, Albums and album page titles, inside that timeline: part of the file name, Photos / Videos / Screenshots, Dates, Favorites, a folder, an area picked on the map, combined; results as a timeline with its own sort and date range ([docs/features/search.md](docs/features/search.md)).
- Map: a picking mode (*Choose an area*, *Search this area*) for the search.
- `MediaSelection.favoritesOnly` and `nameContains`; search results save their sort apart from their tab.
- The period choices of the sort sheet are a shared widget, `DateRangeChips`.
- Editor (rest of M6, merged as PR #8): **Filters** (second tool): None, B&W, Sepia, Vintage, Warm, Cool, Vivid, Fade, Dramatic, Noir, Soft, shown as thumbnails of the cropped photo, with a **Strength** slider; applied before the adjustments ([docs/features/editor.md](docs/features/editor.md), [ADR 0023](docs/decisions/0023-editor-color-matrix-preview.md)).

## [M6] — 2026-10-29 — Advanced viewer, editing, map

Filters, planned in M6, are not included; the map and its mini map come from M7.

### Added

- Editor: **Straighten** (-45° to 45°), **Vignette**, **Enhance** (auto levels from the histogram, no machine learning, written into the sliders), **Before/After** (hold), **Blur** and **Pixels** brushes, **Texts** (four fonts, bold, size, color, background box; drag to move, double-tap to edit) ([docs/features/editor.md](docs/features/editor.md)).
- **Document scanner** from a photo: page corners found by Otsu's threshold (adjustable), perspective flattened, Color / Gray / Black & white, saved as a new photo ([docs/features/scan.md](docs/features/scan.md), [ADR 0024](docs/decisions/0024-document-scanner.md)).
- **Photo editor** (part 2 of M6), from the viewer's Edit button: crop with corner handles and shapes (free, original, 1:1, 4:3, 3:4, 16:9, 9:16), rotate, flip, brightness, contrast, saturation, exposure and warmth, and a **pencil** (six colors, three widths, Undo), previewed live on a canvas with one color matrix; Reset; closing with changes asks first ([docs/features/editor.md](docs/features/editor.md), [ADR 0023](docs/decisions/0023-editor-color-matrix-preview.md)).
- **Saving an edited photo**: *Save as a copy* or *Replace the original* (moved to the app trash); native method `saveEditedPhoto` writes a JPEG next to the original with its date and EXIF tags.
- **Sort by number of duplicates**, wherever it applies: the duplicates screen (groups with the most items first), every timeline's sort sheet (items of the largest groups first, each group together) and the Albums folders (folders holding the most duplicates first, with their count).
- Viewer: a **group strip** for photos of a duplicate group: the group's thumbnails at the bottom, scrolling sideways, the best one marked; **Trash** and **Keep** buttons sort the group photo by photo, with Undo ([docs/features/viewer.md](docs/features/viewer.md#group-strip)).
- **Map** (brought forward from M7): Albums → Map shows located photos and videos on OpenStreetMap tiles, grouped into clusters with the newest item's thumbnail and a count; a cluster opens the grid of its area, a single item the viewer; a card asks for the location permission when missing ([docs/features/map.md](docs/features/map.md), [ADR 0022](docs/decisions/0022-map-tiles-and-grid-clusters.md)).
- Info panel: a **mini map** below the coordinates, opening the map there.
- Locations read from file headers in the background (native method `locations`), once per file; database schema version 5: `assets.location_read`.
- Dependencies `flutter_map` and `latlong2`.
- **Stacks** in the timelines: consecutive items of one duplicate group (copies, burst, similar photos) taken the same day show as one thumbnail with a count badge, the best pick on top; a tap unfolds the stack in place, a button folds it again; selecting a folded stack selects all its items. Not in cleanup lists nor in name, size or duration order ([docs/features/library.md](docs/features/library.md#stacks)).
- Viewer: an **info panel** (Details button), sliding up over a blurred, translucent background: date and where it comes from, name, path, resolution, size, duration, camera, lens, ISO, aperture, shutter speed, focal length and location ([docs/features/viewer.md](docs/features/viewer.md#info-panel)).
- Native method `mediaMetadata`: EXIF of a photo, location of a video.
- Info panel: the location opens the map app; a button copies the coordinates.
- Database schema version 4: `assets.contrast`.
- Info panel: the photo's quality measures (sharpness, relative sharpness, brightness, contrast) and whether it is offered as blurry or too dark.

### Fixed

- Editor: blur and pixelate covered the whole photo on the phone instead of the area under the finger (a blend-mode mask that Impeller did not apply; now a clip).

- Opening the duplicates screen or the viewer from an album page could fail in debug builds ("multiple heroes share the same tag"): the hidden tabs' thumbnails had heroes too. Hidden tabs now turn their heroes off.
- The sort and filter sheet scrolls when its content does not fit.

### Changed

- Viewer: the actions (share, favorite, edit, details, trash) moved to a bar at the bottom; the top bar keeps back, date and name. Video controls and the group strip sit above it.
- Editor: the preview is painted on a canvas instead of stacked widgets; sliders follow the finger without delay.
- Saving an edit: the photo is rendered at full size in Flutter by the preview's own paint function; the native `saveEditedPhoto` now takes RGBA pixels and only encodes, inserts and copies EXIF ([ADR 0023](docs/decisions/0023-editor-color-matrix-preview.md)).
- Info panel: a more transparent background (40 % black, lighter blur); pulling it down from the top of its content closes it.
- The release app declares `INTERNET`, for map tiles. Only tile coordinates are requested; no media or metadata is sent.
- **Blurry photos**: hazy photos (mist, fog, night) in focus are no longer listed; a photo is blurry when its sharpness is low for its contrast too ([ADR 0021](docs/decisions/0021-hazy-photos-are-not-blurry.md)). Analysis version 3: only photos below the blur threshold are analysed again.

## [M5] — 2026-10-27 — Cleanup

### Added

- Cleanup lists, from the Stats tab: **Old screenshots** (older than 30 days by default) and **Large videos** (from 100 MB, largest first), with their rule and total, Select all and move to trash ([docs/features/cleanup.md](docs/features/cleanup.md)).
- Screenshots recognized while indexing: Screenshots folder, file name, or PNG at the display's size (index rules version 3).
- Settings → Cleanup: screenshot age and large video size.
- **Select all** in the selection bar of every grid.
- Stats: old screenshots and large videos count in the space that could be freed.
- **Blurry photos** cleanup list and Stats row: photos out of focus or very dark, measured with the perceptual hashes in one pass over 256-pixel thumbnails ([ADR 0020](docs/decisions/0020-blur-and-brightness-with-the-hashes.md)).
- Database schema version 3: `assets.brightness`.
- **Sort mode (swipe)** from the Stats tab: all photos, blurry photos, old screenshots, a month or a folder, oldest first; left to trash, right to keep, a heart to keep as a favorite; Undo always visible and multi-level; resumable sessions (`swipe_history`) with progress and an end summary ([docs/features/swipe.md](docs/features/swipe.md)).
- Duplicates screen: a **Blurry** label under blurry members.

### Changed

- The analysis reads 256-pixel thumbnails instead of 128 and measures sharpness and brightness (analysis version 2): every photo is analysed again once after the update.
- Best pick: the sharper of two photos of the same resolution is kept (bursts, close shots).

## [M4 follow-ups] — 2026-10-27

### Fixed

- Similar photos never showed on the Galaxy A54: the groups were only built once every photo was read, and one failing native call could stop the scan before that. Groups are now rebuilt every 1,000 photos, a photo or batch whose thumbnail fails is skipped instead of stopping the scan, and native worker calls always reply (`failed` error) instead of possibly leaving Dart waiting.

- Viewer: a photo turns sharp sooner after opening. The preview is decoded at the photo's fitted size on screen instead of the screen's longest side (about four times fewer pixels for a landscape photo), and the neighbours' previews wait for the shown photo's. The analysis pauses while the viewer is open, so its thumbnails do not delay the photo; it now reads 16 photos per batch (about a second) instead of 40 so the pause takes effect quickly.
- Viewer: photos stayed blurry until zoomed in. MediaStore's thumbnail cache, which the preview came from, stops at 512 px on the Galaxy A54 (asked for 1080 × 1440, it returned 384 × 512). The preview is now decoded from the photo file at the screen's size (native `thumbnail` call with `fromFile`), sharp in 0.3 to 0.7 s; grid thumbnails still come from the cache.
- Viewer: pinching often did not zoom, since a first finger sliding a little before the second landed was taken as a page swipe. The zoom now claims the gesture as soon as a second finger touches the screen.

### Added

- Duplicates screen: choice chips **All**, **Identical copies**, **Bursts**, **Similar photos**, with their number of groups; one titled section per kind under All. The per-group *Identical copies* / *Burst* label is gone.
- Progress of the analysis, "Analyzing: N of M items", on the duplicates screen (also a filled progress bar), the Stats tab and Settings → Analyze the library again.

### Changed

- CI: the build job frees disk space first (removes preinstalled toolchains it does not use); the runner ran out of space building the release app bundle.
- Stats: the *Certain duplicates* row is split into **Identical copies** and **Bursts**; each row opens the duplicates screen on its chip.
- Thumbnails for perceptual hashes are rendered by four native threads instead of one (about 860 photos a minute on the Galaxy A54).

## [M4] — 2026-10-27 — Engine level 2

### Added

- Perceptual hashes (dHash, pHash) of every photo, from a 128-pixel grayscale thumbnail of MediaStore's cache, computed in a Dart isolate; incremental, saved every 40 photos, reset when the file changes ([ADR 0018](docs/decisions/0018-perceptual-hashes-from-thumbnails.md)).
- Native channel method `grayThumbnails`, on the hashing thread.
- Similar photos: strict rule (distance and aspect ratio) and loose rule (distance within a time window), union-find groups, confidence score, certain duplicates kept apart; strict pairs found by multi-index hashing ([ADR 0019](docs/decisions/0019-similar-photo-search.md), [docs/analysis-engine.md](docs/analysis-engine.md#similar-photos)).
- Duplicates screen: **Similar photos** section, **Not duplicates** button (pairs stored in `ignored_pairs`, never grouped again).
- Settings → Analysis: similar photos sensitivity (Low / Medium / High) and an advanced mode with the strict and loose distances and the time window; changes regroup without reading thumbnails.
- Stats tab: storage dashboard with used space, space that cleaning could free, and certain duplicates, similar photos and trash by count and size, each opening its tool ([docs/features/stats.md](docs/features/stats.md)).
- `docs/features/stats.md`, ADRs 0018 and 0019.
- Tests: synthetic photo set generated in memory (dev dependency `image`), perceptual hashes and false positive regression, multi-index search against brute force, rules and groups, similar scan, Not duplicates, sensitivity settings, dashboard (194 tests).

### Changed

- The Duplicates tile reads "N items to review" instead of "N extra copies", since similar photos are not copies; an item in two groups is counted once there and in *Clean all groups*.
- *Analyze the library again* also recomputes perceptual hashes; pairs marked Not duplicates are kept.
- `assets.d_hash` and `p_hash` are declared as `integer()` (a Dart `int`) instead of `int64()` (`BigInt`); same SQLite type, no migration.
- The group buttons of the duplicates screen stack when they do not fit (large text).

## [M3] — 2026-10-26 — Engine level 1

### Added

- Persistent media index: lists read the `assets` table and show at once at launch; a sync at launch, on return to the foreground and on pull-to-refresh applies only new, changed and deleted items, compared by MediaStore `GENERATION_MODIFIED` ([ADR 0015](docs/decisions/0015-persistent-media-index.md)).
- Native channel methods `mediaSnapshot` and `mediaDetails` ([MediaIndex.kt](android/app/src/main/kotlin/com/bichoumac/clean_gallery/MediaIndex.kt)).
- Schema version 2: `assets.bucket_id`, `taken_at`, `media_revision`, indexes on `taken_at` and `bucket_id`; setting `media_index_version`.
- Capture dates resolved during the index sync: photo metadata (MediaStore `DATE_TAKEN`), then a date in the file name (camera, screenshots, WhatsApp, Signal…), then the file date ([docs/analysis-engine.md](docs/analysis-engine.md), [ADR 0016](docs/decisions/0016-capture-dates-at-index-time.md)).
- Setting **Corrected dates** (on by default): timelines sort, group and filter by the resolved capture date, or by Android's date when off.
- `docs/analysis-engine.md`.
- Exact duplicates: items sharing their size are hashed natively (SHA-256, incremental, resumable, on a thread of its own) after each index sync; identical hashes form groups with a suggested item to keep (favorite, resolution, size, oldest) ([ADR 0017](docs/decisions/0017-exact-duplicates-sha256.md)).
- Duplicates tile at the top of every grid, filtered by that grid's folder; duplicates screen with Best badge, each copy's full path, pre-selected extra copies, per-group trash and "Clean all groups" with a summary ([docs/features/duplicates.md](docs/features/duplicates.md)).
- Bursts: Samsung and Google camera burst names give a burst id at index time; shots of one burst form a **Burst** group under Certain duplicates ([docs/analysis-engine.md](docs/analysis-engine.md#bursts)).
- Native channel method `contentHashes`.
- Settings → Analysis → **Analyze the library again**: forgets every analysis result and works it out again.
- Tests: index sync and queries, migration 1 → 2, reload in place, pull-to-refresh, file name dates, corrected dates setting, best pick, exact duplicates and their screen, bursts, analyze again (155 tests).

### Changed

- The index rules version (setting `index_rules`, was `capture_date_rules`) now covers capture dates and burst ids; the first sync after the update applies them to every item.
- Timelines, album pages, the Albums tab, counts and covers are queried in SQLite instead of MediaStore; sorting and filtering keep the same rules.
- Lists reload in place when the index changes, keeping the scroll position; an empty list shows a skeleton until the first index is complete.
- Favorites changed in the app are written to the index at once.
- Items deleted from the trash by another app are removed from it at the next sync.

### Removed

- Native `albumSummaries` and `mediaSizes`; `photo_manager` is no longer used for listing (still for full images and video URIs).

## [M2] — 2026-10-25 — Actions

### Added

- App trash: every delete goes through it with *Undo*; Trash page under Albums with days left, restore, delete for good, empty trash; expired items offered once a day at launch or resume, silently deleted with Media management ([docs/features/trash.md](docs/features/trash.md), [ADR 0013](docs/decisions/0013-trash-purge-without-background-job.md)).
- Trashed items hidden from every list, count and cover, directly in the MediaStore queries.
- System favorites (`createFavoriteRequest`) from the viewer and selections ([docs/features/favorites.md](docs/features/favorites.md)).
- Sharing through native intents with MediaStore URIs; GPS removed from photo copies by default (ExifInterface, or JPEG re-encode for HEIC) ([docs/features/sharing.md](docs/features/sharing.md), [ADR 0014](docs/decisions/0014-native-sharing.md)).
- Multi-select: long press, drag-to-select with auto-scroll, selection bar replacing the navigation bar.
- Viewer actions: share, favorite, move to trash.
- Settings tab: theme, language, default columns, trash retention, location on share, permission statuses ([docs/features/settings.md](docs/features/settings.md)).
- Settings read before the first frame; sort of each timeline saved across launches.
- Native channel methods `setFavorite`, `deleteMedia`, `share`; `albumSummaries` skips trashed items.
- Android dependencies `androidx.exifinterface` 1.4.2 and `androidx.core` 1.19.1; `FileProvider` for shared copies.
- Tests: trash repository, settings, trash flows, selection, settings screen; `testApp` helper that closes Drift streams (101 tests).

### Changed

- The first tab is now **Camera**: only the photos of the device camera (`DCIM/Camera/`); every other item is in Albums → All media ([ADR 0008](docs/decisions/0008-navigation-and-visual-identity.md#amendment-m2-camera-instead-of-photos)).
- Trash, undo and favorites no longer reload lists: the trash and favorite changes are applied in memory (`visibleMediaListProvider`, `favoriteOverridesProvider`); hearts switch at once and switch back if the request is declined.
- Grid layout memoized; selection driven by a `ValueNotifier` so a tap rebuilds only visible cells; date formats cached.

### Fixed

- Videos without a MediaStore thumbnail now show their embedded cover or the frame at 10 % of their duration; a film icon if none can be read.
- Fast-scroll thumb now jumps under the finger at once (the grid's long press competes for the same pointer).

## [M1] — 2026-10-25 — Navigation

### Added

- Photos and Videos timelines with "Today", "Yesterday", date or month headers, loading the library by chunks of 1,000 ([docs/features/library.md](docs/features/library.md)).
- Edge-to-edge grid with pinch-to-zoom (2 to 6 columns), duration badges on videos and hearts on favorites.
- Albums tab: All media, Favorites (synced with MediaStore `IS_FAVORITE`), device folders; album pages.
- Access prompt, limited-access banner, empty, error and skeleton loading states; pull-to-refresh.
- Full-screen viewer: swipe, Hero transition, pinch and double-tap zoom, tap to hide controls ([docs/features/viewer.md](docs/features/viewer.md)).
- Video playback with own controls: play/pause/replay, seek, mute, rotate.
- `MediaSource` interface and `AndroidMediaSource` on `photo_manager` 3.12, with own thumbnail and full-image providers ([ADR 0009](docs/decisions/0009-media-access.md)).
- `video_player` 2.14 ([ADR 0011](docs/decisions/0011-video-playback.md)); own zoom gestures instead of `photo_view` ([ADR 0010](docs/decisions/0010-photo-zoom.md)), so one finger swipes between photos and two fingers zoom.
- Shared media layer in `lib/core/media/`.
- Sorting (date, name, size, duration, both directions) and date filter (presets and custom range) in every timeline, done by MediaStore ([ADR 0012](docs/decisions/0012-sort-and-date-filter.md)).
- Fast-scroll thumb with a bubble showing the month, size, duration or first letter.
- File sizes from MediaStore through the new `mediaSizes` channel method.
- Native thumbnail loader (`thumbnail` channel method): MediaStore's thumbnail cache, raw pixels, newest request first; used for grid thumbnails and viewer previews instead of `photo_manager`'s Glide pipeline.
- Video progress bar follows the finger and seeks on release; fixed it being drawn in the middle of the screen.
- Albums tab: folders, counts and covers from one native query (`albumSummaries`); folder paths cached for album pages.
- Viewer: screen-sized previews first, full resolution only when zooming in; neighbors precached.
- Grid: fixed-height rows (`SliverVariedExtentList`), one-screen prefetch, larger image cache.
- Tests: timeline grouping, chunked loading, library and viewer widget tests, pinch gesture, sorting and date filter, fast scroller, viewer gestures; shared `pumpTestApp` helper on a phone-sized screen (68 tests).

## [M0] — 2026-10-25 — Foundations

### Added

- Flutter 3.47.8 project for Android only, `minSdk 30`, `targetSdk 36`, `compileSdk 37`.
- Android toolchain AGP 9.4.1 and Gradle 9.6.0 (template: 9.1.0 and 9.3.1), required by `permission_handler` 13 ([ADR 0007](docs/decisions/0007-android-toolchain.md)).
- Gradle heap limited to 3 GB so builds fit on 8 GB machines.
- Manual device verification checklist in [docs/testing.md](docs/testing.md#manual-verification-on-a-device).
- Strict lints with `very_good_analysis`.
- Layered architecture: `analysis`, `domain`, `core`, `platform`, `features`.
- go_router navigation with an onboarding redirect.
- Drift database, schema version 1, with all tables from the specification and a migration strategy.
- Kotlin MethodChannel `clean_gallery/platform`: "Media management" status, settings shortcut, SDK version.
- Platform interfaces `PlatformBridge` and `PermissionService` with Android implementations.
- Onboarding: privacy promise, media access (including Android 14+ partial access), GPS metadata access, optional "Media management".
- English and French localization.
- Build configuration: Google test ad IDs in debug; production IDs from `--dart-define` and the `admobAppId` Gradle property.
- Stats tab layout: reclaimable space and the four cleanup categories (values arrive in M5).
- Tests: database, settings, onboarding, navigation (with a 48 dp touch target check), architecture rules.
- GitHub Actions CI: formatting, analysis, tests, APK and AAB builds, Markdown lint and link check.
- Documentation skeleton and ADRs 0001 to 0008.

### Changed

- After the first phone test: five icon-only tabs (Photos, Videos, Albums, Stats, Settings) in a small floating bar, replacing Photos · Folders · Clean ([ADR 0008](docs/decisions/0008-navigation-and-visual-identity.md)).
- Own visual identity: ink/paper palette with a lime accent, bundled Manrope typeface, no shadows, replacing Material You colors ([docs/design.md](docs/design.md)).
- Ad placements moved to the Albums tab (banner) and the Stats tab (native card).

### Removed

- `dynamic_color`.
