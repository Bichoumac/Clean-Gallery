# Trash

Where deleted items go first: Android's trash (the default) or Clean Gallery's own trash, as set in Settings ([ADR 0037](../decisions/0037-use-the-system-trash.md)). Items are deleted from the device only from a trash, with the user's confirmation.

Last updated: 2026-12-22 — Release 1.2.1

## Purpose

Deleting from the viewer, a selection or the cleanup tools never removes a file at once: it moves the item to a trash, which hides it everywhere in the app. There are two: Android's trash (the default, kept by Android, typically 30 days) and Clean Gallery's own trash (a `trash_entries` row; it expires after the retention period set in Settings, 1 to 90 days, 30 by default). The user can restore an item, delete it for good, or let it expire.

## Two trashes

**The setting is shown and the default is Android's trash** (decision of the owner, ADR 0037 amendment of 2026-12-13, once the Samsung and Xiaomi device checks were confirmed): the constant `systemTrashEnabled` (`app_settings.dart`) is `true`. A **new install** gets Android's trash; a user who **updates** keeps Clean Gallery's trash (their configuration), decided once at the first load of the settings (see below). Items already in the app trash are purged on its own retention in both cases. If the constant were `false`, Settings would hide the choice and every delete would go to Clean Gallery's trash, whatever a stored setting says (`trashDestinationInUseProvider`; tests turn the flag through `systemTrashFlagProvider`).

**Which default**: at the first load of the settings, when `trash_destination` is not stored, `SettingsRepository.loadAppSettings` stores it once: `app` if the database already holds data of an earlier version (any `settings` row, such as `onboarding_completed`, or any `assets` row), `system` if it is empty (a new install). A stored value is always kept. The marker is the `settings` table or the media index being non-empty: a new install has neither at its first load (the onboarding marker is written only at the end of the onboarding), and every earlier version wrote at least one of them once it was used. Accepted edge case: an install that never finished onboarding and never indexed anything has no data, so it gets Android's trash.

Settings → Trash → *Move deleted items to* has two values:

| | Clean Gallery | Android (default) |
| --- | --- | --- |
| Move to trash | Writes a `trash_entries` row; the file is untouched; no prompt | `MediaStore.createTrashRequest(…, true)` through the `trashMedia` channel method; the system asks to confirm (once per request, none with Media management on Android 12+); no `trash_entries` row |
| Retention | Settings value (1 to 90 days), purged at launch and resume | Android's (`DATE_EXPIRES`, typically 30 days); the app cannot change it and never purges it |
| Other galleries | Still show the item | Hide it (and may list it in their own trash: confirmed by the owner on 2026-12-13 for Samsung and Xiaomi) |
| Undo (snackbar) | Instant | `createTrashRequest(…, false)`: a second system prompt |
| Restore | Deletes the row | `createTrashRequest(…, false)` |
| Delete for good | `createDeleteRequest` | `createDeleteRequest` |

With the app trash chosen, the Trash screen, the Albums Trash count and the viewer from the Trash show the app trash only, and there is no Android button, even if Android's trash holds items (the query is not made). With the default (Android's trash), the Trash screen reads both sources.

With Android's trash, the call is asynchronous and can be declined: **the items leave the library only after the system accepts**. A declined or failed request changes nothing and a snackbar says "Nothing was moved to the trash." A batch is sent in requests of at most 1,000 items (Android 16 refuses more than 2,000); the first declined request stops the batch, and the snackbar says "N of M items moved to trash". After an accepted request the items are removed from the media index at once (what the next sync would do, since MediaStore no longer lists them), and the lists reload. Restoring syncs the index, so the items come back as new rows with the same MediaStore id.

