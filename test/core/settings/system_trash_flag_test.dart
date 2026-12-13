import 'package:clean_gallery/core/settings/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    "Android's trash is switched on (device checks confirmed 2026-12-13)",
    () {
      expect(systemTrashEnabled, isTrue);
    },
  );

  test("a fresh install defaults to Android's trash", () {
    expect(const AppSettings().trashDestination, TrashDestination.system);
  });
}
