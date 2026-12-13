import 'package:clean_gallery/core/settings/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("Android's trash stays off until the device checks pass (item 10)", () {
    // Turning the flag on is an explicit change: this test changes with it
    // (see the device checks of issue #28).
    expect(systemTrashEnabled, isFalse);
  });
}