**Undo uses a token** (issue #41): `MediaActions.trash` returns a `TrashToken` (the destination, the app's or Android's, and the items that moved), and `undoTrash` and `restore` take that token, so an Undo goes to the trash its own trash went to, not to what the session did earlier (there is no session-wide map any more). The snackbar, the swipe screen and the viewer's strip each keep the token of what they trashed. **An item in both trashes** (limited access, or between an outside trash and the next sync) shows once in the Trash, as Android's entry (`trashContents`). **Restore in the viewer opened from the Trash** reads both trashes again when the entry is not in its list, and says "This item is no longer in the Trash." if it is gone, instead of "Nothing was restored.". The constant `systemTrashEnabled` is `true`: a test asserts the constant, so switching the setting off again is an explicit change.

**Cascades when an item leaves the index** (Android's trash accepted): its `trash_entries` (none), `duplicate_members`, `ignored_pairs` and **`swipe_history`** rows go with its `assets` row. The swipe session therefore undoes by asset id, never "the last row": after keep 2, trash 3 (Android), Undo, the history is still [keep 2]. A declined or failed take-out of Android's trash (Undo snackbar, the viewer strip, the swipe Undo) changes nothing and says "Nothing was restored." The UI changes only after the system accepted.

**User albums, manual groups and slideshows** keep their rows for an item in Android's trash: their `asset_id` is not a foreign key ([database.md](../database.md)), the same rule as for an item deleted by another app. They skip the item while it is out of the index and show it again once it is back (same id). Duplicate-group membership and "Not duplicates" pairs of the item are cascade-deleted with its index row, like for any removal, and rebuilt by the next scan.

**When Android's trash is in use** (the default of a new install), the Trash screen reads **both sources**: the app's `trash_entries` and a MediaStore query with `QUERY_ARG_MATCH_TRASHED = MATCH_ONLY` (`systemTrash`). It then lists every item in Android's trash, including items trashed by another app or by the phone's Gallery. Switching to Clean Gallery's trash hides Android's trash again (the items stay in Android's trash until it expires them or the user switches again). The days left come from `DATE_EXPIRES`.

**Empty trash** empties the app trash only, as before. Deleting for good goes in requests of 1,000: if a later request is declined, the earlier ones stay deleted (and forgotten in the database) and the snackbar says "N of M items deleted". Android's trash has its own button, *Empty Android's trash*, shown only when it holds items: deleting items that Android would keep for its retention period is done only on that explicit tap (then confirmation, then one system prompt per 1,000 items). Selecting items and *Delete for good* works on either trash.

## User flows

1. **Move to trash** (with Android's trash, after the system's answer) from the viewer (trash button in the bottom action bar) or a selection (selection bar): the items disappear and a snackbar offers *Undo*. In the viewer the snackbar floats above the bottom bar (the action bar, and the group strip above it when it shows) with the usual 10 dp gap, so the trash button stays free and several photos can be trashed in a row.
2. **Albums → Trash**: grid of trashed items with the days left on each.
3. **Tap** a trashed item to open it full screen in the [viewer](viewer.md#opened-from-the-trash), with swipe, zoom and the details panel. The viewer shows only trashed items, and the days left are in its details panel.
4. **Long press** an item to select it. Then taps toggle the selection, as in the albums, and the selection bar offers **Restore** or **Delete for good**. **Empty trash** stays at the top.
5. **Delete for good** (from the selection or from the viewer): the app asks for confirmation, then Android shows one system confirmation for the whole batch (none with "Media management"). There is no *Undo*.
6. **Restore** from the viewer: the item leaves the trash and returns to the library, a snackbar says so, and the viewer follows the trash list (the item shown, not its position: an earlier item leaving the trash does not skip one): it shows the next trashed item (the previous one when the last was restored) and closes when the trash is empty. **Delete for good** from the viewer behaves the same after the confirmation.
7. **Expiry**: once a day, at launch or when the app comes back to the foreground, expired items are offered for deletion.

```mermaid
flowchart TD
    A[App opens or resumes] --> B{Checked today?}
    B -->|Yes| Z[Nothing]
    B -->|No| C{Expired items?}
    C -->|No| Z
    C -->|Yes| D{Media management?}
    D -->|Yes| E[Delete without prompt]
    D -->|No| F["X items have expired, delete them?"]
    F -->|Later| Z
    F -->|Delete| G[One system confirmation] --> H{Accepted?}
    H -->|Yes| I[Deleted, forgotten in the trash]
    H -->|No| Z
```

## Look

A neutral page around the grid. When empty: the warm surface, the mark and a warmer message with the retention set in Settings ([copy](../visual-refresh.md#copy)). [Mockup](../design-assets/mockups/screens/09-empty-trash-light.png).

## Screens and widgets

| Widget | File |
| --- | --- |
| `TrashScreen` (`/albums/trash`): tap opens the viewer (`ViewerArgs.trash`), long press selects | [trash_screen.dart](../../lib/features/trash/trash_screen.dart) |
| The viewer opened from the Trash | [viewer_screen.dart](../../lib/features/viewer/viewer_screen.dart) |
| `offerExpiredTrashPurge` | [trash_purge.dart](../../lib/features/trash/trash_purge.dart) |
| Trash tile in Albums | [albums_screen.dart](../../lib/features/library/albums_screen.dart) |
| `trashWithUndo` | [media_actions.dart](../../lib/core/media/media_actions.dart) |

## State and data

| Item | File | Role |
| --- | --- | --- |
| `TrashRepository` | [trash_repository.dart](../../lib/core/database/trash_repository.dart) | Trash, restore, expired items, forget after deletion. |
| `trashedIdsProvider`, `trashItemsProvider` | [providers.dart](../../lib/core/providers.dart) | Live trash content; every media list hides the trashed ids. |
| `MediaActions` | [media_actions.dart](../../lib/core/media/media_actions.dart) | Trash, restore, delete for good. |
| `trash_entries`, `assets` tables | [database.md](../database.md#trash_entries) | One entry per item, pointing to its row in the media index (a minimal row is inserted if the item was not indexed yet). |
| `trash_retention_days`, `last_purge_check` settings | [database.md](../database.md#settings) | Retention and once-a-day check. |

Trashed items are hidden in two ways:

- **Timelines and the viewer** filter them out of the loaded list in memory (`visibleMediaListProvider`), so trashing and undoing are instant and never query the index again.
- **Album counts, covers and folders** exclude them in the index query itself (`id NOT IN (SELECT asset_id FROM trash_entries)`), so the Albums tab stays right.
- **Deleted for good**: hidden at once (`deletedIdsProvider`), then the lists reload from the index.

## Edge cases and error handling

- **Trashing an item twice** keeps a single entry.
- **Declining the system confirmation**: nothing is deleted; the trash says so.
- **"Later" on the expiry prompt**: asked again the next day.
- **Item deleted by another app while in the trash**: the next index sync finds it gone and removes its entry ([library.md](library.md#media-index)). With limited access, trashed items missing from the shared set are kept, since they may still exist.
- **Retention changed**: applies to items trashed afterwards; existing entries keep their expiry date.
- **A partial restore** says how many items came back. An item gone meanwhile leaves the selection (1.2.1).

## Tests

- [trash_repository_test.dart](../../test/core/database/trash_repository_test.dart): order, live ids, expiry, forget, duplicates, days left.
- [trash_viewer_test.dart](../../test/features/trash/trash_viewer_test.dart) (issue #26): a tap opens the viewer, a long press selects and taps toggle, Empty trash, the viewer's action bar from the Trash, swiping through trash items only, days left in the details panel, Restore (no file touched, the item is back in the library) and Delete for good from the viewer (next item, previous, closing, cancel, declined prompt, failing system call), and an earlier item leaving the trash while the viewer is open (the viewer keeps the item shown).
- [media_actions_test.dart](../../test/core/media/media_actions_test.dart): `deleteForever` removes the item from the saved slideshows (rows and count), keeps it when the system prompt is declined, and the purge at launch does the same.
- [trash_flow_test.dart](../../test/features/trash/trash_flow_test.dart): trash from the viewer with undo, Trash screen with days left, restore and delete after confirming (items now selected by a long press), declined deletion, expiry prompt, silent purge with Media management, Trash album count.
- [system_trash_test.dart](../../test/features/trash/system_trash_test.dart) (issue #28): the app trash never asks Android, a database with no stored value uses Android's trash with the flag on and the app trash with the flag off, a stored app choice is kept, Android's trash (request sent, no `trash_entries` row, the item stays until the system answers, a declined request changes nothing, Undo), batches split in 1,000 and a declined chunk stopping the rest, the Trash lists Android's items with their days left, restore and delete for good of an Android item (also from the viewer), Empty trash leaving Android's trash, the purge never touching Android's trash, the setting saved under `trash_destination`, the app-trash setting listing nothing of Android's trash, a declined Undo (snackbar), a partly declined delete for good, an item in both trashes showing once, Undo going to the trash it came from (issue #41). Also [system_trash_strip_test.dart](../../test/features/viewer/system_trash_strip_test.dart) (a declined restore from the group strip) and the Android's-trash group of [swipe_session_test.dart](../../test/features/swipe/swipe_session_test.dart) (undo keeps the previous decision, a declined undo changes nothing).
- [selection_test.dart](../../test/features/library/selection_test.dart): trash a selection and undo.

## Known limitations / future work

- **No background purge**: the brief asks for a daily WorkManager task, but Android only lets an app delete other apps' media through a system request launched from a visible screen, even with "Media management". The product owner accepted the purge at launch and resume ([ADR 0013](../decisions/0013-trash-purge-without-background-job.md)).
- **Trashed items stay visible in other galleries** with Clean Gallery's trash, since the file is untouched. The decision of 2026-10-25 to keep only the app trash is **superseded by [ADR 0037](../decisions/0037-use-the-system-trash.md)** (2026-12-13): Android's trash is now an option in Settings, and since the amendment of 2026-12-13 it is the default.
- **Android's trash, open points** (device checks listed in [testing.md](../testing.md#issue-28--androids-trash-to-verify-on-a-device); the Samsung and Xiaomi checks were confirmed by the owner on 2026-12-13, without per-step results): whether thumbnails, full images and videos of trashed items load (the thumbnail loader is unchanged: `loadThumbnail` takes no query arguments, so no documented way to include trashed items exists; they may show blank); whether `createDeleteRequest` accepts items already in Android's trash.
- **Items in Android's trash have no known trash date** (Android gives only `DATE_EXPIRES`): they are ordered by expiry.
- **The storage summary** (Stats) counts the app trash only.
- **An item restored or trashed outside the app** shows up at the next sync (launch, return to the app, pull to refresh).
