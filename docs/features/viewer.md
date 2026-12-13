# Viewer

Full-screen photo and video viewer, opened from any grid.

Last updated: 2026-12-13 — Issue #31

## Purpose

Show one item at a time, full screen, with swiping between the items of the grid it was opened from. Photos zoom by pinching or double-tapping; videos play with Clean Gallery's own controls.

## User flows

1. Tap a thumbnail: the image flies from the grid to full screen (Hero transition).
2. Swipe left or right to move between items, in the grid's order, including its sort and date filter.
3. Pinch, or double-tap, to zoom a photo; double-tap again to fit. Swiping is disabled while zoomed.
4. Tap once to hide or show the controls and the system bars. The controls fade in place: they keep the room of the system bars while those are hidden, so they do not move as the bars leave. This is the clean mode: on a photo of a duplicate group, the group strip's thumbnails stay on screen (see [Group strip](#group-strip)); Keep, Trash, Undo and Remove from group stay hidden.
5. Videos start playing when they become the current page and pause when swiped away. Controls: play/pause/replay, progress bar with seeking, mute, rotate. The progress bar follows the finger and the video seeks when it is lifted. It sits 16 dp above the action bar, itself above the system navigation bar: the viewer gives the controls the height of both, because `viewPadding.bottom` is zero in the body of its Scaffold.
6. **Video gestures** (product owner, 2026-11-08, [video_gestures.dart](../../lib/features/viewer/video_gestures.dart)), each showing its value in a pill while it lasts:
   - sliding up or down on the left half sets the brightness of the app's window only; it goes back to the system's when the video is left;
   - sliding up or down on the right half sets the device's media volume, without the system's volume panel;
   - a double tap on the right half jumps 10 s forward, on the left half 10 s back; each further tap in a row on the same side adds 10 s (+20 s, +30 s…);
   - sliding left or right in the top quarter of the video sets the speed, from 0.25× to 2× in steps of 0.25 every 40 dp. There a horizontal slide does not move to the next item; lower down it does;
   - a single tap shows or hides the controls at once (product owner: no delay). A second tap within 300 ms makes a double tap, which jumps and puts the controls back as they were.
