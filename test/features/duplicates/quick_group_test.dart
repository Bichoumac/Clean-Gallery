import 'package:clean_gallery/core/media/duplicates_tile.dart';
import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/media/selection_bar.dart';
import 'package:clean_gallery/features/duplicates/duplicates_screen.dart';
import 'package:clean_gallery/features/viewer/group_strip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

/// *Group* and *Ungroup* in one tap (1.2.1): the grid's selection, the
/// viewer's strip and the cards of the Duplicates screen.
void main() {
  final today = DateTime.now();
  final now = DateTime(today.year, today.month, today.day, 12);

  /// Four photos, those of [copies] identical.
  FakeMediaSource source({List<int> copies = const []}) {
    final media = FakeMediaSource(
      items: [
        for (var id = 1; id <= 4; id++)
          testItem(
            id,
            takenAt: now.subtract(Duration(minutes: id)),
            sizeBytes: copies.contains(id) ? 5000 : id,
          ),
      ],
    );
    for (final id in copies) {
      media.hashes['$id'] = 'same';
    }
    return media;
  }

  final thumbs = find.byType(MediaThumbnail);
  final group = find.widgetWithText(FilledButton, 'Group');
  final ungroup = find.widgetWithText(FilledButton, 'Ungroup');

  Future<void> pick(WidgetTester tester, List<int> indexes) async {
    await tester.longPress(thumbs.at(indexes.first));
    await tester.pumpAndSettle();
    for (final i in indexes.skip(1)) {
      await tester.tap(thumbs.at(i));
      await tester.pumpAndSettle();
    }
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testApp('Group makes a stack of the selection, Ungroup undoes it', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    expect(thumbs, findsNWidgets(4));
    await pick(tester, [0]);
    expect(group, findsNothing, reason: 'one photo is not a group');
    expect(ungroup, findsNothing);
    await tap(tester, thumbs.at(1));
    await tap(tester, group);
    expect(find.byType(SelectionBar), findsNothing);
    expect(find.textContaining('2 items grouped'), findsOneWidget);
    expect(thumbs, findsNWidgets(3), reason: 'the two fold into a stack');

    await pick(tester, [0]);
    expect(group, findsNothing, reason: 'already one group');
    await tap(tester, ungroup);
    expect(thumbs, findsNWidgets(4));
    expect(
      find.textContaining('2 items are no longer grouped'),
      findsOneWidget,
    );

    await tap(tester, find.text('Undo'));
    expect(thumbs, findsNWidgets(3));
  });

  testApp('Group adds to the group in the selection', (tester) async {
    await pumpTestApp(tester, media: source());
    await pick(tester, [0, 1]);
    await tap(tester, group);
    // The stack and the next photo.
    await pick(tester, [0, 1]);
    await tap(tester, group);
    expect(thumbs, findsNWidgets(2), reason: 'a stack of three');
    await tap(tester, find.byType(DuplicatesTile));
    expect(find.text('Ungroup'), findsOneWidget, reason: 'one group, not two');
  });

  testApp('a stack the app found is ungrouped from the grid', (tester) async {
    await pumpTestApp(tester, media: source(copies: [1, 2, 3]));
    expect(thumbs, findsNWidgets(2));
    await pick(tester, [0]);
    await tap(tester, ungroup);
    expect(thumbs, findsNWidgets(4));
    expect(find.byType(DuplicatesTile), findsOneWidget);
    expect(find.text('Duplicates'), findsNothing);
  });

  testApp('the viewer removes a photo from a group the app found', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source(copies: [1, 2, 3]));
    await tap(tester, thumbs.first); // unfolds the stack
    await tap(tester, thumbs.first);
    expect(find.text('3 duplicates'), findsOneWidget);
    await tap(tester, find.text('Remove'));
    expect(find.text('2 duplicates'), findsOneWidget);
    await tap(tester, find.text('Undo'));
    expect(find.text('3 duplicates'), findsOneWidget);
  });

  testApp('the viewer ungroups a whole group, with Undo', (tester) async {
    await pumpTestApp(tester, media: source(copies: [1, 2, 3]));
    await tap(tester, thumbs.first);
    await tap(tester, thumbs.first);
    await tap(tester, find.text('Ungroup'));
    expect(find.byType(GroupStrip), findsNothing);
    await tap(tester, find.text('Undo'));
    expect(find.text('3 duplicates'), findsOneWidget);
  });

  testApp('cards of identical copies ungroup and remove, with Undo', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source(copies: [1, 2, 3]));
    await tap(tester, find.byType(DuplicatesTile));
    await tap(tester, find.byTooltip('Remove from group').first);
    expect(find.byTooltip('Remove from group'), findsNWidgets(2));
    await tap(tester, find.text('Undo'));
    expect(find.byTooltip('Remove from group'), findsNWidgets(3));
    await tap(tester, find.text('Ungroup'));
    expect(find.byTooltip('Remove from group'), findsNothing);
    await tap(tester, find.text('Undo'));
    expect(find.byTooltip('Remove from group'), findsNWidgets(3));
  });

  testApp('Back leaves the merge mode, then the screen', (tester) async {
    await pumpTestApp(tester, media: source(copies: [1, 2]));
    await pick(tester, [1, 2]);
    await tap(tester, group);
    await tap(tester, find.byType(DuplicatesTile));
    await tap(tester, find.byTooltip('Merge groups'));
    expect(find.byType(CheckboxListTile), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.byType(DuplicatesScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DuplicatesScreen), findsNothing);
  });
}
