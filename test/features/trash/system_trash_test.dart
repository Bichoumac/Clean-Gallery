import 'dart:async';

import 'package:clean_gallery/app.dart';
import 'package:clean_gallery/core/database/settings_repository.dart';
import 'package:clean_gallery/core/database/trash_repository.dart';
import 'package:clean_gallery/core/media/media_actions.dart';
import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/settings/app_settings.dart';
import 'package:clean_gallery/core/settings/settings_controller.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:clean_gallery/domain/trashed_item.dart';
import 'package:clean_gallery/features/trash/trash_screen.dart';
import 'package:clean_gallery/features/viewer/viewer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

/// Android's trash as a choice in Settings (issue #28, ADR 0037).
void main() {
  final now = DateTime.now();
  const system = AppSettings();
  // The flag is on in the app; tests that run the app trash set it explicitly.
  final enabled = [systemTrashFlagProvider.overrideWithValue(true)];

  FakeMediaSource source() => FakeMediaSource(
    items: [
      for (var id = 1; id <= 3; id++)
        testItem(id, takenAt: now.subtract(Duration(minutes: id))),
    ],
  );

  /// A bridge that, like Android, takes accepted items out of [media] and
  /// holds them in its trash.
  FakePlatformBridge androidBridge(FakeMediaSource media) {
    return FakePlatformBridge()
      ..onTrash = (items, {required trash}) {
        final ids = {for (final i in items) i.id};
        if (trash) {
          media.items = [
            for (final i in media.items)
              if (!ids.contains(i.id)) i,
          ];
          media.systemTrashed = [
            for (final i in items)
              TrashedItem(
                item: i,
                trashedAt: now,
                expiresAt: now.add(const Duration(days: 30)),
                originalFolder: 'Camera',
                inSystemTrash: true,
              ),
            ...media.systemTrashed,
          ];
        } else {
          media.systemTrashed = [
            for (final e in media.systemTrashed)
              if (!ids.contains(e.item.id)) e,
          ];
          media.items = [...items, ...media.items];
        }
      };
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(CleanGalleryApp)));

  List<String> shownIds(WidgetTester tester) => tester
      .widgetList<MediaThumbnail>(find.byType(MediaThumbnail))
      .map((t) => t.item.id)
      .toList();

  Future<void> openTrash(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Albums'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    expect(find.byType(TrashScreen), findsOneWidget);
  }

  testApp('the default setting keeps the app trash and never asks Android', (
    tester,
  ) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    final media = source();
    final bridge = androidBridge(media);
    await pumpTestApp(tester, media: media, bridge: bridge, database: db);
    await tester.tap(find.byType(MediaThumbnail).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move to trash'));
    await tester.pumpAndSettle();

    expect(bridge.trashRequests, isEmpty);
    expect(await TrashRepository(db).trashedIds(), {'1'});
  });

  testApp('Android trash: the item goes to Android, with no app entry', (
    tester,
  ) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    final media = source();
    final bridge = androidBridge(media);
    await pumpTestApp(
      tester,
      media: media,
      bridge: bridge,
      database: db,
      settings: system,
      overrides: enabled,
    );
    await tester.tap(find.byType(MediaThumbnail).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move to trash'));
    await tester.pumpAndSettle();

    expect(bridge.trashRequests, [('1', true)]);
    expect(await TrashRepository(db).trashedIds(), isEmpty);
    expect(find.text('Moved to trash'), findsOneWidget);
    // The viewer moved on: the item left the library.
    expect(find.text('IMG_2.jpg'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(shownIds(tester), ['2', '3']);
  });

  testApp('Android trash: the item stays until the system answers', (
    tester,
  ) async {
    final media = source();
    final answer = Completer<bool>();
    final bridge = _SlowBridge(answer.future);
    await pumpTestApp(
      tester,
      media: media,
      bridge: bridge,
      settings: system,
      overrides: enabled,
    );
    final actions = containerOf(tester).read(mediaActionsProvider);

    final pending = actions.trash([testItem(1)]);
    await tester.pump();
    expect(shownIds(tester), ['1', '2', '3']);

    media.items = media.items.skip(1).toList();
    answer.complete(true);
    final moved = await pending;
    await tester.pumpAndSettle();
    expect(moved.ids, ['1']);
    expect(shownIds(tester), ['2', '3']);
  });

  testApp('Android trash: a declined request changes nothing', (tester) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    final media = source();
    final bridge = androidBridge(media)..acceptRequests = false;
    await pumpTestApp(
      tester,
      media: media,
      bridge: bridge,
      database: db,
      settings: system,
      overrides: enabled,
    );
    await tester.tap(find.byType(MediaThumbnail).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move to trash'));
    await tester.pumpAndSettle();

    expect(find.text('Nothing was moved to the trash.'), findsOneWidget);
    expect(find.text('IMG_1.jpg'), findsOneWidget);
    expect(await TrashRepository(db).trashedIds(), isEmpty);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(shownIds(tester), ['1', '2', '3']);
  });

  testApp('Android trash: Undo takes the item out of Android again', (
    tester,
  ) async {
    final media = source();
    final bridge = androidBridge(media);
    await pumpTestApp(
      tester,
      media: media,
      bridge: bridge,
      settings: system,
      overrides: enabled,
    );
    await tester.tap(find.byType(MediaThumbnail).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move to trash'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(bridge.trashRequests, [('1', true), ('1', false)]);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(shownIds(tester), ['1', '2', '3']);
  });

  testApp('a large batch is split, and a declined chunk stops the rest', (
    tester,
  ) async {
    final bridge = FakePlatformBridge();
    await pumpTestApp(
      tester,
      bridge: bridge,
      settings: system,
      overrides: enabled,
    );
    final actions = containerOf(tester).read(mediaActionsProvider);
    List<MediaItem> batch(int count) => [
      for (var id = 1; id <= count; id++) testItem(id),
    ];

    final all = await actions.trash(batch(2500));
    expect(all, hasLength(2500));
    expect(bridge.trashChunkSizes, [1000, 1000, 500]);

    bridge.trashRequests.clear();
    bridge.trashChunkSizes.clear();
    bridge.trashAnswers.addAll([true, false]);
    final some = await actions.trash(batch(2500));
    expect(some, hasLength(1000));
    expect(bridge.trashRequests, hasLength(2));
  });

  testApp("the Trash lists Android's items with their days left", (
    tester,
  ) async {
    final media = source()
      ..systemTrashed = [
        TrashedItem(
          item: testItem(9),
          trashedAt: now,
          expiresAt: now.add(const Duration(days: 12)),
          originalFolder: 'Camera',
          inSystemTrash: true,
        ),
      ];
    await pumpTestApp(
      tester,
      media: media,
      settings: system,
      overrides: enabled,
    );
    await openTrash(tester);

    expect(shownIds(tester), ['9']);
    expect(find.text('12 days'), findsOneWidget);
    expect(find.text("Empty Android's trash"), findsOneWidget);
    // No app entry: the app's Empty trash is not offered.
    expect(find.text('Empty trash'), findsNothing);
  });

  testApp('restoring an Android item asks Android to take it out', (
    tester,
  ) async {
    final media = source();
    final bridge = androidBridge(media);
    media.systemTrashed = [
      TrashedItem(
        item: testItem(9),
        trashedAt: now,
        expiresAt: now.add(const Duration(days: 12)),
        originalFolder: 'Camera',
        inSystemTrash: true,
      ),
    ];
    await pumpTestApp(
      tester,
      media: media,
      bridge: bridge,
      settings: system,
      overrides: enabled,
    );
    await openTrash(tester);
    await tester.longPress(find.byType(MediaThumbnail));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Restore'));
    await tester.pumpAndSettle();

    expect(bridge.trashRequests, [('9', false)]);
    expect(find.text('Nothing to throw away'), findsOneWidget);
  });

  testApp('deleting an Android item for good asks Android to delete it', (
    tester,
  ) async {
    final media = source()
      ..systemTrashed = [
        TrashedItem(
          item: testItem(9),
          trashedAt: now,
          expiresAt: now.add(const Duration(days: 12)),
          originalFolder: 'Camera',
          inSystemTrash: true,
        ),
      ];
    final bridge = FakePlatformBridge();
    await pumpTestApp(
      tester,
      media: media,
      bridge: bridge,
      settings: system,
      overrides: enabled,
    );
    await openTrash(tester);
    await tester.longPress(find.byType(MediaThumbnail));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete for good'));
    await tester.pumpAndSettle();
    media.systemTrashed = [];
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(bridge.deleteRequests, [
      ['9'],
    ]);
    expect(bridge.trashRequests, isEmpty);
    expect(find.text('Nothing to throw away'), findsOneWidget);
  });

  testApp("Empty trash empties the app trash and leaves Android's", (
    tester,
  ) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    await TrashRepository(db).trash([testItem(1)], retentionDays: 30);
    final media = source()
      ..systemTrashed = [
        TrashedItem(
          item: testItem(9),
          trashedAt: now,
          expiresAt: now.add(const Duration(days: 12)),
          originalFolder: 'Camera',
          inSystemTrash: true,
        ),
      ];
    final bridge = FakePlatformBridge();
    await pumpTestApp(
      tester,
      media: media,
      bridge: bridge,
      database: db,
      settings: system,
      overrides: enabled,
    );
    await openTrash(tester);
    await tester.tap(find.text('Empty trash'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(bridge.deleteRequests, [
      ['1'],
    ]);
  });

  testApp("the purge never touches Android's trash", (tester) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    await TrashRepository(db).trash(
      [testItem(1)],
      retentionDays: 30,
      now: now.subtract(const Duration(days: 31)),
    );
    final media = source()
      ..systemTrashed = [
        TrashedItem(
          item: testItem(9),
          trashedAt: now.subtract(const Duration(days: 60)),
          // Already past its expiry: Android's job, not the app's.
          expiresAt: now.subtract(const Duration(days: 30)),
          originalFolder: 'Camera',
          inSystemTrash: true,
        ),
      ];
    final bridge = FakePlatformBridge()..mediaManagementGranted = true;
    await pumpTestApp(tester, media: media, bridge: bridge, database: db);

    expect(bridge.deleteRequests, [
      ['1'],
    ]);
    expect(bridge.trashRequests, isEmpty);
  });

  testApp('the default setting shows no Android item and no Android button', (
    tester,
  ) async {
    final media = source()
      ..systemTrashed = [
        TrashedItem(
          item: testItem(9),
          trashedAt: now,
          expiresAt: now.add(const Duration(days: 12)),
          originalFolder: 'Camera',
          inSystemTrash: true,
        ),
      ];
    await pumpTestApp(tester, media: media);
    await openTrash(tester);

    expect(find.byType(MediaThumbnail), findsNothing);
    expect(find.text('Nothing to throw away'), findsOneWidget);
    expect(find.text("Empty Android's trash"), findsNothing);
    // The Albums tile does not count Android's items either.
    await tester.tap(find.byTooltip('Albums'));
    await tester.pumpAndSettle();
    expect(find.text('1 item'), findsNothing);
  });

  testApp(
    "a declined Undo of the snackbar leaves the item in Android's trash",
    (tester) async {
      final media = source();
      final bridge = androidBridge(media)..trashAnswers.addAll([true, false]);
      await pumpTestApp(
        tester,
        media: media,
        bridge: bridge,
        settings: system,
        overrides: enabled,
      );
      await tester.tap(find.byType(MediaThumbnail).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Move to trash'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(find.text('Nothing was restored.'), findsOneWidget);
      expect(media.systemTrashed.map((e) => e.item.id), ['1']);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(shownIds(tester), ['2', '3']);
    },
  );

  testApp('deleting for good with a declined second chunk says how many went', (
    tester,
  ) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    final items = [for (var id = 1; id <= 1200; id++) testItem(id)];
    await TrashRepository(db).trash(items, retentionDays: 30);
    final bridge = FakePlatformBridge()..deleteAnswers.addAll([true, false]);
    await pumpTestApp(
      tester,
      media: FakeMediaSource(items: items),
      bridge: bridge,
      database: db,
    );
    final actions = containerOf(tester).read(mediaActionsProvider);

    final gone = await actions.deleteItems(items);

    expect(gone, 1000);
    // The first chunk was forgotten, the second is still in the trash.
    expect((await TrashRepository(db).trashedIds()).length, 200);
  });

  testApp('the Trash says how many items were deleted when only some were', (
    tester,
  ) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    final items = [for (var id = 1; id <= 1200; id++) testItem(id)];
    await TrashRepository(db).trash(items, retentionDays: 30);
    final bridge = FakePlatformBridge()..deleteAnswers.addAll([true, false]);
    await pumpTestApp(
      tester,
      media: FakeMediaSource(items: items),
      bridge: bridge,
      database: db,
    );
    await openTrash(tester);
    await tester.tap(find.text('Empty trash'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        '1000 of 1200 items deleted. The others are still in the trash.',
      ),
      findsOneWidget,
    );
    expect(find.text('Nothing was deleted.'), findsNothing);
  });

  testApp('with the flag off, the Android setting changes nothing', (
    tester,
  ) async {
    final media = source();
    final bridge = androidBridge(media);
    // The setting says Android, the flag is off: the app trash is used.
    await pumpTestApp(
      tester,
      media: media,
      bridge: bridge,
      settings: system,
      overrides: [systemTrashFlagProvider.overrideWithValue(false)],
    );
    await tester.tap(find.byType(MediaThumbnail).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move to trash'));
    await tester.pumpAndSettle();

    expect(bridge.trashRequests, isEmpty);
    expect(media.systemTrashReads, 0);
  });

  testApp('an item in both trashes shows once, the Android entry first '
      '(item 6)', (tester) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    await TrashRepository(db).trash([testItem(1)], retentionDays: 30);
    final media = source()
      ..systemTrashed = [
        TrashedItem(
          item: testItem(1),
          trashedAt: now,
          expiresAt: now.add(const Duration(days: 12)),
          originalFolder: 'Camera',
          inSystemTrash: true,
        ),
      ];
    await pumpTestApp(
      tester,
      media: media,
      database: db,
      settings: system,
      overrides: enabled,
    );
    await openTrash(tester);

    expect(shownIds(tester), ['1']);
    final entries = containerOf(tester).read(trashContentsProvider).value!;
    expect(entries.map((e) => e.item.id), ['1']);
    expect(entries.single.inSystemTrash, isTrue);
  });

  testApp('Undo restores from the trash it came from, not the session '
      '(item 7)', (tester) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    final media = source();
    final bridge = androidBridge(media);
    await pumpTestApp(
      tester,
      media: media,
      bridge: bridge,
      database: db,
      settings: system,
      overrides: enabled,
    );
    final container = containerOf(tester);
    final actions = container.read(mediaActionsProvider);
    // Photo 1 goes to Android's trash, comes back by another app, then goes
    // to the app trash after the setting changed.
    await actions.trash([testItem(1)]);
    await container
        .read(appSettingsControllerProvider.notifier)
        .setTrashDestination(TrashDestination.app);
    final second = await actions.trash([testItem(1)]);
    expect(await TrashRepository(db).trashedIds(), {'1'});
    bridge.trashRequests.clear();

    await actions.undoTrash(second);

    expect(bridge.trashRequests, isEmpty);
    expect(await TrashRepository(db).trashedIds(), isEmpty);
  });

  testApp('Undo of more than 1000 items says how many came back', (
    tester,
  ) async {
    final bridge = FakePlatformBridge();
    await pumpTestApp(
      tester,
      bridge: bridge,
      settings: system,
      overrides: enabled,
    );
    final actions = containerOf(tester).read(mediaActionsProvider);
    final batch = [for (var id = 1; id <= 1500; id++) testItem(id)];
    final moved = await actions.trash(batch);
    expect(moved.length, 1500);

    bridge.trashAnswers.addAll([true, false]);
    final back = await actions.undoTrash(moved);

    expect(back, 1000);
  });

  testApp('the choice is saved under its own key and read back', (
    tester,
  ) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    await pumpTestApp(tester, database: db);
    expect(
      containerOf(tester).read(appSettingsControllerProvider).trashDestination,
      TrashDestination.app,
    );

    await containerOf(tester)
        .read(appSettingsControllerProvider.notifier)
        .setTrashDestination(TrashDestination.system);

    expect(SettingKeys.trashDestination, 'trash_destination');
    final saved = await SettingsRepository(db).loadAppSettings();
    expect(saved.trashDestination, TrashDestination.system);
  });

  testApp("a fresh install uses Android's trash when the flag is on", (
    tester,
  ) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    // No stored value: the settings come from the database defaults.
    final fresh = await SettingsRepository(db).loadAppSettings();
    expect(fresh.trashDestination, TrashDestination.system);
    await pumpTestApp(tester, database: db, settings: fresh);
    expect(
      containerOf(tester).read(trashDestinationInUseProvider),
      TrashDestination.system,
    );
  });

  testApp('a fresh install still uses the app trash when the flag is off', (
    tester,
  ) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    final fresh = await SettingsRepository(db).loadAppSettings();
    await pumpTestApp(
      tester,
      database: db,
      settings: fresh,
      overrides: [systemTrashFlagProvider.overrideWithValue(false)],
    );
    expect(
      containerOf(tester).read(trashDestinationInUseProvider),
      TrashDestination.app,
    );
  });

  testApp('a stored choice of the app trash is kept', (tester) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    await SettingsRepository(db).write(SettingKeys.trashDestination, 'app');
    final saved = await SettingsRepository(db).loadAppSettings();
    expect(saved.trashDestination, TrashDestination.app);
    await pumpTestApp(tester, database: db, settings: saved);
    expect(
      containerOf(tester).read(trashDestinationInUseProvider),
      TrashDestination.app,
    );
  });

  testApp('a viewer opened from the Trash restores an Android item', (
    tester,
  ) async {
    final media = source();
    final bridge = androidBridge(media);
    media.systemTrashed = [
      TrashedItem(
        item: testItem(9),
        trashedAt: now,
        expiresAt: now.add(const Duration(days: 12)),
        originalFolder: 'Camera',
        inSystemTrash: true,
      ),
    ];
    await pumpTestApp(
      tester,
      media: media,
      bridge: bridge,
      settings: system,
      overrides: enabled,
    );
    await openTrash(tester);
    await tester.tap(find.byType(MediaThumbnail));
    await tester.pumpAndSettle();
    expect(find.byType(ViewerScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Restore'));
    await tester.pumpAndSettle();

    expect(bridge.trashRequests, [('9', false)]);
  });
}

/// A bridge whose Android trash answers when the test says so.
class _SlowBridge extends FakePlatformBridge {
  _SlowBridge(this._answer);

  final Future<bool> _answer;

  @override
  Future<bool> trashMedia(List<MediaItem> items, {required bool trash}) {
    trashRequests.add((items.map((i) => i.id).join(','), trash));
    return _answer;
  }
}
