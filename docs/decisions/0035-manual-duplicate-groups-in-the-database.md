# ADR 0035 — Manual duplicate groups in their own tables

Why the groups the user builds by hand are saved in the database, apart from the groups the analysis finds.

Last updated: 2026-12-12 — Issue #24

- **Status**: Proposed; acceptance pending the PR review (PR #32, design of issue #24)
- **Date**: 2026-12-12

## Context

Issue #24: the user should be able to build and edit duplicate groups by hand (create from a selection, add photos, merge groups) and review them like the groups the analysis finds (Best, Keep, Trash).

The analysis rebuilds its groups of kind `exact`, `burst` and `similar` after each duplicate scan ([database.md](../database.md#duplicate_groups)). A group the user made by hand must survive a new analysis, so it cannot live in those rows.

## Decision

- Manual groups are stored in **their own tables**, added by a schema migration (schema version 8). The analysis never deletes or rebuilds them.
- A manual group has its own kind, shown as **Manual · N** in the duplicates screen, next to the analysis kinds.
- An item may belong to any number of groups, manual or analysed. Its membership row holds the item's MediaStore id **without a foreign key**, like the rows of user albums and slideshows: with limited access, or while the index is rebuilt, items leave the index without leaving the device, and the group must keep them. A row whose item is not indexed (for example after a sync dropped it) is simply not shown. Deleting an item for good removes its rows explicitly (`ManualGroupRepository.forget`, called with the albums' `forget`), and an index on the item column serves that ([database.md](../database.md#manual-duplicate-groups)).
- The first item of a group is the one marked Best.
- "Not duplicates" does not apply to manual groups: the user made them on purpose, so there is nothing to ignore.
- Groups are not merged or split by the analysis: a merge of two manual groups is a union, written by the user's action.

## Alternatives considered

- **A new `manual` value in `duplicate_groups.kind`**: one table for every group, but the scan deletes and rebuilds that table, so every rebuild would have to skip the manual rows. A rule that is easy to break, so refused.
- **A table of user choices applied on top of the analysis** (keep, add, merge as overrides): the analysis could change the groups under the user. Refused: the user's groups must stay what they made.

## Consequences

- A manual group survives *Analyze the library again* and every new scan.
- Schema version 8 is a migration step like the earlier ones (two tables and an index); nothing is read again.
- The app can show "Manual" groups even when the analysis has found nothing.
