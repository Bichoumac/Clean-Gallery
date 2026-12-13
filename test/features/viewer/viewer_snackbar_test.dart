import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/router/compact_nav_bar.dart';
import 'package:clean_gallery/features/viewer/group_strip.dart';
import 'package:clean_gallery/features/viewer/viewer_screen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  final now = DateTime.now();

  // 1 and 3 are identical copies, with 2, an unrelated photo, between them.
  FakeMediaSource source() {
    final media = FakeMediaSource(
      items: [
        testItem(1, takenAt: now, sizeBytes: 2000),
        testItem(2, takenAt: now.subtract(const Duration(minutes: 1))),
        testItem(
          3,
          takenAt: now.subtract(const Duration(minutes: 2)),
          sizeBytes: 2000,
        ),
        testItem(4, takenAt: now.subtract(const Duration(minutes: 3))),
      ],
    );
    media.hashes
      ..['1'] = 'same'
      ..['3'] = 'same';
    return media;
  }

  Future<void> openPhoto(WidgetTester tester, int index) async {
    await tester.tap(find.byType(MediaThumbnail).at(index));
    await tester.pumpAndSettle();
    expect(find.byType(ViewerScreen), findsOneWidget);
  }

  /// A tap that fails when something else covers the target.
  Future<void> tapReachable(WidgetTester tester, Finder target) async {
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  // The action bar's button, not the group strip's.
  final trash = find.descendant(
    of: find.byKey(viewerActionBarKey),
    matching: find.byIcon(Icons.delete_outline_rounded),
  );
  final snackBar = find.byType(SnackBar);

  /// The snackbar's card, not the margin around it.
  Rect snackCard(WidgetTester tester) => tester.getRect(
    find.descendant(of: snackBar, matching: find.byType(Material)).first,
  );

  /// The row of actions, above the system navigation bar.
  Rect actionBar(WidgetTester tester) =>
      tester.getRect(find.byKey(viewerActionBarKey));

  String shownName(WidgetTester tester) =>
      tester.widget<Text>(find.textContaining('IMG_').first).data!;

  Future<Set<String>> trashed(WidgetTester tester) => tester
      .runAsync(
        () =>
            ProviderScope.containerOf(tester.element(find.byType(ViewerScreen)))
                .read(trashRepositoryProvider)
                .trashedIds(),
      )
      .then((ids) => ids!);

  for (final inset in [0.0, 24.0, 48.0]) {
    testApp(
      'the snackbar floats 10 dp above the actions, bottom inset $inset',
      (tester) async {
        tester.view
          ..padding = FakeViewPadding(bottom: inset * 3)
          ..viewPadding = FakeViewPadding(bottom: inset * 3);
        addTearDown(tester.view.reset);
        // No group: the next photo has no strip, the snackbar rests on the bar.
        await pumpTestApp(tester, media: source()..hashes.clear());
        await openPhoto(tester, 1);

        await tapReachable(tester, trash);
        expect(snackBar, findsOneWidget);
        final card = snackCard(tester);
        final bar = actionBar(tester);
        expect(bar.top - card.bottom, closeTo(10, 1));
        expect(card.overlaps(tester.getRect(trash)), isFalse);
      },
    );
  }

  testApp('the snackbar leaves the group strip free when the strip shows '
      'after the trash', (tester) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 1);
    expect(find.byType(GroupStrip), findsNothing);

    await tapReachable(tester, trash);
    expect(snackBar, findsOneWidget);
    // The group of the photo now shown is looked up again at once.
    expect(find.byType(GroupStrip), findsOneWidget);
    final card = snackCard(tester);
    final strip = tester.getRect(find.byType(GroupStrip));
    expect(strip.top - card.bottom, closeTo(10, 1));
    // Its buttons can be tapped: the tap hits them and sorts the photo.
    final name = shownName(tester);
    await tapReachable(tester, find.text('Keep'));
    expect(shownName(tester), isNot(name));
  });

  testApp('the snackbar is not raised on the grid after the viewer closes', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 1);
    await tapReachable(tester, trash);
    expect(snackBar, findsOneWidget);
    final raised = snackCard(tester);

    await tapReachable(tester, find.byTooltip('Back'));
    expect(find.byType(ViewerScreen), findsNothing);
    expect(snackBar, findsOneWidget);
    final card = snackCard(tester);
    final nav = tester.getRect(find.byType(CompactNavBar));
    // The default gap of 10 dp above the navigation bar, and not where it
    // was over the viewer's action bar: nothing of the viewer's layout stays.
    expect(nav.top - card.bottom, closeTo(10, 1));
    expect(card.bottom, isNot(closeTo(raised.bottom, 1)));
  });

  testApp('trashing a second photo works and Undo restores the last', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 1);
    expect(shownName(tester), 'IMG_2.jpg');

    await tapReachable(tester, trash);
    expect(await trashed(tester), {'2'});
    final second = shownName(tester);
    expect(second, isNot('IMG_2.jpg'));
    final secondId = RegExp(r'\d+').firstMatch(second)!.group(0)!;

    await tapReachable(tester, trash);
    expect(await trashed(tester), {'2', secondId});
    expect(snackBar, findsOneWidget);

    await tapReachable(tester, find.text('Undo'));
    expect(await trashed(tester), {'2'});
  });

  // Landscape on a short phone (issue #30): the group strip, without its
  // thumbnails, and the action bar must leave the top bar free.
  for (final inset in [0.0, 48.0]) {
    testApp('the snackbar stays below the top bar in landscape 800x360 with a '
        'group, bottom inset $inset', (tester) async {
      tester.view
        ..padding = FakeViewPadding(bottom: inset * 3)
        ..viewPadding = FakeViewPadding(bottom: inset * 3);
      addTearDown(tester.view.reset);
      // 1, 2 and 3 are identical copies: the photo shown after the trash is
      // in the group, so the strip is still there.
      final media = FakeMediaSource(
        items: [
          for (var i = 1; i <= 3; i++)
            testItem(
              i,
              takenAt: now.subtract(Duration(minutes: i)),
              sizeBytes: 2000,
            ),
          testItem(4, takenAt: now.subtract(const Duration(days: 3))),
        ],
      );
      media.hashes
        ..['1'] = 'same'
        ..['2'] = 'same'
        ..['3'] = 'same';
      await pumpTestApp(tester, media: media);
      // After pumpTestApp, which sets a portrait view.
      tester.view.physicalSize = const Size(2400, 1080);
      await tester.pumpAndSettle();
      // The three copies are one stack in the grid: open it first.
      await tester.tap(find.byType(MediaThumbnail).first);
      await tester.pumpAndSettle();
      await openPhoto(tester, 0);
      expect(find.byType(GroupStrip), findsOneWidget);
      final back = find.byTooltip('Back');
      final backRect = tester.getRect(back);

      // Trash from the action bar, as the issue describes.
      await tapReachable(
        tester,
        find.descendant(of: find.byKey(viewerActionBarKey), matching: trash),
      );
      expect(snackBar, findsOneWidget);
      expect(find.byType(GroupStrip), findsOneWidget);
      final card = snackCard(tester);
      expect(card.top, greaterThanOrEqualTo(backRect.bottom));
      expect(card.overlaps(backRect), isFalse);
      expect(back.hitTestable(), findsOneWidget);
      expect(card.bottom, lessThanOrEqualTo(360 - inset));
    });
  }

  testApp('the snackbar keeps its place when the controls hide', (
    tester,
  ) async {
    // A 48 dp navigation bar, which leaves with the controls (immersive
    // mode), as on the phone.
    tester.view
      ..padding = const FakeViewPadding(bottom: 144)
      ..viewPadding = const FakeViewPadding(bottom: 144);
    addTearDown(tester.view.reset);
    await pumpTestApp(tester, media: source()..hashes.clear());
    await openPhoto(tester, 1);
    await tapReachable(tester, trash);
    final before = snackCard(tester);
    final barBefore = actionBar(tester);

    // Tap the photo: the controls fade out, the bar keeps its room. The
    // photo waits for a double tap before it takes the tap for a single one.
    expect(trash.hitTestable(), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.byType(PageView)));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(trash.hitTestable(), findsNothing);
    tester.view
      ..padding = FakeViewPadding.zero
      ..viewPadding = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(snackBar, findsOneWidget);
    final card = snackCard(tester);
    expect(card, before);
    expect(actionBar(tester), barBefore);
    expect(actionBar(tester).top - card.bottom, closeTo(10, 1));
  });
}
