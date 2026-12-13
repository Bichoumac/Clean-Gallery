import 'dart:async';

import 'package:clean_gallery/core/database/app_database.dart';
import 'package:clean_gallery/core/database/trash_repository.dart';
import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/domain/trashed_item.dart';
import 'package:clean_gallery/features/trash/trash_screen.dart';
import 'package:clean_gallery/features/viewer/viewer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

/// The Trash behaves like a regular album (issue #26): a tap opens the viewer,
/// which browses the trash only; a long press selects.
void main() {
  final now = DateTime.now();

  /// Items 1 to 5; 1, 2 and 3 are trashed, 3 last, so the Trash lists them
  /// as 3, 2, 1 and the library keeps 4 and 5.
  FakeMediaSource source() => FakeMediaSource(
    items: [
      for (var id = 1; id <= 5; id++)
        testItem(id, takenAt: now.subtract(Duration(minutes: id))),
    ],
  );

  Future<AppDatabase> trashed(
    List<int> ids, {
    Duration age = Duration.zero,
  }) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    for (final (i, id) in ids.indexed) {
      await TrashRepository(db).trash(
        [testItem(id)],
        retentionDays: 30,
        now: now.subtract(age + Duration(minutes: ids.length - i)),
      );
    }
    return db;
  }

  Future<void> openTrash(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Albums'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    expect(find.byType(TrashScreen), findsOneWidget);
  }

  List<String> shownIds(WidgetTester tester) => tester
      .widgetList<MediaThumbnail>(find.byType(MediaThumbnail))
      .map((t) => t.item.id)
      .toList();

  /// Opens the Trash, then the item at [index] in the viewer.
  Future<void> openViewer(
    WidgetTester tester, {
    List<int> ids = const [1, 2, 3],
    int index = 0,
    FakePlatformBridge? bridge,
    Duration age = Duration.zero,
  }) async {
    final db = await trashed(ids, age: age);
    await pumpTestApp(tester, media: source(), database: db, bridge: bridge);
    await openTrash(tester);
    await tester.tap(find.byType(MediaThumbnail).at(index));
    await tester.pumpAndSettle();
    expect(find.byType(ViewerScreen), findsOneWidget);
  }

  group('grid', () {
    testApp('a tap opens the viewer on that item', (tester) async {
      final db = await trashed([1, 2, 3]);
      await pumpTestApp(tester, media: source(), database: db);
      await openTrash(tester);
      expect(shownIds(tester), ['3', '2', '1']);

      await tester.tap(find.byType(MediaThumbnail).at(1));
      await tester.pumpAndSettle();
      expect(find.byType(ViewerScreen), findsOneWidget);
      expect(find.text('IMG_2.jpg'), findsOneWidget);
      // Nothing was selected.
      expect(find.text('1 selected'), findsNothing);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(TrashScreen), findsOneWidget);
      expect(find.byType(ViewerScreen), findsNothing);
    });

    testApp('a long press selects, then taps toggle the selection', (
      tester,
    ) async {
      final db = await trashed([1, 2, 3]);
      await pumpTestApp(tester, media: source(), database: db);
      await openTrash(tester);

      await tester.longPress(find.byType(MediaThumbnail).at(0));
      await tester.pumpAndSettle();
      expect(find.byType(ViewerScreen), findsNothing);
      expect(find.text('1 selected'), findsOneWidget);
      expect(find.byTooltip('Restore'), findsOneWidget);
      expect(find.byTooltip('Delete for good'), findsOneWidget);

      // In selection mode a tap toggles instead of opening.
      await tester.tap(find.byType(MediaThumbnail).at(1));
      await tester.pumpAndSettle();
      expect(find.byType(ViewerScreen), findsNothing);
      expect(find.text('2 selected'), findsOneWidget);

      await tester.tap(find.byType(MediaThumbnail).at(1));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);

      // Deselecting the last item leaves selection mode: taps open again.
      await tester.tap(find.byType(MediaThumbnail).at(0));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsNothing);
      await tester.tap(find.byType(MediaThumbnail).at(0));
      await tester.pumpAndSettle();
      expect(find.byType(ViewerScreen), findsOneWidget);
    });

    testApp('Empty trash still works', (tester) async {
      final bridge = FakePlatformBridge();
      final db = await trashed([1, 2]);
      await pumpTestApp(tester, media: source(), database: db, bridge: bridge);
      await openTrash(tester);
      await tester.tap(find.text('Empty trash'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(bridge.deleteRequests, [
        ['2', '1'],
      ]);
      expect(find.text('Nothing to throw away'), findsOneWidget);
    });
  });

  group('viewer opened from the Trash', () {
    testApp('Restore of an item that left the trash while the viewer still '
        'shows it says so, not "Nothing was restored" (item 5)', (
      tester,
    ) async {
      TrashedItem entry(int id) => TrashedItem(
        item: testItem(id),
        trashedAt: now.subtract(Duration(minutes: id)),
        expiresAt: now.add(const Duration(days: 30)),
        originalFolder: 'Camera',
      );
      final entries = StreamController<List<TrashedItem>>();
      addTearDown(entries.close);
      await pumpTestApp(
        tester,
        media: source(),
        overrides: [trashItemsProvider.overrideWith((ref) => entries.stream)],
      );
      entries.add([entry(3), entry(2), entry(1)]);
      await tester.pumpAndSettle();
      await openTrash(tester);
      await tester.tap(find.byType(MediaThumbnail).first);
      await tester.pumpAndSettle();
      expect(find.text('IMG_3.jpg'), findsOneWidget);

      // The entry leaves (a purge, an outside restore) and the providers
      // know, a moment before the viewer draws the list again.
      entries.add([entry(2), entry(1)]);
      await tester.idle();
      await tester.tap(find.byTooltip('Restore'));
      await tester.pumpAndSettle();

      expect(find.text('Nothing was restored.'), findsNothing);
      expect(find.text('This item is no longer in the Trash.'), findsOneWidget);
    });

    testApp('offers Restore and Delete for good, not share, edit or trash', (
      tester,
    ) async {
      await openViewer(tester);
      expect(find.byTooltip('Restore'), findsOneWidget);
      expect(find.byTooltip('Delete for good'), findsOneWidget);
      expect(find.byTooltip('Details'), findsOneWidget);
      expect(find.byTooltip('Add to favorites'), findsOneWidget);
      expect(find.byTooltip('Add to album'), findsOneWidget);
      expect(find.byTooltip('Share'), findsNothing);
      expect(find.byTooltip('Edit'), findsNothing);
      expect(find.byTooltip('Move to trash'), findsNothing);
      expect(find.byTooltip('Scan a document'), findsNothing);
    });

    testApp('swiping moves through trash items only', (tester) async {
      await openViewer(tester);
      expect(find.text('IMG_3.jpg'), findsOneWidget);

      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('IMG_2.jpg'), findsOneWidget);

      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('IMG_1.jpg'), findsOneWidget);

      // The end of the trash: the library's items 4 and 5 never show.
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('IMG_1.jpg'), findsOneWidget);
      expect(find.text('IMG_4.jpg'), findsNothing);

      await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('IMG_2.jpg'), findsOneWidget);
    });

    testApp('the details panel shows the days left', (tester) async {
      await openViewer(tester, age: const Duration(days: 5));
      await tester.tap(find.byTooltip('Details'));
      await tester.pumpAndSettle();
      expect(find.text('25 days left before deletion'), findsOneWidget);
    });

    testApp('Restore takes the item out of the trash and shows the next', (
      tester,
    ) async {
      await openViewer(tester, index: 1);
      expect(find.text('IMG_2.jpg'), findsOneWidget);

      await tester.tap(find.byTooltip('Restore'));
      await tester.pumpAndSettle();

      // Still in the viewer, on the next trash item, with a confirmation.
      expect(find.byType(ViewerScreen), findsOneWidget);
      expect(find.text('IMG_1.jpg'), findsOneWidget);
      expect(find.text('Restored'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(shownIds(tester), ['3', '1']);
    });

    testApp('an earlier item leaving the trash keeps the item shown', (
      tester,
    ) async {
      final db = await trashed([1, 2, 3]);
      await pumpTestApp(tester, media: source(), database: db);
      await openTrash(tester);
      // The trash lists 3, 2, 1: open the middle one.
      await tester.tap(find.byType(MediaThumbnail).at(1));
      await tester.pumpAndSettle();
      expect(find.text('IMG_2.jpg'), findsOneWidget);

      // The first one is purged while the viewer is open.
      await TrashRepository(db).forget(['3']);
      await tester.pumpAndSettle();

      expect(find.byType(ViewerScreen), findsOneWidget);
      expect(find.text('IMG_2.jpg'), findsOneWidget);
      expect(find.text('IMG_1.jpg'), findsNothing);

      // Swiping still reaches the item after it.
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('IMG_1.jpg'), findsOneWidget);
    });

    testApp('Restore on the last item shows the previous one', (tester) async {
      await openViewer(tester, index: 2);
      expect(find.text('IMG_1.jpg'), findsOneWidget);

      await tester.tap(find.byTooltip('Restore'));
      await tester.pumpAndSettle();
      expect(find.byType(ViewerScreen), findsOneWidget);
      expect(find.text('IMG_2.jpg'), findsOneWidget);
    });

    testApp('Restore on the only item closes the viewer', (tester) async {
      await openViewer(tester, ids: [1]);
      await tester.tap(find.byTooltip('Restore'));
      await tester.pumpAndSettle();
      expect(find.byType(ViewerScreen), findsNothing);
      expect(find.text('Nothing to throw away'), findsOneWidget);
    });

    testApp('Delete for good asks first, then moves on', (tester) async {
      final bridge = FakePlatformBridge();
      await openViewer(tester, bridge: bridge);
      expect(find.text('IMG_3.jpg'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete for good'));
      await tester.pumpAndSettle();
      expect(find.text('Delete 1 item for good?'), findsOneWidget);
      expect(bridge.deleteRequests, isEmpty);

      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(bridge.deleteRequests, [
        ['3'],
      ]);
      // On to the next trash item; no Undo is offered.
      expect(find.byType(ViewerScreen), findsOneWidget);
      expect(find.text('IMG_2.jpg'), findsOneWidget);
      expect(find.text('IMG_3.jpg'), findsNothing);
      expect(find.text('Undo'), findsNothing);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(shownIds(tester), ['2', '1']);
    });

    testApp('cancelling the confirmation keeps the item', (tester) async {
      final bridge = FakePlatformBridge();
      await openViewer(tester, bridge: bridge);
      await tester.tap(find.byTooltip('Delete for good'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(bridge.deleteRequests, isEmpty);
      expect(find.text('IMG_3.jpg'), findsOneWidget);
    });

    testApp('a declined system prompt keeps the item', (tester) async {
      final bridge = FakePlatformBridge()..acceptRequests = false;
      await openViewer(tester, bridge: bridge);
      await tester.tap(find.byTooltip('Delete for good'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing was deleted.'), findsOneWidget);
      expect(find.text('IMG_3.jpg'), findsOneWidget);
    });

    testApp('Delete for good on the last item closes the viewer', (
      tester,
    ) async {
      final bridge = FakePlatformBridge();
      await openViewer(tester, ids: [1], bridge: bridge);
      await tester.tap(find.byTooltip('Delete for good'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.byType(ViewerScreen), findsNothing);
      expect(find.text('Nothing to throw away'), findsOneWidget);
    });
  });

  group('Restore and robustness', () {
    testApp('Restore from the viewer touches no file; the item is back', (
      tester,
    ) async {
      final bridge = FakePlatformBridge();
      final db = await trashed([1, 2, 3]);
      await pumpTestApp(tester, media: source(), database: db, bridge: bridge);
      expect(shownIds(tester), ['4', '5']);
      await openTrash(tester);
      await tester.tap(find.byType(MediaThumbnail).at(0));
      await tester.pumpAndSettle();
      expect(find.text('IMG_3.jpg'), findsOneWidget);

      await tester.tap(find.byTooltip('Restore'));
      await tester.pumpAndSettle();
      expect(bridge.deleteRequests, isEmpty);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(shownIds(tester), ['2', '1']);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Camera'));
      await tester.pumpAndSettle();
      expect(shownIds(tester), ['3', '4', '5']);
      expect(bridge.deleteRequests, isEmpty);
    });

    testApp('Restore from the selection touches no file; the items are back', (
      tester,
    ) async {
      final bridge = FakePlatformBridge();
      final db = await trashed([1, 2, 3]);
      await pumpTestApp(tester, media: source(), database: db, bridge: bridge);
      await openTrash(tester);
      await tester.longPress(find.byType(MediaThumbnail).at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MediaThumbnail).at(2));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Restore'));
      await tester.pumpAndSettle();
      expect(bridge.deleteRequests, isEmpty);
      expect(shownIds(tester), ['2']);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Camera'));
      await tester.pumpAndSettle();
      expect(shownIds(tester), ['1', '3', '4', '5']);
      expect(bridge.deleteRequests, isEmpty);
    });

    testApp('a failing system call keeps the item and says so', (tester) async {
      final bridge = FakePlatformBridge()..throwOnDelete = true;
      await openViewer(tester, bridge: bridge);
      await tester.tap(find.byTooltip('Delete for good'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing was deleted.'), findsOneWidget);
      expect(find.text('IMG_3.jpg'), findsOneWidget);
    });

    testApp('Empty trash with a failing system call keeps the items', (
      tester,
    ) async {
      final bridge = FakePlatformBridge()..throwOnDelete = true;
      final db = await trashed([1, 2]);
      await pumpTestApp(tester, media: source(), database: db, bridge: bridge);
      await openTrash(tester);
      await tester.tap(find.text('Empty trash'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing was deleted.'), findsOneWidget);
      expect(shownIds(tester), ['2', '1']);
    });
  });
}
