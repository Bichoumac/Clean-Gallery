import 'package:clean_gallery/core/media/duplicates.dart';
import 'package:clean_gallery/core/media/duplicates_tile.dart';
import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/settings/settings_controller.dart';
import 'package:clean_gallery/domain/album.dart';
import 'package:clean_gallery/domain/duplicate_group.dart';
import 'package:clean_gallery/features/stats/storage_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

/// Manual groups that overlap other groups (issue #24 review): what
/// "Clean all groups" trashes, what the shared lists keep, merge ticks.
void main() {
  // A fixed hour of the day: photos "hours before now" would cross
  // midnight when the tests run in the first hours of the day.
  final today = DateTime.now();
  final now = DateTime(today.year, today.month, today.day, 12);

  // 1 (a favorite, the best) and 2 are identical copies; 3 and 4 are on
  // their own.
  FakeMediaSource source() => FakeMediaSource(
    items: [
      testItem(1, takenAt: now, sizeBytes: 2000, isFavorite: true),
      testItem(
        2,
        takenAt: now.subtract(const Duration(hours: 1)),
        sizeBytes: 2000,
      ),
      testItem(
        3,
        takenAt: now.subtract(const Duration(hours: 2)),
        sizeBytes: 900,
      ),
      testItem(
        4,
        takenAt: now.subtract(const Duration(hours: 3)),
        sizeBytes: 800,
      ),
    ],
  )..hashes.addAll({'1': 'same', '2': 'same'});

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp).first));

  Future<List<int?>> createGroups(
    WidgetTester tester,
    List<List<String>> groups,
  ) async {
    final repository = containerOf(tester).read(manualGroupRepositoryProvider);
    final ids = await tester.runAsync(
      () async => [for (final ids in groups) await repository.create(ids)],
    );
    await tester.pumpAndSettle();
    return ids!;
  }

  Future<void> openDuplicates(WidgetTester tester) async {
    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
  }

  testApp('Clean all keeps the best of every group it shows', (tester) async {
    await pumpTestApp(tester, media: source());
    // The best of the manual group is 2, an extra of the copies {1, 2}.
    await createGroups(tester, [
      ['2', '3'],
    ]);
    // Only 3 is an extra everywhere: the tile counts it alone.
    expect(find.textContaining('1 item to review'), findsOneWidget);

    await openDuplicates(tester);
    await tester.tap(find.text('Clean all groups'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Move 1 item'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Move to trash'));
    await tester.pumpAndSettle();
    expect(await containerOf(tester).read(trashedIdsProvider.future), {'3'});
  });

  testApp('two manual groups of the same items never trash them all', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    // Both get the same best (3, the larger file); 4 is an extra of both, and 2
    // is the extra copy of the identical pair.
    await createGroups(tester, [
      ['3', '4'],
      ['4', '3'],
    ]);
    await openDuplicates(tester);
    await tester.tap(find.text('Clean all groups'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Move to trash'));
    await tester.pumpAndSettle();
    expect(await containerOf(tester).read(trashedIdsProvider.future), {
      '2',
      '4',
    });
  });

  testApp('a manual group covering a group leaves Stats alone', (tester) async {
    await pumpTestApp(tester, media: source());
    List<String> shownIds() => tester
        .widgetList<MediaThumbnail>(find.byType(MediaThumbnail))
        .map((t) => t.item.id)
        .toList();
    expect(shownIds(), ['1', '3', '4']);
    StorageSummary summary(List<DuplicateGroup> groups) => summarize(
      totals: (photos: 4, photoBytes: 4000, videos: 0, videoBytes: 0),
      groups: groups,
      trashed: const [],
    );
    final scope = duplicateGroupsProvider(duplicateScope(MediaSelection.all));
    expect(
      summary(await containerOf(tester).read(scope.future)).exact.count,
      1,
    );

    // The manual group holds both copies.
    await createGroups(tester, [
      ['1', '2', '3'],
    ]);
    // The manual group stacks the third photo with the copies' stack.
    expect(shownIds(), ['1', '4']);
    final groups = await containerOf(tester).read(scope.future);
    expect(groups.any((g) => g.isManual), isTrue);
    expect(summary(groups).exact.count, 1);

    // The screen and the tile show the manual group instead of the copies.
    await openDuplicates(tester);
    expect(find.text('Identical copies'), findsNothing);
    expect(find.text('Ungroup'), findsOneWidget);
  });

  testApp('a ticked group that is gone no longer counts for a merge', (
    tester,
  ) async {
    // No identical pair here: only the two manual groups are listed.
    await pumpTestApp(tester, media: source()..hashes.clear());
    final ids = await createGroups(tester, [
      ['1', '3'],
      ['2', '4'],
    ]);
    await openDuplicates(tester);
    await tester.tap(find.byTooltip('Merge groups'));
    await tester.pumpAndSettle();
    // While merging, the buttons that change the groups are off.
    final ungroup = tester.widgetList<TextButton>(
      find.widgetWithText(TextButton, 'Ungroup'),
    );
    expect(ungroup.map((b) => b.onPressed), everyElement(isNull));

    final boxes = find.byType(CheckboxListTile);
    await tester.tap(boxes.at(0));
    await tester.tap(boxes.at(1));
    await tester.pumpAndSettle();
    expect(find.text('Merge 2 groups'), findsOneWidget);

    // One of them is deleted meanwhile (another screen, a merge).
    await tester.runAsync(
      () =>
          containerOf(tester)
              .read(manualGroupRepositoryProvider)
              .delete(ids.first!),
    );
    await tester.pumpAndSettle();
    // One group is left: nothing to merge, so the mode ends by itself.
    expect(find.text('Merge 2 groups'), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Ungroup'))
          .onPressed,
      isNotNull,
    );
  });

  testApp('the period chip is hidden on the Manual chip', (tester) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['3', '4'],
    ]);
    await containerOf(tester)
        .read(appSettingsControllerProvider.notifier)
        .setDuplicatePeriod(DateFilter(start: DateTime(2000)));
    await tester.pumpAndSettle();
    await openDuplicates(tester);
    expect(find.textContaining('Period: '), findsOneWidget);
    await tester.tap(find.textContaining('Manual · '));
    await tester.pumpAndSettle();
    expect(find.textContaining('Period: '), findsNothing);
  });
}
