import 'package:clean_gallery/domain/album.dart';
import 'package:clean_gallery/features/library/sort_filter_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

/// Days around a clock change have 23 or 25 hours. Only tells anything in a
/// time zone that has them: `TZ=Europe/Paris flutter test …`.
void main() {
  test('the day before is the day before, all year', () {
    for (var i = 1; i <= 366; i++) {
      final day = DateTime(2026, 1, i);
      final before = dayBefore(day);
      expect((before.month, before.day), () {
        final utc = DateTime.utc(2026, 1, i - 1);
        return (utc.month, utc.day);
      }());
      expect(before.hour, 0);
    }
  });

  test('"Last 7 days" and "Last 30 days" have 7 and 30 days, all year', () {
    int days(DateFilter range) =>
        DateTime.utc(range.end!.year, range.end!.month, range.end!.day)
            .difference(
              DateTime.utc(
                range.start!.year,
                range.start!.month,
                range.start!.day,
              ),
            )
            .inDays;
    for (var i = 1; i <= 366; i++) {
      final now = DateTime(2026, 1, i, 9);
      expect(days(datePresetRange(DatePreset.last7Days, now)), 7);
      expect(days(datePresetRange(DatePreset.last30Days, now)), 30);
    }
  });
}
