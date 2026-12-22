# Duplicates

The "Duplicates" virtual folder at the top of grids and the duplicates screen, where the user reviews groups of identical items, burst shots, similar photos and groups made by hand ([manual groups](#manual-groups)), and moves the extra ones to the trash.

Last updated: 2026-12-22 — Release 1.2.1

## Purpose

Find copies of the same photo or video (saved twice, received twice, copied to another folder), the shots of a burst, and photos that look alike (a resized copy, several shots of the same scene) and free their space in a few taps, without risking the photo the user wants: the best one is suggested, the others are pre-selected, and everything goes through the trash.

## User flows

1. A grid (Camera, Videos, an album, All media, Favorites) shows a **Duplicates** tile above the photos when its items hold duplicates: "3 items to review · 12 MB", the items suggested for the trash and their size (an item in two groups counts once). There is no tile otherwise. The Stats tab opens the same screen for the whole library ([stats.md](stats.md)).
2. Tapping it opens the duplicates screen for that grid: only duplicates among its items, so All media also finds copies across folders.
3. Choice chips at the top pick what to show: **All · N**, **Identical copies · N**, **Bursts · N**, **Similar photos · N**, **Manual · N** (N groups; a kind without groups has no chip; no chips at all when there is a single kind). Under **All**, the groups come in one titled section per kind, in that order, **Manual** last; under a kind, only its groups, and *Clean all groups* applies to them only. The product owner asked for these chips on 2026-10-27, since one *Certain duplicates* section mixed identical copies and bursts. Each group shows its items side by side with resolution, size, date and full path (folder and file name, never truncated, since the end of the path is what tells copies apart; asked by the product owner after the first device test). The item to keep has a **Best** badge; the others are **pre-selected** (dimmed, check mark).
4. **Sort** (button in the top bar): *Newest first* (the default) or *Most duplicates first*, the groups with the most items on top, groups of one size newest first. Applies inside each section; not saved (product owner, 2026-10-28).
5. Tap the round button on a photo to pick or keep it; tap the photo itself to open it full screen and swipe through the group.
6. **Move N to trash** under a group trashes its picked items, with *Undo*.
7. **Not duplicates** under a similar group: the group disappears with "These photos won't be grouped again." and *Undo*. Its photos are never grouped together again, even after *Analyze the library again* ([analysis-engine.md](../analysis-engine.md#not-duplicates)). Identical copies and bursts have **Ungroup** in its place, which lasts the same way ([below](#grouping-and-ungrouping)).
8. **Clean all groups** at the bottom shows a summary ("Move 128 items (1.4 GB) to the trash?"), then trashes every picked item, with *Undo*.
9. A group disappears once fewer than two of its items remain outside the trash; restoring one brings it back.
10. **Period analyzed** (Settings → Analyse, [issue #19](https://github.com/Bichoumac/Clean-Gallery/issues/19)): *From* and *To*, each optional, limit duplicates and similar photos to the items taken in that period, everywhere: this screen, the tiles, the Stats rows, the stacks of the timelines, the *Duplicates* sort, the viewer's group strip, the folder counts. *Whole library* (or the cross of a bound) resets it. While a period is set, this screen shows a **Period: 12 Jan 2024 – today** chip at the top; its cross goes back to the whole library (the chip is hidden on the **Manual** chip, since the period does not apply to manual groups). See [analysis-engine.md](../analysis-engine.md#duplicate-period).

### Grouping and ungrouping

Made easier in 1.2.1, at the product owner's request ([ADR 0038](../decisions/0038-ungroup-what-the-app-found.md)). The same two actions work everywhere, on every kind of group; no file is moved or deleted, and each has an *Undo*.

- **In a grid**, once photos are selected, two labelled buttons show above the selection bar. **Group** (from two photos, unless one group already holds them all) makes one manual group of them and stays in the grid; manual groups wholly in the selection are merged into it. **Ungroup** (when at least one is in a group) takes them out of all their groups.
- **In the viewer**, **Remove** takes the photo shown out of its group, and **Ungroup** undoes the group ([viewer.md](viewer.md#group-strip)).
- **On a card** of this screen, **Ungroup** (**Not duplicates** for similar photos) and, on each photo, *Remove from group*.
- **It lasts**: photos taken out of a group the app found are not put back together by a later analysis. **Group** brings them together again, by hand.
- **Back** leaves the merge or split mode before the screen; merge mode also ends when fewer than two groups remain.

*Compare* and *Add to a group* are still in the selection bar, for what follows.

### Manual groups

The user can also group photos by hand, when the analysis did not find them or found them apart. A manual group is reviewed like the others: the **Best** badge, the picks, **Move to trash** and *Undo*. It is saved, so it survives *Analyze the library again* and every new scan ([database.md](../database.md#manual-duplicate-groups), [ADR 0035](../decisions/0035-manual-duplicate-groups-in-the-database.md)).

- **Create**: select two or more different items in a grid, then tap **Compare** in the selection bar. With fewer than two different items the snackbar says "Select at least two different items." If a manual group already holds exactly the selected items (in any order), no second group is made: the screen opens on the **Manual** chip and the snackbar says "These photos are already in a group." A subset or a superset of an existing group is a new group. Otherwise the group is made and the screen opens on the **Manual** chip.
- **Add photos**: **Add to a group** in the same selection bar opens a sheet with **New group** and the existing manual groups (each with its best item and its number of items). The sheet's title counts the selected items. Items already in the chosen group are not added twice; the snackbar says how many were added (with **Undo**, which takes those items out again), or "Already in the group." On an automatic card of the duplicates screen, **Add to a group** adds that card's items the same way. Manual cards have no such button; they have **Ungroup**.
- **Merge**: the **Merge groups** icon in the duplicates screen's app bar (shown with at least two groups) lets the user tick groups, then **Merge N groups**, enabled from two ticked groups. The result holds the union of their items, an item in several of them counted once. The first manual group among those ticked, in the order of the list the screen holds (newest first, before the *Most duplicates first* sort), is kept and the other manual groups are deleted. Automatic groups can be ticked too: they stay as the analysis found them, and each is hidden **in this screen and in the tile** while one manual group holds all its visible items; stacks, the slideshow and Stats keep counting it (the manual group stacks the items that are in no other group). While merging, the buttons that change groups (Ungroup, Move to trash, Add to a group, Not duplicates) are off, and a ticked group that disappears meanwhile is unticked. The screen leaves merge mode after a merge ("Groups merged.", with **Undo**, which brings the groups back as they were, with their ids and order).
- **Best**: the first item of a group carries the **Best** badge. The app picks it with the same rule as for the automatic groups (`pickBest`: a favorite first, then the highest resolution, then the sharpest, the largest file, the oldest, the smallest id) when a group is **created** and when groups are **merged**; the chosen photo goes first and the others keep their order. **Adding** photos keeps the current Best, whatever the new photos are. There is no action to choose another Best yet (a follow-up).
- **Several groups**: an item can belong to more than one group, manual or automatic. It is shown in each. *Clean all groups* and the tile's count trash it only if it is picked in every shown group that holds it, so the Best of a group is never trashed because it is an extra elsewhere, and a group never loses all its items that way (two manual groups of the same items trash nothing).
- **Remove from group**: on each photo of a manual card (a small *Remove from group* button at the bottom corner of the thumbnail) and in the viewer's group strip (**Remove**). The photo is not trashed and its file is not touched; it stays in its other groups and in automatic groups. When it was the Best **shown** (the first item outside the trash, not the first stored), the best of the rest outside the trash (`pickBest`) goes first and the others keep their order; a removal of any other photo leaves the Best alone. A group left with fewer than two items **outside the trash** is deleted, trashed members counting for nothing (restoring one later does not bring the group back; Undo does). The snackbar offers **Undo**, which puts the photo back at its place and restores the old Best and order. In a grid, **Ungroup** does it for the photos selected. The viewer's strip reloads the manual group when the manual groups change and after a photo of the strip is restored from the trash (not when photos are trashed: those stay in the strip, dimmed, with their Undo), so after a removal and after Undo it shows the Best of the database. The picks for the trash saved on a card are ignored while the group's Best differs from the one they were made for (a removal, a split, a merge), so the new Best is never picked; they apply again if the Best comes back (Undo). "The Best shown" is the first item outside the trash in the library-wide screen; a scoped screen (a folder, a period) may show a different Best, which is a known limit that is not handled.
- **Split**: on a manual card with three photos or more, **Split** starts a split mode (like merge): a check box on each photo ticks it (its own tooltips, no trash dimming), and **Split N photos into a new group** (from two photos, and not all of the group) moves them into a new manual group whose Best is `pickBest` of them; a hand-picked Best is not kept. The original keeps the rest, its Best chosen again if the one shown left, and is deleted below two items outside the trash. The snackbar offers **Undo**, which brings both groups back exactly (same ids, order and Best). Only manual groups can be split. Split starts from the duplicates screen only.
- **Ungroup**: on a manual card, **Ungroup** deletes the group at once, without a confirmation. Its photos stay where they are: nothing is moved, deleted or trashed. The snackbar says "Group removed. Your photos are untouched." with **Undo**, which brings the group back with the same id, order and picks. Once the snackbar is gone, only the group is lost.
- **Not duplicates** does not apply to manual groups: there is no such button on them. The period analyzed does not apply to them either, and neither do the ignored pairs of similar groups: the user can group photos marked "Not duplicates". A merge, an add, a **Compare** or a **New group** that puts such a pair together in a group for the first time still goes through, with a warning in its snackbar ("… Some photos in it were marked “Not duplicates”.") and its **Undo**; the pairs are found with one query on `ignored_pairs`. A pair that was already together in one of the merged groups raises no warning.
- **Trash**: as for the other groups, with *Undo*. A manual group shows only while two of its items are outside the trash; restoring one brings it back.
- **Elsewhere**: manual groups count in the tile's "items to review". They **stack in the timelines** like the automatic groups (consecutive items of one manual group fold into one thumbnail, its best on top); an item that is also in an automatic group stacks with the automatic one, and a manual group stacks only the items that are in no automatic group. They are left out of the slideshow's skip-duplicates option and of the Stats category rows. The viewer's group strip shows the manual group of an item that is in one, in place of its automatic group.

```mermaid
flowchart TD
    A[Grid] --> B{Duplicates in it?}
    B -->|No| C[No tile]
    B -->|Yes| D[Duplicates tile] --> E[Duplicates screen]
    E --> F[Adjust picks] --> E
    E --> G[Move N to trash] --> H[Trash + Undo]
    E --> N[Not duplicates] --> M[Pairs ignored, group gone] --> E
    E --> I[Clean all groups] --> J{Confirm summary} -->|Move to trash| H
    J -->|Cancel| E
    E --> K[Tap a photo] --> L[Viewer on the group]
```

## Look

The *Best* pill carries a small petal, the mark of the app; thumbnails have an 18 dp radius in this review screen. [Mockup](../design-assets/mockups/screens/07-duplicates.png).

## Screens and widgets

| Widget | File |
| --- | --- |
| `DuplicatesTile` (in every grid, through `MediaTimelineView`) | [duplicates_tile.dart](../../lib/core/media/duplicates_tile.dart) |
| `DuplicatesScreen`, group cards | [duplicates_screen.dart](../../lib/features/duplicates/duplicates_screen.dart) |

The screen is a full-screen route above the tabs (`AppRoutes.duplicates`, with the grid's `MediaSelection` as `extra`, and an optional `kind` query parameter for the chip selected at first).

## State and data

| Item | File | Role |
| --- | --- | --- |
| `DuplicateScan` | [duplicates.dart](../../lib/core/media/duplicates.dart) | After each index sync: content hashes, certain groups, perceptual hashes, similar groups; `ignore` for "Not duplicates"; runs again when the sensitivity changes. |
| `duplicateGroupsProvider(scope)` | same | Groups among the items of a grid's filter and folder, trashed items left out. |
| `DuplicateSelection(scope)` | [duplicate_selection.dart](../../lib/features/duplicates/duplicate_selection.dart) | The user's changes to the default picks. |
| `DuplicateRepository` | [duplicate_repository.dart](../../lib/core/database/duplicate_repository.dart) | Hash candidates, saved hashes, group rebuilds, ignored pairs. |
| `MediaIndexRepository.duplicateGroups` | [media_index_repository.dart](../../lib/core/database/media_index_repository.dart) | Groups filtered by a selection. |
| `DuplicateGroup` | [duplicate_group.dart](../../lib/domain/duplicate_group.dart) | A group, best item first. |
| Tables | [database.md](../database.md#duplicate_groups) | `assets.content_hash`, `d_hash`, `p_hash`, `duplicate_groups`, `duplicate_members`, `ignored_pairs`; manual groups: `manual_groups`, `manual_group_items` ([database.md](../database.md#manual-duplicate-groups)). |

Detection rules and the "Best" choice are in [analysis-engine.md](../analysis-engine.md#exact-duplicates) and [analysis-engine.md](../analysis-engine.md#similar-photos).

## Edge cases and error handling

- **The best item is outside the grid** (e.g. the copy kept in Camera, the grid is WhatsApp): the best is chosen again among the items shown.
- **Every copy kept**: the group's button is disabled; with nothing picked anywhere, *Clean all groups* is hidden.
- **Every copy picked**: allowed; the user chose it, and the trash keeps them for the retention period.
- **Scan still running**: a thin progress bar under the title, filled as items are read; "Looking for duplicates…" and "Analyzing: N of M items" while nothing is found yet. Similar groups appear every 1,000 photos read, not only at the end.
- **Opened from a Stats category**: the chip of that kind is selected (`/duplicates?kind=exact|burst|similar`); *All* goes back to every group.
- **The last group of the chosen kind is cleaned**: its chip stays, at 0, with the empty state, until another chip is chosen.
- **Unreadable file**: not hashed, so never grouped; it is tried again when its file changes. The same for a photo without a thumbnail.
- **An item in a certain and a similar group** (a copy that also looks like a third photo): shown in both; *Clean all groups* and the counts take it once.
- **Not duplicates during the first analysis**: the group goes at once; the regrouping waits for the scan in progress.
- **Large text**: the group's buttons stack when they do not fit side by side.
- **A period that leaves a copy out**: the copy inside the period has no group, since its twin is outside; widening the period brings the group back.
- **Fewer than two items** when the user creates a group: no group is made from one item; at least two are needed.
- **A manual group with fewer than two items outside the trash**: gone from the screens, like the other groups; restoring an item brings it back.
- **A merge**: the union of the items; an item in both groups is shown and counted once.
- **An item in a manual group and in an analysed group**: shown in both; it is trashed by *Clean all groups* only when picked in both.
- **Analysis again**: manual groups stay, whatever the analysis finds.

## Tests

- [manual_groups_test.dart](../../test/core/media/manual_groups_test.dart): a group needs two different items and its first is the best, adding keeps the order and counts only new items, merging gives the union with an item in both counted once, merging takes automatic groups' items too, the best is `pickBest` and a trashed favorite is never it, `findExact` ignores trashed members, removing a photo and splitting a group (best, Undo, other groups kept), an item in several groups, a group survives a new analysis, "Not duplicates" does not apply but warns on merge and add, Undo of merge and Ungroup, a group goes with fewer than two items outside the trash, positions, `forget`, missing groups, deleting a group keeps its items.
- [manual_group_flow_test.dart](../../test/features/duplicates/manual_group_flow_test.dart): Compare groups the selection and opens it, one item is not a group, the selection is added to an existing group or starts a new one from the menu, two groups merge into one with an item in both counted once, Ungroup deletes the group and not the photos, removing a photo and splitting a group (with Undo), the viewer strip's remove button, Compare reuses a group of the same photos, Undo, the viewer strip of a manual group (trashed photos stay, reload after a removal and a restore, a swipe during a reload, two manual groups not sharing trash marks, a group of two keeping its strip, a deleted group not coming back while the groups recompute, a deleted group with two photos trashed from it leaving the strip and coming back with its marks, a swipe while the groups recompute not showing a deleted group, a reload running before a swipe, a reload of a group that stays after a swipe, a failing groups read, a trashed photo that left the group not added back), the "Not duplicates" warning on merge, add, Compare and New group.
- [manual_group_overlap_test.dart](../../test/features/duplicates/manual_group_overlap_test.dart) and [clean_all_rule_test.dart](../../test/core/media/clean_all_rule_test.dart): Clean all and the tile keep the Best of every shown group, a covering manual group leaves the Stats rows alone, stale merge ticks, the Period chip on the Manual chip.
- [app_database_test.dart](../../test/core/database/app_database_test.dart): schema version 9, migration 8 → 9 adds `ignored_pairs.certain` and keeps the pairs, and migration 7 → 8 adds the manual group tables and the index, keeping the assets, an automatic group, a trash entry and a user album item.
- [duplicates_flow_test.dart](../../test/features/duplicates/duplicates_flow_test.dart): tile and its count, the period applied to the tile and the screen and reset from its chip, no tile without duplicates, clean all keeps the best, keeping every copy, opening a photo full screen.
- [duplicate_sort_flow_test.dart](../../test/features/duplicates/duplicate_sort_flow_test.dart): the screen sorted by most duplicates (opened from All media, which also guards the hero fix below), a timeline sorted by duplicates, Albums folders sorted by duplicates.
- [duplicate_sort_test.dart](../../test/core/media/duplicate_sort_test.dart): the duplicates order of the index (largest groups first, a group together, ascending, chunks, a trashed copy), duplicates per folder.
- [ungroup_test.dart](../../test/core/media/ungroup_test.dart) and [quick_group_test.dart](../../test/features/duplicates/quick_group_test.dart): grouping and ungrouping from the grid, the viewer and the cards, with Undo, and that a new analysis leaves ungrouped copies apart (1.2.1).
- [similar_flow_test.dart](../../test/features/duplicates/similar_flow_test.dart): similar photos section, Not duplicates, the Stats tab opening the screen.
- [duplicates_test.dart](../../test/core/media/duplicates_test.dart) and [best_picker_test.dart](../../test/analysis/best_picker_test.dart): detection, see [analysis-engine.md](../analysis-engine.md#tests).

## Known limitations / future work

- Similar groups pre-select every photo but the best, as the brief asks; similar photos are not copies, so the product owner may prefer them unselected (to decide after the device test).
- The confidence score is stored but not shown.
- Sharpness picks the best photo of bursts and similar groups of the same resolution; a member below the blur threshold is labelled **Blurry** under its resolution.
- Similar videos (same duration, resolution and close dates) are not detected yet.
