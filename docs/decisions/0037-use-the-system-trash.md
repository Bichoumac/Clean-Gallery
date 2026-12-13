# ADR 0037 — Use the system trash when available

Whether deleted photos should go to Android's own trash (the one other galleries can see) instead of, or besides, the app's trash.

Last updated: 2026-12-13 — Issue #28

- **Status**: Accepted by the product owner on 2026-12-13 (decision below: user setting; the default was changed to Android's trash by the [amendment of 2026-12-13](#amendment-2026-12-13-the-default-is-androids-trash)). The code was merged (PR #40) with the setting hidden behind the constant `systemTrashEnabled` (in `lib/core/settings/app_settings.dart`); the flag is now `true`, the device checks having been confirmed by the owner on 2026-12-13 (see the amendment).
- **Date**: 2026-12-13
- **Implemented in PR #40** (issue #28). The Samsung and Xiaomi device checks are listed in [testing.md](../testing.md#issue-28--androids-trash-to-verify-on-a-device) and were confirmed by the owner on 2026-12-13.

## Context

The product owner wants deleted photos to go to the phone gallery's own trash (Samsung, Xiaomi…), with the app's trash as a fallback when there is none ([issue #28](https://github.com/Bichoumac/Clean-Gallery/issues/28)).

Today every delete goes to the app's own trash: `MediaActions.trash` records the item in `trash_entries` and hides it everywhere in the app; the file is untouched. It is deleted for good after the retention set in Settings (1 to 90 days), through `MediaActions.deleteForever` and one `MediaStore.createDeleteRequest` ([trash.md](../features/trash.md)).

Two earlier decisions are concerned:

- The decision of **2026-10-25** (trash.md, *Known limitations*): Android's own trash (`createTrashRequest`) was considered and declined, because it asks for a confirmation on every trash without Media management and has a fixed retention. The product owner kept the app trash, "useful if Clean Gallery becomes the main gallery". The issue now asks to reverse it.
- **Rule 2 of AGENTS.md**: "Every delete in the app goes through the app trash first (`MediaActions.trash`); only the trash deletes for good (`MediaActions.deleteForever`)." Rule 2 changes when this decision is implemented (the rule text is not edited by this ADR, and stays as it is until then), and so does the purge flow of [ADR 0013](0013-trash-purge-without-background-job.md).

Rules 1 and 4 are not affected: `MANAGE_EXTERNAL_STORAGE` stays forbidden, and nothing is sent anywhere.

### Android facts (checked on 2026-12-13)

| Fact | Status | Source |
| --- | --- | --- |
| `MediaStore.createTrashRequest` exists from Android 11 (API 30), our `minSdk`. The guide introduces the group requests with "On Android 11 and higher". | Confirmed | [Access media files from shared storage](https://developer.android.com/training/data-storage/shared/media#manage-groups-files); [Android 11 behavior in the MediaProvider notes](https://source.android.com/docs/core/media/media-provider) (adds `is_trashed`, `QUERY_ARG_MATCH_TRASHED`, `createTrashRequest()`) |
| The `IS_TRASHED` column is part of the same Android 11 change. The reference page itself shows no "Added in" banner for it, so the level comes from the AOSP page. | Confirmed (indirectly) | [MediaProvider](https://source.android.com/docs/core/media/media-provider), [MediaColumns](https://developer.android.com/reference/android/provider/MediaStore.MediaColumns) |
| `createTrashRequest` "will prompt the user"; the dialog covers all the items of the request. | Confirmed | [MediaStore reference](https://developer.android.com/reference/android/provider/MediaStore#createTrashRequest(android.content.ContentResolver,%20java.util.Collection%3Candroid.net.Uri%3E,%20boolean)) |
| An app targeting Android 11+ that is not the default gallery must show a confirmation each time it modifies or deletes a file. With the `MANAGE_MEDIA` special access (API 31+) it can "move files into and out of the trash" with `createTrashRequest()` without a prompt. | Confirmed | [Media management permission](https://developer.android.com/training/data-storage/shared/media#media-management-permission) |
| An OEM's preinstalled gallery can set `IS_TRASHED` to 1 directly, without a dialog. Clean Gallery is not one. | Confirmed | [Manage groups of media files](https://developer.android.com/training/data-storage/shared/media#manage-groups-files) |
| Retention is decided by the system: items "are permanently deleted after a system-defined time period". `DATE_EXPIRES` is computed automatically when `IS_TRASHED` changes; "the default trashed expiration is typically 30 days"; expired items are deleted "typically during the next device idle period". The app cannot set it. | Confirmed (30 days is "typically", not guaranteed) | [Manage groups of media files](https://developer.android.com/training/data-storage/shared/media#manage-groups-files), [MediaColumns.DATE_EXPIRES](https://developer.android.com/reference/android/provider/MediaStore.MediaColumns#DATE_EXPIRES) |
| Queries leave trashed items out by default: "By default, trashed items are filtered away from operations". `QUERY_ARG_MATCH_TRASHED` with `MATCH_INCLUDE` or `MATCH_ONLY` returns them. | Confirmed | [MediaStore reference, `QUERY_ARG_MATCH_TRASHED`](https://developer.android.com/reference/android/provider/MediaStore#QUERY_ARG_MATCH_TRASHED) |
| Samsung (One UI) Gallery: it has its own Trash with a 30-day bin, but no source says whether it lists items trashed by a third-party app through `IS_TRASHED`. | **Confirmed by the owner on 2026-12-13** (device check, no per-step results recorded) | [Samsung support: Gallery trash](https://www.samsung.com/ca/support/mobile-devices/use-the-trash-feature-of-the-gallery-app-on-your-samsung-galaxy-device/) (describes only deletions made in Gallery) |
| Xiaomi (MIUI / HyperOS) Gallery: same question and same answer. No source found. | **Confirmed by the owner on 2026-12-13** (device check, no per-step results recorded) | none found |
| Public API to write into a vendor's own trash (Samsung, Xiaomi). | **Unverified**, none found: neither vendor documents one in the sources searched; assume there is none. | none found |
| Whether the Google Photos and AOSP gallery trashes show items trashed through MediaStore. | Unverified (not searched); expected, since they use the same column | none |

Another trash API exists, `MediaStore.trashFile`, but it needs `MANAGE_EXTERNAL_STORAGE` (forbidden by rule 1) and is available only from newer extension levels ([MediaStore reference](https://developer.android.com/reference/android/provider/MediaStore)). It is not an option.

## Decision

Decision: **let the user choose where deleted items go** (the default was the app trash; it is now Android's trash, see the amendment).

- A setting in Settings, *Trash*, with two values: **Clean Gallery's trash** (today's behaviour) and **Android's trash** (`createTrashRequest`, the default since the amendment of 2026-12-13).
- With *Android's trash*, `MediaActions.trash` calls a new native method (`trashMedia`, built like `deleteMedia`) that runs `createTrashRequest(..., true)`. The item gets no `trash_entries` row; the system holds it.
- The Trash screen then also lists the items that are trashed in the system, read with `QUERY_ARG_MATCH_TRASHED = MATCH_ONLY` (restore: `createTrashRequest(..., false)`; delete for good: `createDeleteRequest`), next to the app trash entries that already exist. Retention days shown come from `DATE_EXPIRES`.
- The settings screen says what each choice costs (a confirmation per trash without Media management; retention decided by Android, typically 30 days; Clean Gallery cannot purge or change it) and offers the Media management shortcut that already exists.
- No runtime detection: see the open question.

When this is implemented, rule 2 of AGENTS.md changes to something like "Every delete in the app goes through a trash first (the app's or Android's, as set by the user); only a trash empties for good". These documents are updated with the code: `docs/features/trash.md`, `docs/platform-android.md` (new channel method), ADR 0013, `PRIVACY.md` (see Consequences), `docs/features/settings.md`, `docs/database.md` (the setting key), `docs/features/swipe.md` (it says deletes go through the app trash), `docs/progress.md` (the 2026-10-25 decision entry) and `docs/testing.md` (device checks).

## Alternatives considered

- **Keep the app trash only** (status quo of 2026-10-25). One tap, undo with no prompt, retention in the user's hands, same behaviour on every phone, rule 2 and ADR 0013 untouched. Cost: trashed photos stay visible in every other gallery until deleted for good, which is the product owner's complaint.
- **System trash with the app trash as a fallback, as the issue asks** (always system trash, app trash only when the system has none). `minSdk` is 30 and `createTrashRequest` exists on every supported version, so the fallback would never run on a supported phone: the app trash would disappear in practice, with the prompt-per-trash cost for everyone and a retention nobody controls. The only real failure case (the system call fails, the user declines the dialog) is not "no trash": declining means "do not delete".
- **System trash only when `MANAGE_MEDIA` is granted, app trash otherwise.** No prompt per trash, so one tap and a simple undo, and it matches the current silent purge flow. But the behaviour depends on a special access most users never grant, changes silently when they grant or revoke it, and gives the product owner's wish (other galleries see the trash) only to power users. It could be added later as a refinement of the setting (a default that follows Media management).
- **Always the user's choice, asked at each delete** (a dialog "App trash / Android trash"). A second prompt on top of the system one. Rejected.

## Consequences

- **Confirmation per trash** (Android's trash without `MANAGE_MEDIA`, and on Android 11 where `MANAGE_MEDIA` does not exist). One system dialog per trash action, for the whole batch. Trashing from the viewer, today a one-tap action that can be repeated on several photos in a row, becomes tap, dialog, tap, dialog.
- **Undo and the viewer snackbar** (issue "Undo snackbar covers the viewer's action bar"): the trash call becomes asynchronous and can be declined, so the items must not disappear before the answer. The snackbar *Undo* would call `createTrashRequest(..., false)`, which is a second dialog without Media management. Issue #23 (the snackbar over the viewer's action bar) is closed and its fix is merged in PR #29. Its `trashWithUndo` in `media_actions.dart` assumes the trash is an immediate local change. Making the trash asynchronous and declinable is therefore a change to that code at implementation time, not a leftover of #23; it is a design cost to settle then, not a blocker.
- **Retention is Android's**: the Settings value (1 to 90 days) does not apply to Android's trash, and the app cannot shorten or extend it. The setting's text must say so. Android deletes expired items itself, typically at an idle period, even if Clean Gallery is never opened.
- **Privacy promise** (`PRIVACY.md`, "Retention and deletion"): "items in the trash are kept for the time chosen in Settings" becomes false for items in Android's trash. The text must say that Android's trash keeps them for the period Android sets. The Media management wording ("avoid a confirmation for each deletion") also covers trashing.
- **Purge flow (ADR 0013)**: for items in Android's trash there is nothing to purge, so the once-a-day offer at launch, and the question "X items have expired", concern only the app trash. Both trashes can hold items for a while (after the user switches), so both flows stay.
- **Trash screen**: it must read two sources, the `trash_entries` table and a MediaStore query with `QUERY_ARG_MATCH_TRASHED`. The media index sync reads MediaStore without trashed items (the default), so an item trashed in the system leaves the index at the next sync, and restoring one brings it back as a new row; user albums, groups and slideshows that point at it would need the same care as for a deleted-by-another-app item ([library.md](../features/library.md#media-index)). Items trashed by other apps appear in that query too: the screen would show them as "in Android's trash", which is probably wanted but must be decided at implementation time.
- **Vendor trash (Samsung, Xiaomi)**: with no public API (unverified), the only route is `IS_TRASHED`, and whether the vendor's gallery shows those items is unverified. If it does not, the product owner's wish is not met on those phones and only a real-device test can say so. **The setting should not ship before that test.**
- **Limits**: `minSdk` 30 has `createTrashRequest`; `MANAGE_MEDIA` needs API 31, so an Android 11 phone always sees the dialog. A request covers at most 2000 uris for apps targeting Android 16 and higher (the reference states it for `BAKLAVA`); our batches are far smaller, but a "trash all" action would have to split.
- **Two code paths** to test and document instead of one, plus a new native method, Dart interface method and fakes.
- **Reversible** by the user: Clean Gallery's trash stays available in Settings. (With the amendment of 2026-12-13 only new installs default to Android's trash, see below.)

## Open question: what "no system trash" means

The issue asks whether it is a runtime detection or a user setting.

**Recommendation: a user setting, not a runtime detection.**

- There is nothing to detect on a supported phone: `createTrashRequest` exists from API 30, our `minSdk`, so "the system has no trash" is never true. Detecting "the vendor gallery has its own trash" has no public API (unverified) and could not tell whether that gallery shows MediaStore-trashed items.
- The remaining runtime conditions (Media management granted, the user declined the dialog) are not "no trash" either, and silently switching trash according to them would make the behaviour unpredictable (a photo the user thinks is in Clean Gallery's trash sitting in Android's with another retention).
- Only the user knows whether their gallery shows the items, and the choice has real costs (a prompt, retention they do not control) that are better made once, in Settings, than guessed.
- The default stays the app trash, so that rule 2's guarantees (one tap, undo without a prompt, retention in Settings) hold until the user chooses otherwise.

This refinement is moot: the amendment of 2026-12-13 makes Android's trash the default for new installs.

## Amendment 2026-12-13: the default is Android's trash

The product owner changed the default on 2026-12-13. The status stays Accepted.

- **The default trash destination is Android's trash for a new install only.** `AppSettings.trashDestination` defaults to `system`. Users who update keep their current configuration (**owner's decision**, which replaced an earlier one that switched everybody): at the first load of the settings, when `trash_destination` is not stored, `SettingsRepository.loadAppSettings` stores `app` if the database already holds data of an earlier version (a `settings` row, such as `onboarding_completed`, or an `assets` row) and `system` if it is empty. It runs once, because the value is stored. A stored value is always kept. Items already in the app trash are purged on its own retention.
- **What this amendment rewrites in the text above**: only the lines that contradicted it: the status line, the *Decision* section ("app trash staying the default", the two-value list), the *Implemented in* line, the Samsung and Xiaomi rows of the facts table (now confirmed), the *Reversible* consequence and the last line of the open question (the refinement, now moot). The rest of the context, alternatives, consequences and open question (whose recommendation to keep the app trash as the default is superseded by this amendment) is left as written.
- **The flag is now `true`.** The setting was first kept hidden behind `systemTrashEnabled` until the Samsung and Xiaomi device checks passed. The owner confirmed the device checks on 2026-12-13, so `systemTrashEnabled` is `true`: the setting *Move deleted items to* is shown and deletes go to Android's trash by default for a new install. With the flag `false`, `trashDestinationInUseProvider` would still return the app trash whatever is stored; that behaviour and its test stay.
- **Rule 2 of AGENTS.md** says the default is Android's trash for a new install and Clean Gallery's for an updated one.
- **Cost accepted with the default**: a confirmation per trash (none with Media management on Android 12 and later) and a retention Android decides, typically 30 days; the text of Settings and `PRIVACY.md` say so.
