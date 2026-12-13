/// The numbers of a release tag or app version (`v1.10.0`, `1.2.3+4`,
/// `1.2.0-beta.1`), or `null` when [text] is not a version.
///
/// Compares major, minor and patch only (missing parts are 0). A
/// pre-release suffix (`-beta.1`) is kept apart: a pre-release is never
/// offered as an update.
({List<int> numbers, bool preRelease})? parseVersion(String text) {
  final match = RegExp(
    r'^[vV]?(\d+)(?:\.(\d+))?(?:\.(\d+))?(-[0-9A-Za-z.-]+)?'
    r'(?:\+[0-9A-Za-z.-]+)?$',
  ).firstMatch(text.trim());
  if (match == null) return null;
  return (
    numbers: [
      for (var i = 1; i <= 3; i++) int.tryParse(match.group(i) ?? '0') ?? 0,
    ],
    preRelease: match.group(4) != null,
  );
}

/// Whether the release tagged [tag] is newer than the installed
/// [current] version. A tag or version that is not understood is never
/// newer, and neither is a pre-release.
bool isNewerRelease(String tag, String current) {
  final latest = parseVersion(tag);
  final installed = parseVersion(current);
  if (latest == null || installed == null || latest.preRelease) return false;
  for (var i = 0; i < 3; i++) {
    if (latest.numbers[i] != installed.numbers[i]) {
      return latest.numbers[i] > installed.numbers[i];
    }
  }
  return false;
}

/// [tag] without its `v` prefix, as shown to the user and stored.
String releaseVersionOf(String tag) =>
    tag.trim().replaceFirst(RegExp('^[vV]'), '');
