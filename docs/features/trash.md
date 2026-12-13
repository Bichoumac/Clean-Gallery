# Trash

The app's own trash: every delete in Clean Gallery lands here first, and items are deleted from the device only after the retention period, with the user's confirmation.

Last updated: 2026-12-13 — Fixes

## Purpose

Deleting from the viewer, a selection or (later) cleanup tools never removes a file at once: it records the item in the trash, which hides it everywhere in the app. The user can restore it, delete it for good, or let it expire after the retention period set in Settings (1 to 90 days, 30 by default).

## User flows

1. **Move to trash** from the viewer (trash button in the bottom action bar) or a selection (selection bar): the items disappear and a snackbar offers *Undo*. In the viewer the snackbar floats above the bottom bar (the action bar, and the group strip above it when it shows) with the usual 10 dp gap, so the trash button stays free and several photos can be trashed in a row.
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

## Tests

- [trash_repository_test.dart](../../test/core/database/trash_repository_test.dart): order, live ids, expiry, forget, duplicates, days left.
- [trash_viewer_test.dart](../../test/features/trash/trash_viewer_test.dart) (issue #26): a tap opens the viewer, a long press selects and taps toggle, Empty trash, the viewer's action bar from the Trash, swiping through trash items only, days left in the details panel, Restore (no file touched, the item is back in the library) and Delete for good from the viewer (next item, previous, closing, cancel, declined prompt, failing system call), and an earlier item leaving the trash while the viewer is open (the viewer keeps the item shown).
- [media_actions_test.dart](../../test/core/media/media_actions_test.dart): `deleteForever` removes the item from the saved slideshows (rows and count), keeps it when the system prompt is declined, and the purge at launch does the same.
- [trash_flow_test.dart](../../test/features/trash/trash_flow_test.dart): trash from the viewer with undo, Trash screen with days left, restore and delete after confirming (items now selected by a long press), declined deletion, expiry prompt, silent purge with Media management, Trash album count.
- [selection_test.dart](../../test/features/library/selection_test.dart): trash a selection and undo.

## Known limitations / future work

- **No background purge**: the brief asks for a daily WorkManager task, but Android only lets an app delete other apps' media through a system request launched from a visible screen, even with "Media management". The product owner accepted the purge at launch and resume ([ADR 0013](../decisions/0013-trash-purge-without-background-job.md)).
- **Trashed items stay visible in other galleries** until deleted for good, since the file is untouched. Using Android's own trash (`createTrashRequest`) was considered: it would hide them everywhere, but asks for a confirmation on every trash without Media management and has a fixed 30-day retention. The product owner chose to keep the app trash (2026-10-25), useful if Clean Gallery becomes the main gallery.
