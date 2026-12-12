import 'package:clean_gallery/core/media/duplicates_tile.dart';
import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/features/duplicates/duplicates_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

/// Groups built by hand (issue #24), through the interface.
void main() {
  final now = DateTime.now();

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

    await selectAndChoose(tester, [1, 2], 'Add to a group');
    expect(find.text('Add 2 items to a group'), findsOneWidget);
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
}
