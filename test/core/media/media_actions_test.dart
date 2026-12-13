import 'package:clean_gallery/app.dart';
import 'package:clean_gallery/core/database/app_database.dart';
import 'package:clean_gallery/core/database/slideshow_repository.dart';
import 'package:clean_gallery/core/database/trash_repository.dart';
import 'package:clean_gallery/core/media/media_actions.dart';
import 'package:clean_gallery/domain/slideshow.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

/// Deleting for good forgets the item everywhere it was listed, saved
/// slideshows included.
void main() {
  final now = DateTime.now();

  FakeMediaSource source() => FakeMediaSource(
    items: [
      for (var id = 1; id <= 3; id++)
        testItem(id, takenAt: now.subtract(Duration(minutes: id))),
    ],
  );

  /// A database with items 1 and 2 trashed, and a slideshow of 1, 2 and 3.
  /// Trashed [age] ago.
  Future<(AppDatabase, int)> prepare({Duration age = Duration.zero}) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    await TrashRepository(db).trash(
      [testItem(1), testItem(2)],
      retentionDays: 30,
      now: now.subtract(age),
    );
    final id = await SlideshowRepository(db)
        .save('Trip', const SlideshowOptions(), ['1', '2', '3']);
    return (db, id);
  }

  testApp('deleting for good removes the item from the slideshows', (
    tester,
  ) async {
    final (db, id) = await prepare();
    await pumpTestApp(tester, media: source(), database: db);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CleanGalleryApp)),
    );

    final done = await container.read(mediaActionsProvider).deleteForever([
      testItem(1),
    ]);
    await tester.pumpAndSettle();

    expect(done, isTrue);
    final slideshows = SlideshowRepository(db);
    expect(await slideshows.itemIds(id), ['2', '3']);
    // Item 2 is still in the trash, so only item 3 is counted.
    expect((await slideshows.watchSaved().first).single.count, 1);
  });

  testApp('a declined system deletion keeps the item in the slideshows', (
    tester,
  ) async {
    final (db, id) = await prepare();
    final bridge = FakePlatformBridge()..acceptRequests = false;
    await pumpTestApp(tester, media: source(), database: db, bridge: bridge);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CleanGalleryApp)),
    );

    final done = await container.read(mediaActionsProvider).deleteForever([
      testItem(1),
    ]);
    await tester.pumpAndSettle();

    expect(done, isFalse);
    expect(await SlideshowRepository(db).itemIds(id), ['1', '2', '3']);
  });

  testApp('the purge at launch removes expired items from the slideshows', (
    tester,
  ) async {
    final (db, id) = await prepare(age: const Duration(days: 40));
    final bridge = FakePlatformBridge()..mediaManagementGranted = true;
    await pumpTestApp(tester, media: source(), database: db, bridge: bridge);
    await tester.pumpAndSettle();

    expect(bridge.deleteRequests, isNotEmpty);
    expect(await SlideshowRepository(db).itemIds(id), ['3']);
  });
}
