# ADR 0038 — Ungroup what the app found

Whether the user can undo groups of identical copies and bursts, and how that lasts.

Last updated: 2026-12-22 — Release 1.2.1

- **Status**: Accepted, following the product owner's request of 2026-12-22 ("I have trouble grouping and ungrouping easily")
- **Date**: 2026-12-22

## Context

Until 1.2.0 only manual groups had *Ungroup*. Similar photos had *Not duplicates*, stored in `ignored_pairs`. Identical copies and bursts had nothing, "identical by definition". The user sees one kind of stack, though, and does not know why one can be undone and the next cannot. Every analysis rebuilds the automatic groups, so deleting one is not enough: it comes back.

## Options considered

1. **Delete the group only.** It comes back at the next analysis.
2. **Reuse `ignored_pairs` as it is** for all kinds. Pairs marked *Not duplicates* before 1.2.1 would then split identical copies too, which the user never asked for: marking a similar group marks every pair in it, copies included.
3. **`ignored_pairs` with a flag** for the pairs taken out of a certain group.

## Decision

Option 3: a column `certain` (schema version 9), `false` for the existing rows.

- Ungrouping identical copies or a burst, or removing one photo from it, stores the pairs with `certain` set. The analysis cuts its certain groups so that no such pair is together (`splitApart`).
- *Not duplicates* on similar photos leaves it `false`, so copies inside stay grouped, as before.
- *Undo* puts back the groups and the pairs exactly as they were (`SeparatedGroups`).
- Nothing on the phone changes: no file is moved or deleted.

## Consequences

- One rule everywhere: any group can be undone, from the selection, the viewer or its card.
- After the *Undo* message is gone, the way back is **Group**, which makes a manual group.
- Space taken by copies that were ungrouped is no longer counted as recoverable.
- A burst of n photos ungrouped stores n(n−1)/2 pairs: 435 for 30 photos.
