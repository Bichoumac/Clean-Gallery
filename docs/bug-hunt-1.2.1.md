# Bug hunt of 1.2.1

Every bug found by going through 1.2.0 screen by screen, and what 1.2.1 does about it: what the user saw, why, the fix, and how it was checked.

Last updated: 2026-12-22 — Release 1.2.1

## How the bugs were found

- **Reading** the code of every feature, looking for unhandled answers of Android, state kept by position, lists too long for SQLite, and work going on after a screen is closed.
- **On an emulator** (Android 16, in French; Android 11 for the access problem), with made-up photos: bright and dark, corrupt, tiny, WebP, GIF, in several folders.
- **A sweep of every screen** ([small_screens_test.dart](../test/features/small_screens_test.dart)) on a 360 × 640 dp phone, upright and on its side, with text at 1, 1.3 and 2 times, in French, with and without photos: Flutter reports what overflows.

**Checked by** says how each fix is known to work: *test* (an automated test covers it), *emulator* (seen working there), *review* (read and compiled, not reproduced on a device). The tests of [bug_hunt_1_2_1_test.dart](../test/regressions/bug_hunt_1_2_1_test.dart) were also run on the code of 1.2.0, where they fail.

## Asked by the product owner

| What was wrong | Fix | Checked by |
| --- | --- | --- |
| **The viewer's bottom bar was ugly**, above all in clean mode: two gradients on top of each other, a grey band left behind, *Best* pills cut under the thumbnails, an icon alone to remove a photo. | One gradient for the whole block, which fades with the controls. *Best* is a small petal on its thumbnail. **Remove** and **Ungroup** are written out. In clean mode only the thumbnails stay, at the very bottom. Titles stay readable over a bright photo. | test, emulator |
| **Grouping and ungrouping was hard**: *Compare* and *Add to a group* in a menu, *Ungroup* only for groups made by hand and only in the Duplicates screen. | **Group** and **Ungroup** buttons as soon as photos are selected; *Ungroup* and *Remove* in the viewer and on every card, for groups the app found too, with *Undo* ([ADR 0038](decisions/0038-ungroup-what-the-app-found.md)). | test, emulator |

## Access and files

| Symptom | Cause | Fix | Checked by |
| --- | --- | --- | --- |
| **On Android 11 and 12 the app showed no photo at all**: *Allow access* answered "Permission denied" without asking. | The app asked for the permissions of Android 13, which older versions do not know. | Below Android 13 it asks for the storage permission. | test, emulator (Android 11: broken in 1.2.0, works now) |
| After access was refused for good, *Allow access* did nothing. | Android no longer shows its question then. | The button opens the app's settings. | test |
| Access given in the settings was not noticed by the onboarding. | It was read once. | Read again on return to the app. | review |
| **Saving an edited or scanned photo failed** for a photo in `Download/` and other folders. | Android only lets apps add images under `DCIM/` and `Pictures/`. | The copy goes to `Pictures/` when the folder does not take it. | emulator |
| Sharing thousands of items could close the app. | The request was too large for Android, and that error was not handled. | A message says that sharing failed. | review |
| Opened from the recent apps, the app could play the slideshow of an old notification again. | Android hands over the notification a second time. | It is ignored then. | review |
| Marking thousands of items as favorites failed. | One request for all of them, more than Android takes. | Sent in several requests. | review |
| Lists failed with tens of thousands of items. | One SQLite variable per item, over its limit. | One variable for the whole list ([among.dart](../lib/core/database/among.dart)). | review; the database tests run through it |
| A very large photo could close the app. | Running out of memory was not handled. | Handled as an unreadable photo. | review |

## Viewer

| Symptom | Cause | Fix | Checked by |
| --- | --- | --- | --- |
| After trashing a zoomed photo, swiping was blocked. | The viewer still thought it was zoomed. | The zoom belongs to its photo. | test |
| When a new photo arrived, another photo took the place of the one shown. | The viewer remembered a position. | It follows the photo. | test |
| A second quick tap on *Undo* could restore twice. | No guard. | One restore at a time. | review |
| Leaving a video while it loaded kept it in memory. | The player was made after the screen was gone. | It is released. | review |
| After a video turned by hand, photos stayed sideways; after turning the phone, the zoom was off. | Neither was reset. | Both are. | review |
| The details panel could spin for ever; an exposure of 0.5 s read 1/2. | A failure looked like loading; every time was a fraction. | The panel stops loading; from 0.3 s, seconds with a decimal. | test for the panel |

## Trash, sorting and selection

| Symptom | Cause | Fix | Checked by |
| --- | --- | --- | --- |
| Quick swipes left lost some moves to Android's trash. | Android shows one question at a time and refuses the others. | They wait for their turn. | test |
| *Undo* in sort mode could take back the wrong card. | It undid the last row, not the card. | It undoes that card. | test |
| Photos deleted elsewhere stayed selected, in the grids and in the Trash. | The selection was not compared to the list. | They leave the selection. | test (grids) |
| A partial restore was announced as complete; the Trash gave the app's delay for Android's trash too. | One message for all cases. | Says how many came back; the delay shows for the app's trash only. | review |
| A folder's *Duplicates* tile said "0 items to review". | The best photo was elsewhere, with nothing to suggest. | "N groups to look at". | review |

## Slideshows, editor, scanner

| Symptom | Cause | Fix | Checked by |
| --- | --- | --- | --- |
| **The slideshow and its music went on after leaving the app.** | Nothing listened to the app leaving the screen. | Both pause. | test |
| An unreadable video could stop the slideshow; replaying could keep the old timer. | The next slide was only set by a video that played. | The next slide always comes; each run has its own timers. | review |
| Pausing while the music was loading did not hold; access to music no longer used was kept. | The player had no such state. | It does, and access is given back. | review |
| **The editor and the scanner loaded for ever** on an unreadable photo. | No error state. | "This photo can't be read." | test (editor) |
| A copy already saved was announced as failed. | A later step (refreshing, trashing the original) failed. | The copy is kept and shown. | review |
| Crossing the corners of the scanner gave a mangled page. | Any four points were taken. | It asks to place them again. | test for the rule |

## Dates, numbers and layout

| Symptom | Cause | Fix | Checked by |
| --- | --- | --- | --- |
| Filters by date could be a day off around the change to summer or winter time. | A day was taken as 24 hours. | Calendar days. | test, in the Paris time zone |
| Text overflowed in Duplicates (empty, on its side), the map's title, the share, save, dates and slideshow sheets, and the empty sort mode. | Fixed columns. | They scroll or wrap. | test |
| The *Best* pill touched the round button; the check mark was hard to see on a dimmed photo. | No room kept; a dark color. | Room kept; the bright accent. | emulator |
| **The chosen filter was white on yellow** in the light theme (Duplicates, sort, search, rituals, editor), nearly unreadable. | Flutter's own color for a chosen chip. | Dark text, as on the buttons. | test |
| In French, angles and counts read 1.5° and 1.2k; 9,999 photos on the map read 10.0k. | Numbers written by hand. | 1,5° and 1,2k; 9.9k. | test |
| In Duplicates, Back left the screen while merging or splitting. | Not handled. | It leaves that mode first. | test (merging) |

## Seen, not a bug of the app

- **Half of the screen black** once after turning the emulator. Not seen again in eight more turns, on two screens; the layout was right. Taken for a drawing glitch of the emulator.

## Not checked

- On a real phone: everything above was checked on emulators.
- Android 11 to 13 beyond access and the grid. The product owner decided on 2026-12-22 that Android 14 and later is what counts ([platform-android.md](platform-android.md#android-versions)).
