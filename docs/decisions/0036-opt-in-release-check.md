# ADR 0036 — Opt-in weekly check for a newer release

Why the app can ask GitHub for the latest release, how it does it, and what it costs in privacy.

Last updated: 2026-12-13 — Issue #27

- **Status**: Accepted
- **Date**: 2026-12-13

## Context

GitHub releases are the only distribution channel ([release.md](../release.md)): there is no store to tell users that an update exists. [Issue #27](https://github.com/Bichoumac/Clean-Gallery/issues/27) asks for an opt-in check. This is the first network use outside the map tiles ([ADR 0022](0022-map-tiles-and-grid-clusters.md)), so it gets its own record (a note in ADR 0022 would have hidden a different purpose, a different server and a different trigger).

## Decision

- **Opt-in, off by default**: *Settings → Updates → Check for new releases*. With the switch off, the app makes no request.
- **Same approach as the trash purge** ([ADR 0013](0013-trash-purge-without-background-job.md)): the shell checks at launch and when the app returns to the foreground, never in the background, no WorkManager. Rule 12 (no background work) is unchanged.
- **At most once a week.** The time of each attempt is saved *before* the request, so a failed attempt (no network, timeout, unreadable answer) counts as a skipped one: nothing is shown and no retry happens before a week. A last attempt in the future (clock set back) makes the check due.
- **One request**: `GET https://api.github.com/repos/Bichoumac/Clean-Gallery/releases/latest`, read only for its `tag_name`. A generic client name (`clean-gallery-release-check`), no cookie, no identifier, nothing about the phone or the library, a 10 second timeout that really aborts the request (a timer closes the connection, also while the body stalls), and an answer capped at 256 KiB (a bigger one is skipped). **Redirects are not followed**: a 3xx is treated as skipped, so the request can never be sent on to another address, `http://` included; if the repository is renamed, GitHub answers 301 and every installed version stops being told about updates until its owner installs a new build: updating the repository constant only fixes new builds. GitHub sees the IP address and the time, like any web request.
- **Behind an interface**: `ReleaseChecker` in `lib/platform/`, `GithubReleaseChecker` (plain `dart:io`, no new dependency) in `lib/platform/android/`; tests use a fake. The page opened is built by the app from the tag (`AppLinks.release`), never taken from the answer. The browser is opened through the existing `PlatformBridge.openLink`; the installed version comes from `PlatformBridge.appVersion`.
- **Versions compared by their numbers** (`1.10.0` is newer than `1.9.0`), with an optional `v` prefix and build number; a pre-release tag or text that is not a version is never offered.
- **A version is offered once**: the version shown is saved (`dismissed_release`), whichever button is pressed; a later one is offered again.
- **F-Droid**: an F-Droid build may need the check removed (its policy on network use for updates); a build flavour is not part of this issue. The note is in [release.md](../release.md#f-droid).

## Alternatives considered

- **A background job** (WorkManager): checks while the app is closed, but adds a dependency, a service and background network work for a feature that only matters when the app is opened.
- **`package:http`**: already a transitive dependency of `flutter_map`, but a single `GET` does not need it.
- **Opening the `html_url` of the answer**: one less constant, but the app would open whatever the server sent.
- **On by default**: rejected, the app promised "nothing leaves your phone" and the user decides.

## Consequences

- `INTERNET` has a second use ([platform-android.md](../platform-android.md#permissions)); `PRIVACY.md` (French and English) says so.
- Settings gain three keys: `release_check_enabled`, `last_release_check`, `dismissed_release`.
- The GitHub API's unauthenticated limit (60 requests an hour per address) is far above one request a week.
