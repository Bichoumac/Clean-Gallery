import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/features/viewer/viewer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  // A fixed hour of the day: photos "hours before now" would cross
  // midnight when the tests run in the first hours of the day.
  final today = DateTime.now();
  final now = DateTime(today.year, today.month, today.day, 12);

  // Photos 1 and 4 are on their own; 2 and 3, identical copies taken one
  // after the other, stack (2, a favorite, is the best).
  FakeMediaSource source() {
    final media = FakeMediaSource(
      items: [
        testItem(1, takenAt: now, sizeBytes: 500),
        testItem(
          2,
          takenAt: now.subtract(const Duration(minutes: 1)),
          sizeBytes: 2000,
          isFavorite: true,
        ),
        testItem(
          3,
          takenAt: now.subtract(const Duration(minutes: 2)),
          sizeBytes: 2000,
        ),
        testItem(4, takenAt: now.subtract(const Duration(minutes: 3))),
      ],
    );
    media.hashes
      ..['2'] = 'same'
      ..['3'] = 'same';
    return media;
  }

  List<String> shownIds(WidgetTester tester) => tester
      .widgetList<MediaThumbnail>(find.byType(MediaThumbnail))
      .map((t) => t.item.id)
      .toList();

  Finder stackOf(int size) =>
      find.byWidgetPredicate((w) => w is MediaThumbnail && w.stackSize == size);

  testApp('consecutive duplicates fold into one thumbnail', (tester) async {
    await pumpTestApp(tester, media: source());
    expect(shownIds(tester), ['1', '2', '4']);
    expect(stackOf(2), findsOneWidget);
    expect(
      find.descendant(of: stackOf(2), matching: find.text('2')),
      findsOneWidget,
    );
  });

  testApp('a tap unfolds the stack; its fold button folds it again', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await tester.tap(stackOf(2));
    await tester.pumpAndSettle();
    expect(shownIds(tester), ['1', '2', '3', '4']);
    expect(find.byType(ViewerScreen), findsNothing);

    // Unfolded, a photo of the stack opens the viewer at its own place.
    await tester.tap(find.byType(MediaThumbnail).at(2));
    await tester.pumpAndSettle();
    expect(find.byType(ViewerScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Fold the stack'));
    await tester.pumpAndSettle();
    expect(shownIds(tester), ['1', '2', '4']);
  });

  testApp('selecting a folded stack selects all its items', (tester) async {
    await pumpTestApp(tester, media: source());
    await tester.longPress(stackOf(2));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.byType(MediaThumbnail).first);
    await tester.pumpAndSettle();
    expect(find.text('3 selected'), findsOneWidget);

    await tester.tap(stackOf(2));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
  });

  // Manual groups stack like the automatic ones (issue #24).

  /// Items 1 to 5, a minute apart, a larger file for a higher id; [copies]
  /// are identical files, [favorite] a favorite.
  FakeMediaSource five({List<String> copies = const [], int? favorite}) {
    final media = FakeMediaSource(
      items: [
        for (var id = 1; id <= 5; id++)
          testItem(
            id,
            takenAt: now.subtract(Duration(minutes: id)),
            sizeBytes: copies.contains('$id') ? 9000 : 1000 + id,
            isFavorite: id == favorite,
          ),
      ],
    );
    for (final id in copies) {
      media.hashes[id] = 'same';
    }
    return media;
  }

  Future<void> groupBy(WidgetTester tester, List<List<String>> groups) async {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp).first),
    );
    final repository = container.read(manualGroupRepositoryProvider);
    await tester.runAsync(() async {
      for (final ids in groups) {
        await repository.create(ids);
      }
    });
    await tester.pumpAndSettle();
  }

  testApp('a manual group of neighbours folds into one stack', (tester) async {
    await pumpTestApp(tester, media: five());
    expect(shownIds(tester), ['1', '2', '3', '4', '5']);
    // The best of {2, 3} (the larger file) is the cover.
    await groupBy(tester, [
      ['2', '3'],
    ]);
    expect(shownIds(tester), ['1', '3', '4', '5']);
    expect(stackOf(2), findsOneWidget);
  });

  testApp('an automatic and a manual group make a stack each', (tester) async {
    // The oldest of the copies {1, 2} is the cover.
    await pumpTestApp(tester, media: five(copies: ['1', '2']));
    expect(shownIds(tester), ['2', '3', '4', '5']);
    await groupBy(tester, [
      ['4', '5'],
    ]);
    expect(shownIds(tester), ['2', '3', '5']);
    expect(stackOf(2), findsNWidgets(2));
  });

  testApp('an item in both kinds of group stacks with the automatic one', (
    tester,
  ) async {
    // 2 and 3 are copies; the manual group {3, 4} shares 3 with them, and
    // its best is 4.
    await pumpTestApp(tester, media: five(copies: ['2', '3'], favorite: 4));
    await groupBy(tester, [
      ['3', '4'],
    ]);
    expect(shownIds(tester), ['1', '3', '4', '5']);
    expect(stackOf(2), findsOneWidget);
    // 3 stacks with 2, not with 4: 4 is alone.
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is MediaThumbnail && w.item.id == '4' && (w.stackSize ?? 1) == 1,
      ),
      findsOneWidget,
    );
  });

  testApp('a manual group leaves the stacks outside it alone', (tester) async {
    await pumpTestApp(tester, media: five(copies: ['2', '3']));
    expect(shownIds(tester), ['1', '3', '4', '5']);
    // Photos 1 and 5 are not next to each other: no new stack.
    await groupBy(tester, [
      ['1', '5'],
    ]);
    expect(shownIds(tester), ['1', '3', '4', '5']);
    expect(stackOf(2), findsOneWidget);
  });
}
