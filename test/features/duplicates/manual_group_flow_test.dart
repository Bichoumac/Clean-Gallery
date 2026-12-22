import 'dart:async';

import 'package:clean_gallery/core/database/app_database.dart';
import 'package:clean_gallery/core/database/media_index_repository.dart';
import 'package:clean_gallery/core/media/duplicates_tile.dart';
import 'package:clean_gallery/core/media/media_actions.dart';
import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/domain/album.dart';
import 'package:clean_gallery/domain/duplicate_group.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:clean_gallery/features/duplicates/duplicates_screen.dart';
import 'package:clean_gallery/features/viewer/group_strip.dart';
import 'package:clean_gallery/features/viewer/viewer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

/// Groups built by hand (issue #24), through the interface.
void main() {
  // A fixed hour of the day: photos "hours before now" would cross
  // midnight when the tests run in the first hours of the day.
  final today = DateTime.now();
  final now = DateTime(today.year, today.month, today.day, 12);

  // Four different photos, no duplicates: only manual groups can show.
  FakeMediaSource source() => FakeMediaSource(
    items: [
      for (var id = 1; id <= 4; id++)
        testItem(
          id,
          takenAt: now.subtract(Duration(hours: id)),
          sizeBytes: id,
        ),
    ],
  );

  /// Selects the photos at [indexes] and taps [action] in the More menu.
  Future<void> selectAndChoose(
    WidgetTester tester,
    List<int> indexes,
    String action,
  ) async {
    final thumbs = find.byType(MediaThumbnail);
    await tester.longPress(thumbs.at(indexes.first));
    await tester.pumpAndSettle();
    for (final i in indexes.skip(1)) {
      await tester.tap(thumbs.at(i));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  testApp('Compare groups the selection and opens it', (tester) async {
    await pumpTestApp(tester, media: source());
    expect(find.byType(DuplicatesTile), findsOneWidget);
    expect(find.text('Duplicates'), findsNothing);

    await selectAndChoose(tester, [0, 1], 'Compare');
    expect(find.byType(DuplicatesScreen), findsOneWidget);
    // The first item of the group is the one to keep.
    expect(find.text('Best'), findsOneWidget);
    expect(find.text('Move 1 to trash'), findsOneWidget);
    expect(find.text('Ungroup'), findsOneWidget);
    // Not an automatic group: no "Not duplicates".
    expect(find.text('Not duplicates'), findsNothing);

    // Trashing goes through the usual flow, with Undo; the group goes with
    // fewer than two items.
    await tester.tap(find.text('Move 1 to trash'));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);
    expect(find.text('Ungroup'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Ungroup'), findsOneWidget);
  });

  testApp('one item is not a group', (tester) async {
    await pumpTestApp(tester, media: source());
    await selectAndChoose(tester, [0], 'Compare');
    expect(find.text('Select at least two different items.'), findsOneWidget);
    expect(find.byType(DuplicatesScreen), findsNothing);
  });

  testApp('the selection is added to an existing group', (tester) async {
    await pumpTestApp(tester, media: source());
    await selectAndChoose(tester, [0, 1], 'Compare');
    await tester.pageBack();
    await tester.pumpAndSettle();

    // The group {1, 2} is one stack now: picking it picks both photos.
    await selectAndChoose(tester, [0, 1], 'Add to a group');
    expect(find.text('Add 3 items to a group'), findsOneWidget);
    expect(find.text('2 items'), findsOneWidget);
    await tester.tap(find.text('2 items'));
    await tester.pumpAndSettle();
    // Item 2 was already in it: one item is new.
    expect(find.text('1 item added to the group.'), findsOneWidget);

    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
    expect(find.text('Move 2 to trash'), findsOneWidget);
  });

  testApp('the selection starts a new group from the menu', (tester) async {
    await pumpTestApp(tester, media: source());
    await selectAndChoose(tester, [2, 3], 'Add to a group');
    await tester.tap(find.text('New group'));
    await tester.pumpAndSettle();
    expect(find.text('Group created.'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Move 1 to trash'), findsOneWidget);
  });

  testApp('two groups merge into one, an item in both counted once', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DuplicatesTile)),
    );
    final repository = container.read(manualGroupRepositoryProvider);
    // Photos 1 and 2, and 2 and 3: the union is 1, 2 and 3.
    await tester.runAsync(() async {
      await repository.create(['1', '2']);
      await repository.create(['2', '3']);
    });
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
    expect(find.text('Ungroup'), findsNWidgets(2));

    await tester.tap(find.byTooltip('Merge groups'));
    await tester.pumpAndSettle();
    final boxes = find.byType(CheckboxListTile);
    await tester.tap(boxes.at(0));
    await tester.pumpAndSettle();
    // One group is not enough.
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Merge 1 group'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(boxes.at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merge 2 groups'));
    await tester.pumpAndSettle();

    expect(find.text('Groups merged.'), findsOneWidget);
    expect(find.text('Ungroup'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    // Three photos, one to keep, two picked: photo 2 shows once.
    expect(find.text('Move 2 to trash'), findsOneWidget);
    expect(find.text('Best'), findsOneWidget);
  });

  testApp('Ungroup deletes the group, not the photos', (tester) async {
    await pumpTestApp(tester, media: source());
    await selectAndChoose(tester, [0, 1], 'Compare');
    await tester.tap(find.text('Ungroup'));
    await tester.pumpAndSettle();
    expect(find.text('No duplicates'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(MediaThumbnail), findsNWidgets(4));
  });

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp).first));

  /// Creates a manual group per list of ids, straight in the database.
  Future<List<int>> createGroups(
    WidgetTester tester,
    List<List<String>> groups,
  ) async {
    final repository = containerOf(tester).read(manualGroupRepositoryProvider);
    final ids = await tester.runAsync(
      () async => [for (final ids in groups) (await repository.create(ids))!],
    );
    await tester.pumpAndSettle();
    return ids!;
  }

  Future<int> groupCount(WidgetTester tester) async {
    final db = containerOf(tester).read(appDatabaseProvider);
    return (await tester.runAsync(() => db.select(db.manualGroups).get()))!
        .length;
  }

  testApp('Compare on the same photos reuses the group', (tester) async {
    await pumpTestApp(tester, media: source());
    await selectAndChoose(tester, [0, 1], 'Compare');
    expect(await groupCount(tester), 1);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // The same photos, picked in another order: no second group.
    // (The group is one stack in the grid: picking it picks both photos.)
    await selectAndChoose(tester, [0], 'Compare');
    expect(find.byType(DuplicatesScreen), findsOneWidget);
    expect(find.text('These photos are already in a group.'), findsOneWidget);
    expect(await groupCount(tester), 1);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // A superset is another group. The snackbar would cover the bar.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await selectAndChoose(tester, [0, 1], 'Compare');
    expect(await groupCount(tester), 2);
  });

  testApp('Ungroup can be undone', (tester) async {
    await pumpTestApp(tester, media: source());
    await selectAndChoose(tester, [0, 1], 'Compare');
    await tester.tap(find.text('Ungroup'));
    await tester.pumpAndSettle();
    expect(find.text('No duplicates'), findsOneWidget);
    expect(find.text('Group removed. Your photos are untouched.'), findsOne);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Ungroup'), findsOneWidget);
    expect(find.text('Move 1 to trash'), findsOneWidget);
  });

  testApp('a merge can be undone', (tester) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2'],
      ['3', '4'],
    ]);
    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Merge groups'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile).at(0));
    await tester.tap(find.byType(CheckboxListTile).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merge 2 groups'));
    await tester.pumpAndSettle();
    expect(find.text('Groups merged.'), findsOneWidget);
    expect(find.text('Ungroup'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Ungroup'), findsNWidgets(2));
  });

  testApp('a merge of photos marked "Not duplicates" says so', (tester) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2'],
      ['3', '4'],
    ]);
    await tester.runAsync(
      () =>
          containerOf(tester)
              .read(duplicateRepositoryProvider)
              .ignorePairs(['2', '3']),
    );
    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Merge groups'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile).at(0));
    await tester.tap(find.byType(CheckboxListTile).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merge 2 groups'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Groups merged. Some photos in it were marked '
        '\u201cNot duplicates\u201d.',
      ),
      findsOneWidget,
    );
    expect(find.text('Ungroup'), findsOneWidget);
  });

  testApp('adding photos marked "Not duplicates" says so and can be undone', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2'],
    ]);
    await tester.runAsync(
      () =>
          containerOf(tester)
              .read(duplicateRepositoryProvider)
              .ignorePairs(['2', '3']),
    );
    // Photo 3; the Duplicates tile holds a thumbnail first.
    await selectAndChoose(tester, [1], 'Add to a group');
    await tester.tap(find.text('2 items'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        '1 item added to the group. Some photos in it were marked '
        '\u201cNot duplicates\u201d.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
    expect(find.text('Move 1 to trash'), findsOneWidget);
  });

  testApp('Compare on photos marked "Not duplicates" says so, with Undo', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await tester.runAsync(
      () =>
          containerOf(tester)
              .read(duplicateRepositoryProvider)
              .ignorePairs(['1', '2']),
    );
    await selectAndChoose(tester, [0, 1], 'Compare');
    expect(
      find.text(
        'Group created. Some photos in it were marked '
        '\u201cNot duplicates\u201d.',
      ),
      findsOneWidget,
    );
    expect(find.text('Ungroup'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Ungroup'), findsNothing);
    expect(await groupCount(tester), 0);
  });

  testApp('a new group from the menu warns about "Not duplicates"', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await tester.runAsync(
      () =>
          containerOf(tester)
              .read(duplicateRepositoryProvider)
              .ignorePairs(['3', '4']),
    );
    await selectAndChoose(tester, [2, 3], 'Add to a group');
    await tester.tap(find.text('New group'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Group created. Some photos in it were marked '
        '\u201cNot duplicates\u201d.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(await groupCount(tester), 0);
  });

  testApp('a photo is removed from a manual group, and put back', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3'],
    ]);
    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
    expect(find.text('Move 2 to trash'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove from group').first);
    await tester.pumpAndSettle();
    expect(
      find.text('Removed from the group. The photo is untouched.'),
      findsOneWidget,
    );
    expect(find.text('Move 1 to trash'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Move 2 to trash'), findsOneWidget);
  });

  testApp('photos are split out of a manual group, and put back', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3', '4'],
    ]);
    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
    expect(find.text('Ungroup'), findsOneWidget);

    await tester.tap(find.text('Split'));
    await tester.pumpAndSettle();
    // The first two photos; each one ticked changes its tooltip.
    await tester.tap(find.byTooltip('Pick for the split').at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Pick for the split').at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Split 2 photos into a new group'));
    await tester.pumpAndSettle();
    expect(find.text('Ungroup'), findsNWidgets(2));
    expect(await groupCount(tester), 2);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Ungroup'), findsOneWidget);
    expect(await groupCount(tester), 1);
  });

  testApp('the viewer strip removes a photo from a manual group', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2'],
    ]);
    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Best'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pumpAndSettle();
    expect(await groupCount(tester), 0);
  });

  testApp('a new best is not picked for the trash after a remove', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3'],
    ]);
    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
    // Best 3; 1 and 2 are picked. Keep 1: only 2 stays picked.
    await tester.tap(find.byTooltip('Keep').first);
    await tester.pumpAndSettle();
    expect(find.text('Move 1 to trash'), findsOneWidget);

    // Remove the best: 2 becomes the best and must not stay picked.
    await tester.tap(find.byTooltip('Remove from group').first);
    await tester.pumpAndSettle();
    expect(find.text('Move 1 to trash'), findsOneWidget);
    await tester.tap(find.text('Move 1 to trash'));
    await tester.pumpAndSettle();
    expect(await containerOf(tester).read(trashedIdsProvider.future), {'1'});
  });

  testApp('the split button needs two photos and never all of them', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3'],
    ]);
    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Split'));
    await tester.pumpAndSettle();

    FilledButton button() => tester.widget<FilledButton>(
      find.ancestor(
        of: find.textContaining('Split ').last,
        matching: find.byType(FilledButton),
      ),
    );
    Future<void> pick(int index) async {
      final finder = find.byTooltip('Pick for the split').at(index);
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    expect(button().onPressed, isNull, reason: 'nothing ticked');
    // The trash scrim and tooltips are not used while splitting.
    expect(find.byTooltip('Select for the trash'), findsNothing);
    await pick(0);
    expect(button().onPressed, isNull, reason: 'one photo');
    await pick(0);
    expect(button().onPressed, isNotNull, reason: 'two of three');
    await pick(0);
    expect(button().onPressed, isNull, reason: 'all of them');
  });

  testApp('the viewer strip follows the database after a remove and Undo', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3'],
    ]);
    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Best'));
    await tester.pumpAndSettle();
    GroupStrip strip() => tester.widget<GroupStrip>(find.byType(GroupStrip));
    expect(strip().group.best.id, '3');

    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pumpAndSettle();
    // The best of 1 and 2 is 2, as the database says.
    expect(strip().group.items.map((i) => i.id), ['2', '1']);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(strip().group.items.map((i) => i.id), ['3', '1', '2']);
  });

  /// Opens the viewer on the manual group's Best, from the duplicates screen.
  Future<void> openViewerOnGroup(WidgetTester tester) async {
    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Best'));
    await tester.pumpAndSettle();
  }

  GroupStrip? strip(WidgetTester tester) =>
      tester.widgetList<GroupStrip>(find.byType(GroupStrip)).firstOrNull;

  for (final size in [3, 2]) {
    testApp('photos trashed from the strip of a group of $size stay in it', (
      tester,
    ) async {
      await pumpTestApp(tester, media: source());
      await createGroups(tester, [
        [for (var id = 1; id <= size; id++) '$id'],
      ]);
      await openViewerOnGroup(tester);
      expect(strip(tester)!.group.items, hasLength(size));

      await tester.tap(find.text('Trash').last);
      await tester.pumpAndSettle();
      // The trashed photo stays in the strip, dimmed, with its Undo.
      expect(strip(tester)!.group.items, hasLength(size));
      expect(strip(tester)!.onUndo, isNotNull);
    });
  }

  testApp('a removal does not put its group back on another photo', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3'],
    ]);
    // Photo 4 is in no group. Open the grid's photo 3 in the viewer.
    await tester.tap(find.byType(MediaThumbnail).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MediaThumbnail).at(2));
    await tester.pumpAndSettle();
    expect(strip(tester), isNotNull);
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pumpAndSettle();

    await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
    expect(strip(tester), isNull, reason: 'photo 4 is in no group');
    // The manual groups change (Undo of the removal): not for photo 4.
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(strip(tester), isNull);
    await tester.runAsync(
      () => containerOf(tester).read(mediaActionsProvider).trash([
        testItem(3, takenAt: now.subtract(const Duration(hours: 3))),
      ]),
    );
    await tester.pumpAndSettle();
    expect(strip(tester), isNull);
  });

  /// Opens the viewer on the grid's photo [index] once the stack is open.
  Future<void> openFromGrid(WidgetTester tester, int index) async {
    await tester.tap(find.byType(MediaThumbnail).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MediaThumbnail).at(index));
    await tester.pumpAndSettle();
  }

  MediaItem inStrip(WidgetTester tester, String id) =>
      strip(tester)!.group.items.firstWhere((i) => i.id == id);

  /// The app with an index whose reads can be held.
  Future<_GatedIndex> pumpGated(WidgetTester tester) async {
    late _GatedIndex gated;
    await pumpTestApp(
      tester,
      media: source(),
      overrides: [
        mediaIndexRepositoryProvider.overrideWith(
          (ref) => gated = _GatedIndex(
            ref.watch(appDatabaseProvider),
            screen: ref.watch(screenSizeProvider),
          ),
        ),
      ],
    );
    return gated;
  }

  testApp('a swipe during a reload is not overwritten by it', (tester) async {
    late _GatedIndex gated;
    await pumpTestApp(
      tester,
      media: source(),
      overrides: [
        mediaIndexRepositoryProvider.overrideWith(
          (ref) => gated = _GatedIndex(
            ref.watch(appDatabaseProvider),
            screen: ref.watch(screenSizeProvider),
          ),
        ),
      ],
    );
    await createGroups(tester, [
      ['1', '2', '3'],
    ]);
    await openFromGrid(tester, 2);
    expect(strip(tester), isNotNull);

    // The reload that follows the removal waits for the database...
    gated.gate = Completer<void>();
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pump();
    // ...the viewer swipes to photo 4, in no group...
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
    expect(strip(tester), isNull, reason: 'photo 4 is in no group');
    // ...and the late reload must not bring the group back.
    gated.gate!.complete();
    await tester.pumpAndSettle();
    expect(strip(tester), isNull);
  });

  testApp('restoring from the strip keeps the strip and the other photo', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2'],
    ]);
    await openFromGrid(tester, 0);
    await tester.tap(find.text('Trash').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trash').last);
    await tester.pumpAndSettle();
    expect(strip(tester)!.trashed, {'1', '2'});

    strip(tester)!.onRestore(inStrip(tester, '1'));
    await tester.pumpAndSettle();
    expect(strip(tester), isNotNull, reason: 'the strip stays');
    expect(strip(tester)!.group.items, hasLength(2));
    expect(strip(tester)!.trashed, {'2'});
    expect(strip(tester)!.onUndo, isNotNull);

    strip(tester)!.onRestore(inStrip(tester, '2'));
    await tester.pumpAndSettle();
    expect(strip(tester)!.trashed, isEmpty);
  });

  testApp('the strip does not take the trash of another group', (tester) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3'],
      ['2', '4'],
    ]);
    await openFromGrid(tester, 0);
    expect(strip(tester)!.group.items.map((i) => i.id).toSet(), {
      '1',
      '2',
      '3',
    });

    // Trash 3 from the strip, then open 2 and remove it from the group:
    // the group ends, and photo 2 shows its other group.
    strip(tester)!.onOpen(inStrip(tester, '3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trash').last);
    await tester.pumpAndSettle();
    strip(tester)!.onOpen(inStrip(tester, '2'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pumpAndSettle();

    expect(strip(tester)!.group.items.map((i) => i.id).toSet(), {'2', '4'});
    expect(strip(tester)!.trashed, isEmpty);
    expect(strip(tester)!.onUndo, isNull, reason: 'photo 3 is not in it');

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(strip(tester)!.group.items.map((i) => i.id).toSet(), {'2', '4'});
    expect(strip(tester)!.onUndo, isNull);
  });

  testApp('a photo trashed from the strip stays after another is removed', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3', '4'],
    ]);
    await openViewerOnGroup(tester);
    await tester.tap(find.text('Trash').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pumpAndSettle();
    // 4 is trashed (dimmed) and still in the strip; the removed one is out.
    final ids = strip(tester)!.group.items.map((i) => i.id).toList();
    expect(ids, contains('4'));
    expect(strip(tester)!.trashed, contains('4'));
    expect(ids, hasLength(3));
  });

  testApp('a trashed photo comes back to the strip after the group does', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3'],
    ]);
    await openViewerOnGroup(tester);
    await tester.tap(find.text('Trash').last);
    await tester.pumpAndSettle();
    // The group has two photos outside the trash; removing one ends it.
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pumpAndSettle();
    expect(strip(tester), isNull);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(strip(tester)!.group.items.map((i) => i.id), contains('3'));
    expect(strip(tester)!.trashed, contains('3'));
    expect(strip(tester)!.onUndo, isNotNull);
  });

  testApp('the strip best matches the database after a restore', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3', '4'],
    ]);
    await openViewerOnGroup(tester);
    expect(strip(tester)!.group.best.id, '4');
    await tester.tap(find.text('Trash').last); // the best, 4
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove from group')); // the next, 1
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Undo')); // the strip's: restore 4
    await tester.pumpAndSettle();
    expect(strip(tester)!.group.best.id, '4');
    expect(strip(tester)!.group.items.map((i) => i.id), ['4', '1', '2', '3']);
  });

  /// Opens the split mode of a manual group of four.
  Future<void> startSplit(WidgetTester tester) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3', '4'],
    ]);
    await tester.tap(find.byType(DuplicatesTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Split'));
    await tester.pumpAndSettle();
  }

  testApp('a ticked photo that left the group does not count for a split', (
    tester,
  ) async {
    await startSplit(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('Pick for the split').at(0));
      await tester.pumpAndSettle();
    }
    expect(find.text('Split 2 photos into a new group'), findsOneWidget);

    // One of the ticked photos leaves the group (another screen).
    final repository = containerOf(tester).read(manualGroupRepositoryProvider);
    final id = (await tester.runAsync(
      () async =>
          (await containerOf(tester)
                  .read(appDatabaseProvider)
                  .select(
                    containerOf(tester).read(appDatabaseProvider).manualGroups,
                  )
                  .get())
              .single
              .id,
    ))!;
    await tester.runAsync(() => repository.removeItem(id, 4));
    await tester.pumpAndSettle();
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.textContaining('Split ').last,
        matching: find.byType(FilledButton),
      ),
    );
    // One ticked photo is left; counting the one that left would enable it.
    expect(button.onPressed, isNull, reason: 'one ticked photo is left');
  });

  testApp('split mode shows no trash dimming', (tester) async {
    await startSplit(tester);
    final scrim = Theme.of(tester.element(find.byType(Scaffold).first))
        .colorScheme
        .scrim
        .withValues(alpha: 0.35);
    final dimming = find.byWidgetPredicate(
      (w) => w is ColoredBox && w.color == scrim,
    );
    await tester.tap(find.byTooltip('Pick for the split').at(0));
    await tester.pumpAndSettle();
    expect(dimming, findsNothing);
  });

  testApp('the strip does not come back with a deleted group', (tester) async {
    final gated = await pumpGated(tester);
    await createGroups(tester, [
      ['1', '2'],
    ]);
    await openFromGrid(tester, 0);
    expect(strip(tester), isNotNull);

    // The groups are recomputed slowly: the old ones are still around.
    gated.groupsGate = Completer<void>();
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pump();
    await tester.pump();
    expect(strip(tester), isNull, reason: 'the group is deleted');
    gated.groupsGate!.complete();
    await tester.pumpAndSettle();
    expect(strip(tester), isNull);
  });

  testApp('a group of two keeps its strip when another group changes', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    final ids = await createGroups(tester, [
      ['1', '2'],
      ['3', '4'],
    ]);
    await openFromGrid(tester, 0);
    await tester.tap(find.text('Trash').last);
    await tester.pumpAndSettle();
    expect(strip(tester)!.trashed, hasLength(1));

    // Another group changes: this strip stays, its trashed photo restorable.
    final repository = containerOf(tester).read(manualGroupRepositoryProvider);
    await tester.runAsync(() => repository.add(ids.last, ['1']));
    await tester.pumpAndSettle();
    expect(strip(tester), isNotNull);
    expect(strip(tester)!.trashed, hasLength(1));
    expect(strip(tester)!.onUndo, isNotNull);
  });

  testApp('a group of two comes back with its marks after a removal and Undo', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2'],
    ]);
    await openFromGrid(tester, 0);
    await tester.tap(find.text('Trash').last); // photo 1
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove from group')); // photo 2
    await tester.pumpAndSettle();
    expect(strip(tester), isNull, reason: 'the group is deleted');

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(strip(tester), isNotNull);
    expect(strip(tester)!.trashed, {'1'});
    expect(strip(tester)!.onUndo, isNotNull);
  });

  testApp('a late reload does not show on a photo reached again', (
    tester,
  ) async {
    final gated = await pumpGated(tester);
    await createGroups(tester, [
      ['1', '2', '3'],
      ['2', '4'],
    ]);
    await openFromGrid(tester, 2); // photo 3, strip of the first group
    gated.gate = Completer<void>();
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pump();
    // Photo 4 (the second group), then photo 3 again (in no group now).
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
    // Above the snackbar.
    await tester.dragFrom(const Offset(40, 200), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(strip(tester), isNull, reason: 'photo 3 is in no group');
    gated.gate!.complete();
    await tester.pumpAndSettle();
    expect(strip(tester), isNull);
  });

  testApp('the marks of a group do not undo a photo of another group', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3'],
      ['2', '4'],
    ]);
    await openFromGrid(tester, 0);
    strip(tester)!.onOpen(inStrip(tester, '3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trash').last); // photo 3, of the first group
    await tester.pumpAndSettle();
    strip(tester)!.onOpen(inStrip(tester, '2'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove from group')); // first group ends
    await tester.pumpAndSettle();
    expect(strip(tester)!.group.items.map((i) => i.id).toSet(), {'2', '4'});

    // Trash photo 4 in the second group's strip, then Undo it: photo 3 stays
    // in the trash.
    strip(tester)!.onOpen(inStrip(tester, '4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trash').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(await containerOf(tester).read(trashedIdsProvider.future), {'3'});
    // Nothing of the first group's trash is left to undo in this strip.
    expect(strip(tester)!.onUndo, isNull);
  });

  testApp('a deleted group with two photos trashed from it leaves the strip', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3', '4'],
    ]);
    await openFromGrid(tester, 0);
    strip(tester)!.onOpen(inStrip(tester, '4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trash').last);
    await tester.pumpAndSettle();
    strip(tester)!.onOpen(inStrip(tester, '1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trash').last);
    await tester.pumpAndSettle();
    strip(tester)!.onOpen(inStrip(tester, '2'));
    await tester.pumpAndSettle();
    // Only photo 3 is left outside the trash: the group row is deleted.
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pumpAndSettle();
    expect(strip(tester), isNull, reason: 'the group is deleted');

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(strip(tester), isNotNull);
    expect(strip(tester)!.trashed, {'4', '1'});
    expect(strip(tester)!.onUndo, isNotNull);
  });

  testApp('a reload running before a swipe does not show on the new photo', (
    tester,
  ) async {
    final gated = await pumpGated(tester);
    await createGroups(tester, [
      ['1', '2'],
    ]);
    await openFromGrid(tester, 1); // photo 2
    gated.groupsGate = Completer<void>();
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pump();
    await tester.drag(find.byType(PageView), const Offset(-400, 0));
    await tester.pumpAndSettle();
    gated.groupsGate!.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(strip(tester), isNull, reason: 'photo 3 is in no group');
  });

  testApp('a reload of a group that stays does not show after a swipe', (
    tester,
  ) async {
    final gated = await pumpGated(tester);
    await createGroups(tester, [
      ['1', '2', '3'],
    ]);
    await openFromGrid(tester, 2); // photo 3
    gated
      ..gate = Completer<void>()
      ..groupsGate = Completer<void>();
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pump();
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
    // The read ends first, while the groups are still held.
    gated.gate!.complete();
    await tester.pumpAndSettle();
    expect(strip(tester), isNull, reason: 'photo 4 is in no group');
    gated.groupsGate!.complete();
    await tester.pumpAndSettle();
    expect(strip(tester), isNull);
  });

  /// The action bar's trash button, not the strip's.
  final barTrash = find.descendant(
    of: find.byKey(viewerActionBarKey),
    matching: find.byIcon(Icons.delete_outline_rounded),
  );

  testApp('a trash from the action bar that lands on a photo of the strip '
      'keeps the strip and its Keep mark', (tester) async {
    await pumpTestApp(tester, media: source());
    await createGroups(tester, [
      ['1', '2', '3'],
    ]);
    await openFromGrid(tester, 0);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(strip(tester)!.kept, {'1'});

    // Photo 2 is shown: trashing it shows photo 3, which is in the strip.
    await tester.tap(barTrash);
    await tester.pumpAndSettle();
    expect(strip(tester), isNotNull);
    expect(strip(tester)!.kept, {'1'});
  });

  testApp('a reload running before a trash from the action bar does not show '
      'on the next photo', (tester) async {
    final gated = await pumpGated(tester);
    await createGroups(tester, [
      ['1', '2', '3'],
    ]);
    await openFromGrid(tester, 2); // photo 3
    gated
      ..gate = Completer<void>()
      ..groupsGate = Completer<void>();
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pump();
    // Photo 3 goes to the trash: photo 4, in no group, is shown.
    await tester.tap(barTrash);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    // The read ends first, while the groups are still held.
    gated.gate!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(strip(tester), isNull, reason: 'photo 4 is in no group');
    gated.groupsGate!.complete();
    await tester.pumpAndSettle();
    expect(strip(tester), isNull);
  });

  testApp('a change of the manual groups while the groups recompute after a '
      'trash from the action bar does not bring the old group onto the next '
      'photo', (tester) async {
    final gated = await pumpGated(tester);
    await createGroups(tester, [
      ['1', '2', '3'],
    ]);
    await openFromGrid(tester, 2); // photo 3
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pumpAndSettle();
    gated.groupsGate = Completer<void>();
    await tester.tap(barTrash);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Another change of the manual groups, before the lookup for photo 4.
    await tester.runAsync(
      () =>
          containerOf(tester)
              .read(manualGroupRepositoryProvider)
              .create(['2', '3']),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(strip(tester), isNull, reason: 'photo 4 is in no group');
    gated.groupsGate!.complete();
    await tester.pumpAndSettle();
    expect(strip(tester), isNull);
  });

  testApp('a groups read that fails does not bring a deleted group back', (
    tester,
  ) async {
    final gated = await pumpGated(tester);
    await createGroups(tester, [
      ['1', '2'],
    ]);
    await openFromGrid(tester, 0);
    gated.failGroups = true;
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pumpAndSettle();
    expect(strip(tester), isNull);
    await tester.drag(find.byType(PageView), const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect(strip(tester), isNull, reason: 'no stale group on photo 2');
  });

  testApp('an Undo after a failed read and a swipe shows no old strip', (
    tester,
  ) async {
    final gated = await pumpGated(tester);
    await createGroups(tester, [
      ['1', '2'],
    ]);
    await openFromGrid(tester, 0);
    gated.failGroups = true;
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pumpAndSettle();
    // Photo 2, then photo 3: in no group.
    await tester.drag(find.byType(PageView), const Offset(-400, 0));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PageView), const Offset(-400, 0));
    await tester.pumpAndSettle();
    // The groups can be read again (a trash change makes them recompute)...
    gated.failGroups = false;
    await tester.runAsync(
      () => containerOf(tester).read(mediaActionsProvider).trash([
        testItem(4, takenAt: now.subtract(const Duration(hours: 4))),
      ]),
    );
    await tester.pumpAndSettle();
    // ...and the removal is undone.
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(strip(tester), isNull, reason: 'photo 3 is in no group');
  });

  testApp('a trashed photo that left the group is not added back', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    final ids = await createGroups(tester, [
      ['1', '2', '3'],
    ]);
    await openFromGrid(tester, 0);
    strip(tester)!.onOpen(inStrip(tester, '3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trash').last);
    await tester.pumpAndSettle();
    expect(strip(tester)!.group.items, hasLength(3));

    // Photo 3 leaves the group (another screen) while it is in the trash:
    // the row stays, and the strip must not list it any more.
    final repository = containerOf(tester).read(manualGroupRepositoryProvider);
    await tester.runAsync(() => repository.removeItem(ids.single, 3));
    await tester.pumpAndSettle();
    expect(strip(tester)!.group.items.map((i) => i.id).toSet(), {'1', '2'});
  });

  testApp('a swipe while the groups recompute does not show a deleted group', (
    tester,
  ) async {
    final gated = await pumpGated(tester);
    await createGroups(tester, [
      ['1', '2'],
    ]);
    await openFromGrid(tester, 0);
    gated.groupsGate = Completer<void>();
    await tester.tap(find.byTooltip('Remove from group'));
    await tester.pump();
    await tester.drag(find.byType(PageView), const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect(strip(tester), isNull, reason: 'the old groups are stale');
    gated.groupsGate!.complete();
    await tester.pumpAndSettle();
    expect(strip(tester), isNull, reason: 'photo 2 is in no group now');
  });
}

/// An index whose read of one manual group can be held, to test what a
/// reload does when the viewer moves meanwhile.
final class _GatedIndex extends MediaIndexRepository {
  // The base class takes its database as a private positional parameter.
  // ignore: use_super_parameters
  _GatedIndex(AppDatabase db, {super.screen}) : super(db);

  /// While set, [manualGroupMembers] waits for it.
  Completer<void>? gate;

  /// While set, [duplicateGroups] waits for it.
  Completer<void>? groupsGate;

  /// Whether [duplicateGroups] fails.
  bool failGroups = false;

  @override
  Future<List<DuplicateGroup>> duplicateGroups(MediaSelection selection) async {
    await groupsGate?.future;
    if (failGroups) throw StateError('groups cannot be read');
    return await super.duplicateGroups(selection);
  }

  @override
  Future<({List<MediaItem> visible, Set<String> members})?> manualGroupMembers(
    int groupId,
  ) async {
    await gate?.future;
    return await super.manualGroupMembers(groupId);
  }
}