7. The top bar shows the back button, date and file name, and for photos **Scan a document** ([scan.md](scan.md)); after saving, the viewer shows the page. The **actions** are at the bottom, within reach of the thumb (product owner, 2026-10-28): **share**, **favorite**, **edit** (photos only, the [editor](editor.md); after saving, the viewer shows the new photo), **add to album** ([user-albums.md](user-albums.md)), **details** (the [info panel](#info-panel)), **move to trash** (with *Undo*); after trashing, the next item is shown, and the viewer closes when nothing is left. The group strip (when it shows) and the action bar are the Scaffold's bottom bar, so the *Moved to trash · Undo* snackbar floats above them, with the usual 10 dp gap, whether or not the strip is there: the trash button stays free, several photos can be trashed in a row, and *Undo* still restores the last one. The bar keeps its place while the controls are hidden, and so does the snackbar. Known limit: in landscape on a short screen, the snackbar can cover the top bar while a group strip shows.
8. Back returns to the grid.
9. **A photo in a duplicate group** (identical copies, burst or similar photos): the [group strip](#group-strip) at the bottom, whose thumbnails stay when the controls are hidden (clean mode).
10. **A trashed item opened from the Trash**: the viewer browses the trash only, with the action bar of [Opened from the Trash](#opened-from-the-trash).

## Opened from the Trash

Asked by the product owner for issue #26: the Trash behaves like a regular album ([trash.md](trash.md#user-flows)).

- **Opened** by a tap on a trashed item in Albums → Trash. It opens full screen with swipe, zoom and the details panel, like any other item.
- **Browses trashed items only**: swiping moves through the trash items, never through the library. Items that are not trashed are not shown.
- **Action bar**: **Restore** and **Delete for good** replace share, edit and move to trash. Delete for good asks for the usual confirmation and has no *Undo*. Favorite, add to album and details stay. The scan button of the top bar is hidden.
- **Browsing**: `ViewerArgs.trash` makes the viewer read `trashItemsProvider` (most recently trashed first, the order of the Trash screen) instead of `visibleMediaListProvider`, which hides trashed items. The list is live, so an item that leaves the trash leaves the viewer. The viewer follows the **item shown, not its position**: it remembers its id (`_shownId`) and, after each change of the list, goes back to that item. When an item before it leaves (the daily purge on return to the app, a sync that drops an item deleted by another app), the viewer stays on the same item instead of skipping to the next one. When the item shown itself leaves (Restore, Delete for good), the same position, clamped, shows the next item.
- **Restore** brings the item back to the library, with a *Restored* snackbar. The item leaves the browsing list, so the viewer shows the next trashed item (the previous one when it was the last) and closes when the trash is empty. The simplest correct behaviour: no frozen copy of the list, no extra state.
- **Delete for good** asks the usual confirmation (*Delete 1 item for good?*), then follows the existing purge path (`MediaActions.deleteForever`: system prompt, forget in the trash, albums, groups and saved slideshows). Same move to the next item, or close. No *Undo*; if the system prompt is declined, the item stays and a snackbar says nothing was deleted.
- **Days left**: the number of days before the item is deleted for good is shown in the [info panel](#info-panel), not in the action bar.
- Not changed by this section: the controls, clean mode and the swipe rules above apply as usual; the group strip and the *Undo* snackbar of a move to the trash do not apply, since nothing is moved to the trash here.

## Group strip

Asked by the product owner on 2026-10-28: sort a group of duplicates without leaving the photo.

- When the photo shown is in a duplicate group, above the action bar, the bottom of the screen shows *N duplicates · tap to compare* and the group's thumbnails in a row that scrolls sideways, the suggested one first with an accent **Best** pill (the duplicates screen's best pick, see [duplicates.md](duplicates.md)), the photo shown in an accent frame.
- **Tap a thumbnail**: the viewer shows that photo. A copy outside the grid's list (e.g. a WhatsApp copy while browsing Camera) opens in a viewer of its own, in place of this one.
- **Trash** (outlined) moves the photo shown to the app trash and shows the next one of the group still to sort; **Keep** (accent) puts a check on it and shows the next one. Going round the group, then staying put once everything is sorted.
- Trashed photos stay in the strip, dimmed with a trash icon; tapping one restores it. **Undo** (left of the buttons) restores the last one. No snack bar: *Undo* is the strip's own button.
- The strip keeps the group as it was when the viewer reached it, so it stays while its photos go to the trash (a group of one is no longer a group). Swiping to a photo outside the group looks its group up again, and so does a change of the photo shown that is not a swipe (a move to the trash from the action bar, a purge or a sync that shrinks the list, issue #31): when the photo now shown is not in the strip, the strip is dropped, the lookup counter is bumped and the group of that photo is looked up at once, so its strip (or none) is right without a swipe; a move to a photo of the strip (Keep, Trash from the strip) keeps the strip and its marks; the kept and trashed marks are cleared then, once the lookup is made (they are not saved); a move inside the strip does not clear them.
- **Clean mode** (issue #25): tapping the photo hides the controls, but the strip's thumbnails stay on screen, so the user can switch between the group's photos almost full screen. In clean mode only the thumbnails remain: the *N duplicates · tap to compare* line, **Keep**, **Trash**, **Undo** and **Remove from group** fade out in place and take no tap or screen-reader focus until the controls come back. The strip keeps its height and its place above the action bar (the controls fade in place, so neither the photo, the snackbar nor the video controls move). Tapping a thumbnail switches to that photo, as above, and does not bring the controls back; the exception is a thumbnail whose photo is not in the viewer's list (a date filter, an album): the viewer is replaced and opens with the controls shown. A **trashed** (dimmed) thumbnail stays dimmed but a tap on it does nothing in clean mode: restoring is a control, and *Undo* is hidden there too. The gradients behind the strip and the action bar stay drawn, so the bottom band stays darkened in clean mode (the thumbnails stay on top), but they take no taps: a tap, a double tap or a swipe on the band reaches the photo (only the thumbnails, a row that scrolls sideways, take touches). Swiping still moves through the grid, not through the group. Videos show no strip, so clean mode hides all their controls as before.
- It hides with the other controls (tap the photo) apart from its thumbnails, and is not shown on videos, whose playback controls are at the bottom.
- An item in a certain group and a similar group shows its certain group (`groupsByItem`, as the stacks of the timelines); an item in a group built by hand shows that manual group first, as the user made it on purpose ([duplicates.md](duplicates.md#manual-groups)).
- **A manual group** is the exception to "the strip keeps the group as it was": it is reloaded from the database (`MediaIndexRepository.manualGroupMembers`) after a change of the manual groups (a photo removed from it, the Undo of that, another manual group changing: the viewer cannot start a split), and after a photo of the strip is restored from the trash; the strip then shows the Best of the database. A photo trashed from the strip does not reload it. Photos trashed from the strip stay in it, dimmed, with their Undo, but only in the group they were trashed from: the kept and trashed marks belong to that group (`_marksGroup`), so another manual group that holds the same photo shows no trashed photo and no Undo of the first. A group with fewer than two photos outside the trash keeps its strip while the photos trashed from it count: the strip needs two photos, trashed ones included. The reload asks the database for the group row and its members (`MediaIndexRepository.manualGroupMembers`): a deleted row is told apart from a group that exists with few photos outside the trash. With the row present, the strip shows the photos outside the trash plus the photos trashed from it in this visit that are still its members (two photos are enough, trashed ones included). With the row gone (a removal that left fewer than two photos outside the trash), or the row exists but fewer than two photos would show (the trashed photos of this visit included), the strip waits for the groups to be up to date, then looks the shown photo's group up again (never the deleted group), keeping the marks in case an Undo brings the group back; if that wait fails, no strip shows until the groups can be read again. Swiping to a photo outside the strip while the groups are being recomputed waits for the new groups, so a just-deleted group never shows. If the lookup lands on another manual group that holds the photo, a later Undo of the first group's removal does not bring its photos into this strip (current behaviour). A reload that finishes after the viewer moved to another photo is ignored: a counter is bumped at every group lookup and at the swipe out of the strip, and a reload that started before is dropped. If the groups cannot be read, the strip is empty rather than stale. Every change of the manual groups reloads the strip's group, not only changes of its own: the change stream carries no group id.
- **Remove from group** (a button left of *Trash*, only for a manual group, when the photo shown is in it): takes the photo out of the group without trashing it, with an *Undo* snackbar; see [duplicates.md](duplicates.md#manual-groups).

## Look

No accent over the media: a translucent white play button and a white slider. **Pulling a photo down at 1× zoom returns to the grid**: it shrinks and the black background fades; released past 25 % of the height or with a flick it flies back to its thumbnail, otherwise it springs back. A zoomed photo pans instead, and the info panel keeps its own pull. Videos do not have this gesture. [Mockup](../design-assets/mockups/screens/13-viewer-video.png).

## Screens and widgets

| Widget | File |
| --- | --- |
| `ViewerScreen` (pages, top bar, system UI) | [viewer_screen.dart](../../lib/features/viewer/viewer_screen.dart) |
| `ZoomableImage` (photo page) | [zoomable_image.dart](../../lib/features/viewer/zoomable_image.dart) |
| `VideoPage` and its controls | [video_page.dart](../../lib/features/viewer/video_page.dart) |
| `VideoGestures`: brightness, volume, seek, speed | [video_gestures.dart](../../lib/features/viewer/video_gestures.dart) |
| `InfoPanel`, `showInfoPanel` | [info_panel.dart](../../lib/features/viewer/info_panel.dart) |
| `GroupStrip` (duplicate group, Keep and Trash) | [group_strip.dart](../../lib/features/viewer/group_strip.dart) |

Route: `/viewer`, above the tabs, with `ViewerArgs(selection, initialIndex)` as `extra` ([app_router.dart](../../lib/core/router/app_router.dart)). Without arguments (e.g. restored after the process was killed), it redirects to Photos.

## State and data

- Items come from `mediaListProvider(selection)`, the same list as the grid, so nothing is loaded twice and indexes match.
- Photos: the grid thumbnail is shown instantly, then a **screen-sized preview** (`MediaSource.preview`, decoded from the photo file at that size by Android's `ImageDecoder`, as raw pixels) at the size the photo takes once fitted in the screen (`viewerPreviewSide`), at most 2,560 px and never larger than the photo. Until 2026-10-27 it was the screen's longest side whatever the photo's shape: about four times the pixels for a landscape photo on a portrait screen, and the product owner saw photos stay blurry a moment before turning sharp. The previews of the neighbouring photos are requested only once the shown photo's preview is ready, since the native loader serves the newest request first. While the viewer is open, the duplicate scan is paused (`DuplicateScan.pause`): MediaStore renders thumbnails almost one at a time, so the scan's would delay the photo being opened. The full-resolution image (`MediaSource.fullImage`, at most 4,096 px) is only loaded once the user zooms past 1.3×.
- Previews came from MediaStore's thumbnail cache until 2026-10-27, but on the Galaxy A54 that cache stops at 512 px: asked for 1080 × 1440, it returned 384 × 512 in about 30 ms, stretched and blurry until the user zoomed in (measured on the device). Decoding the file takes 0.3 to 0.7 s for a 12 MP photo and stays sharp; grid thumbnails still come from the cache, which is about ten times faster.
- Previews of the next, previous and second-next photos are precached when a page is shown, so swiping lands on a ready image.
- Videos: `MediaSource.videoUri` (a `content://` URI) played by `video_player` ([ADR 0011](../decisions/0011-video-playback.md)).
- Zoom: own gesture handling ([ADR 0010](../decisions/0010-photo-zoom.md)): one finger swipes between pages at fit scale and pans once zoomed; two fingers zoom. The zoom claims the gesture as soon as the second finger lands: otherwise a pinch whose first finger slid a little first went to the page view and did not zoom (seen on the device on 2026-10-27).
- The top bar is pinned to the top with its own height: an earlier full-screen overlay swallowed swipes and the video controls.
- **Screen readers**: the photo or video is one node labelled *Photo, date* or *Video, duration, date*, whose tap (hint *show or hide the controls*) toggles the controls; the video controls stay separate nodes. Before M12, the tap sat on an unlabelled node.

## Info panel

The brief: "a bottom sheet that slides up with a translucent blurred background over the photo. It shows the date (and its source), file name, path, size, resolution, camera, lens, ISO, aperture, shutter speed, focal length, and GPS location with a mini map."

- Opened with the **details** button (ⓘ) of the top bar; closed by pulling it down, tapping the photo above it, or Back. **Pulling down** works from anywhere on the panel once its content is scrolled to the top: the panel follows the finger, closes past 96 px or on a downward fling, and slides back otherwise (`_PullToDismiss`; the sheet's own drag never got the gesture, which the scroll view took; product owner, 2026-10-28).
- A modal bottom sheet over a `BackdropFilter` blur (σ 22) and 40 % black (σ 30 and 55 % until 2026-10-28, made more transparent at the product owner's request), at most 90 % of the screen high, scrolling when longer. Its content ends above the system navigation bar: the sheet is drawn edge to edge, and on the device the last rows were hidden under that bar at first (75 % high, no bottom inset; product owner, 2026-10-27).
- **Days left** (only for an item opened from the Trash, issue #26): the days left before the item is deleted for good, as on the Trash screen. Shown in the panel, not in the action bar.
- What the index already knows shows at once: date, name, path, resolution and megapixels, size, video duration. The rest is read when the panel opens (`mediaInfoProvider` in [media_info.dart](../../lib/features/viewer/media_info.dart)), with a small spinner until then:
  - **Date source**, from the media index (`MediaIndexRepository.dateSource`): *From the photo's metadata (EXIF)*, *From the file name*, or *File date* (also when corrected dates are turned off in Settings, since the date shown is then the system's);
  - **Camera metadata**, from the file's EXIF header (`MediaSource.metadata`, native `mediaMetadata`, [platform-android.md](../platform-android.md#native-channel-clean_galleryplatform)): camera (maker and model, the maker once), lens, then ISO, aperture (`f/1.8`), shutter speed (`1/125 s`) and focal length (`5.4 mm · 24 mm equivalent`) as small tiles;
  - **Location**, as latitude and longitude with five decimals: tapping it opens the user's map app on that point (a `geo:` intent, `PlatformBridge.openMap`; when no app handles it, the panel closes and a snack bar says so), and a copy button puts the coordinates on the clipboard. Videos only have a location.
- Missing values are left out. A photo with no camera data at all says *No camera information in this file.*; without the media location permission, the location row says to allow it in Settings (Android hides GPS tags from apps without it).
- **Quality** (photos): the last row shows the analysis engine's measures on the photo's 256-pixel grayscale thumbnail, read when the panel opens (`photoQualityProvider`): `S 42 · N 180 · B 35 · C 22` for sharpness, relative sharpness, brightness and contrast ([analysis-engine.md](../analysis-engine.md#blurry-and-dark-photos)), and under it whether the photo is offered as blurry or too dark. Asked by the product owner after the blur calibration, to check the thresholds on real photos.
- **Mini map** (M6, with the map brought forward): below the coordinates, a still OpenStreetMap map of the point with an accent dot; tapping it opens the app's map there ([map.md](map.md)). Its tiles need the network; without it the dot shows on a grey background.

## Edge cases and error handling

- **Unreadable file or video**: "This item can't be displayed." on that page; other pages still work.
- **Very large photos**: decode size is capped, so a 200 MP image never allocates hundreds of megabytes.
- **Rotation**: the rotate button forces landscape or portrait; leaving the viewer restores free rotation and the system bars.
- **List grows while open** (background chunks): the current index is kept; pages beyond appear as they load.
- The viewer is always dark, whatever the app theme.

## Tests

- [library_test.dart](../../test/features/library/library_test.dart): opening the viewer on the tapped item, showing its file name, closing with back.
- [viewer_test.dart](../../test/features/viewer/viewer_test.dart): swipe left and right (fling and slow drag), pinch then pan without changing page, double-tap back to fit, top bar height.
- [info_panel_test.dart](../../test/features/viewer/info_panel_test.dart): pulling the panel down closes it, a short slow pull does not, the panel with camera settings and location, the location reached at the end and opening a map, the notes for missing camera data and location permission, the quality row, value formats.
- [group_strip_test.dart](../../test/features/viewer/group_strip_test.dart): the strip of a grouped photo with its Best pill, none outside a group, a thumbnail showing its photo, Trash then Undo, Keep; in clean mode the thumbnails stay and are tappable while the action bar, Keep and Trash are out of reach, a thumbnail switches the photo and keeps clean mode, the tap toggles the controls, no strip outside a group; a tap, a swipe and a double tap in the band where the bar was reach the photo (also in landscape); the hidden rows and the bar leave the semantics tree and fade to 0 while the thumbnails stay at 1; a trashed thumbnail is not restored from clean mode; a group of three and a manual group switch photos (issue #25); after a trash from the action bar the strip of the next photo shows at once (a group of two, a group of three) and none shows on a photo outside any group (issue #31).
- [trash_viewer_test.dart](../../test/features/trash/trash_viewer_test.dart): the viewer opened from the Trash (issue #26): action bar (Restore, Delete for good, favorite, add to album, details; no share, edit or trash), swiping through trash items only, days left in the details panel, Restore and Delete for good with the next item, the previous one or closing, and an earlier item leaving the trash while the viewer is open (the viewer stays on the item shown, not its position).
- [video_controls_test.dart](../../test/features/viewer/video_controls_test.dart): progress bar at the bottom and play button centered, in portrait and landscape (the bar was in the middle of the screen because `Slider` takes all the height it is given), and 16 dp above the inset the viewer gives it (action bar and navigation bar), with nothing added.
- [viewer_video_test.dart](../../test/features/viewer/viewer_video_test.dart): in the viewer, with a fake player and a 48 dp navigation bar, the progress bar, mute and rotate buttons clear the action bar and can be tapped. A video that belongs to a group (checked in the test) shows no strip and no controls in clean mode (issue #25).
- [viewer_snackbar_test.dart](../../test/features/viewer/viewer_snackbar_test.dart): the *Undo* snackbar is 10 dp above the action bar with a 0, 24 and 48 dp navigation bar and keeps its place when the controls hide; it clears the group strip, which shows at once after the trash when the next photo is in a group; it is not raised on the grid after the viewer closes; a second photo can be trashed and *Undo* restores the last.
- Video playback, zoom gestures and Hero transitions are checked on a device ([testing.md](../testing.md#m1--to-verify-on-a-device)).

## Known limitations / future work

- Zoom is limited to 5× and to the 4,096 px decoded image.
