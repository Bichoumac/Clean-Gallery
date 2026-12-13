import 'dart:async';

import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/features/editor/editor_screen.dart';
import 'package:clean_gallery/features/viewer/group_strip.dart';
import 'package:clean_gallery/features/viewer/viewer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

/// Follow-ups of the viewer strip and its trash (issue #41).
void main() {
  final now = DateTime.now();

  Future<void> openPhoto(WidgetTester tester, int index) async {
    await tester.tap(find.byType(MediaThumbnail).at(index));
    await tester.pumpAndSettle();
    expect(find.byType(ViewerScreen), findsOneWidget);
  }

  String shownName(WidgetTester tester) =>
      tester.widget<Text>(find.textContaining('IMG_').first).data!;

  // The action bar's button, not the strip's.
  final trashButton = find.descendant(
    of: find.byKey(viewerActionBarKey),
    matching: find.byIcon(Icons.delete_outline_rounded),
  );

  /// Ids trashed from the strip, as the strip shows them.
  Set<String> dimmed(WidgetTester tester) =>
      tester.widget<GroupStrip>(find.byType(GroupStrip)).trashed;

  /// Lets the full-size render run (outside the fake clock) until the
  /// editor closes.
  Future<void> waitForEditor(WidgetTester tester) async {
    for (
      var i = 0;
      i < 50 && find.byType(EditorScreen).evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  /// Opens the editor on the photo shown and saves a copy of it.
  Future<void> editAndSave(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Edit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(EditorScreen), findsOneWidget);
    final loading = find.descendant(
      of: find.byType(EditorScreen),
      matching: find.byType(CircularProgressIndicator),
    );
    for (var i = 0; i < 50 && loading.evaluate().isNotEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.tap(find.text('Rotate'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save as a copy'));
    await waitForEditor(tester);
    expect(find.byType(EditorScreen), findsNothing);
  }

  // 1 and 3 are identical copies; 2, 4 and 5 are unrelated photos.
  FakeMediaSource source5() {
    final media = FakeMediaSource(
      items: [
        testItem(1, takenAt: now, sizeBytes: 2000),
        for (var i = 2; i <= 5; i++)
          testItem(
            i,
            takenAt: now.subtract(Duration(minutes: i - 1)),
            sizeBytes: i == 3 ? 2000 : 0,
          ),
      ],
    );
    media.hashes
      ..['1'] = 'same'
      ..['3'] = 'same';
    return media;
  }

  testApp('a saved copy the list never shows does not block the lookup after '
      'a later trash from the action bar (item 1)', (tester) async {
    final bridge = FakePlatformBridge()..onSaveEdit = (photo) => '99';
    await pumpTestApp(tester, media: source5(), bridge: bridge);
    await openPhoto(tester, 1);
    expect(shownName(tester), 'IMG_2.jpg');
    expect(find.byType(GroupStrip), findsNothing);

    // The editor saves photo 99, which the viewer's list does not hold.
    await editAndSave(tester);
    expect(shownName(tester), 'IMG_2.jpg');

    await tester.tap(trashButton);
    await tester.pumpAndSettle();
    // Photo 3 is shown, with the strip of its group.
    expect(shownName(tester), 'IMG_3.jpg');
    expect(find.byType(GroupStrip), findsOneWidget);
  });

  testApp('a swipe forgets a target that never came (item 1)', (tester) async {
    final bridge = FakePlatformBridge()..onSaveEdit = (photo) => '99';
    await pumpTestApp(tester, media: source5(), bridge: bridge);
    await openPhoto(tester, 1);
    await editAndSave(tester);

    // Swipe to photo 3 (in a group), then trash it from the action bar:
    // photo 4 is shown, outside any group.
    await tester.flingFrom(const Offset(200, 300), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_3.jpg');
    expect(find.byType(GroupStrip), findsOneWidget);
    await tester.tap(trashButton);
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_4.jpg');
    expect(find.byType(GroupStrip), findsNothing);
  });

  testApp('a trash from the strip lands on the next photo of the group, in the '
      'middle of the list, though the list changes late (item 2)', (
    tester,
  ) async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    await pumpTestApp(tester, media: source5(), database: db);
    await openPhoto(tester, 0);
    expect(find.byType(GroupStrip), findsOneWidget);

    // The database is busy: the trash is written after the viewer's first
    // build, as on a phone.
    final busy = Completer<void>();
    unawaited(db.transaction(() => busy.future));
    await tester.pump();
    await tester.tap(find.text('Trash'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    busy.complete();
    await tester.pumpAndSettle();

    // The list is 2, 3, 4, 5 now: photo 3, not the one after it.
    expect(shownName(tester), 'IMG_3.jpg');
    expect(dimmed(tester), {'1'});
  });

  testApp('a trash from the action bar of a member of the strip looks the '
      'group up again (item 3)', (tester) async {
    // x, then the copies a1 and a2, then y.
    final media = FakeMediaSource(
      items: [
        testItem(1, takenAt: now),
        for (var i = 2; i <= 3; i++)
          testItem(
            i,
            takenAt: now.subtract(Duration(minutes: i)),
            sizeBytes: 2000,
          ),
        testItem(4, takenAt: now.subtract(const Duration(minutes: 9))),
      ],
    );
    media.hashes
      ..['2'] = 'same'
      ..['3'] = 'same';
    await pumpTestApp(tester, media: media);
    // The copies are one stack in the grid: open it, then photo 2.
    await tester.tap(find.byType(MediaThumbnail).at(1));
    await tester.pumpAndSettle();
    await openPhoto(tester, 1);
    expect(shownName(tester), 'IMG_2.jpg');
    expect(find.byType(GroupStrip), findsOneWidget);

    await tester.tap(trashButton);
    await tester.pumpAndSettle();
    // Photo 3 is alone now: no strip that lists the trashed photo 2.
    expect(shownName(tester), 'IMG_3.jpg');
    expect(find.byType(GroupStrip), findsNothing);
  });

  testApp('a trash from the action bar of a member of a group of three goes '
      'on with the two left, with the right count (item 3)', (tester) async {
    // x, then the copies 2, 3 and 4, then y.
    final media = FakeMediaSource(
      items: [
        testItem(1, takenAt: now),
        for (var i = 2; i <= 4; i++)
          testItem(
            i,
            takenAt: now.subtract(Duration(minutes: i)),
            sizeBytes: 2000,
          ),
        testItem(5, takenAt: now.subtract(const Duration(minutes: 9))),
      ],
    );
    media.hashes
      ..['2'] = 'same'
      ..['3'] = 'same'
      ..['4'] = 'same';
    await pumpTestApp(tester, media: media);
    await tester.tap(find.byType(MediaThumbnail).at(1));
    await tester.pumpAndSettle();
    await openPhoto(tester, 1);
    expect(shownName(tester), 'IMG_2.jpg');
    expect(find.text('3 duplicates · tap to compare'), findsOneWidget);

    await tester.tap(trashButton);
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_3.jpg');
    final strip = tester.widget<GroupStrip>(find.byType(GroupStrip));
    expect(strip.group.items.map((i) => i.id).toSet(), {'3', '4'});
    expect(find.text('2 duplicates · tap to compare'), findsOneWidget);
  });
}
