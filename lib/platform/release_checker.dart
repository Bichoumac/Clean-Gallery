/// Finds the latest release of the project on the site where its releases
/// are published.
///
/// The only network use outside the map tiles, and only when the user
/// turned the weekly check on in Settings (ADR 0036). The Android
/// implementation lives in `platform/android/`; tests use a fake.
abstract interface class ReleaseChecker {
  /// Tag of the latest published release (for example `v1.2.0`), or
  /// `null` when there is none.
  ///
  /// Requests that tag only: no media, no metadata, no identifier. Throws
  /// when the network is unavailable, slow, or the answer is not
  /// understood; callers treat that as "check skipped".
  Future<String?> latestReleaseTag();
}
