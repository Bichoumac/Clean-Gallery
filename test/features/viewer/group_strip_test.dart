import 'dart:async';

import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/router/app_router.dart';
import 'package:clean_gallery/domain/album.dart';
import 'package:clean_gallery/features/viewer/group_strip.dart';
import 'package:clean_gallery/features/viewer/viewer_screen.dart';
import 'package:clean_gallery/features/viewer/zoomable_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  final now = DateTime.now();

  // 1 and 3 are identical copies (3, a favorite, is the best), with 2, an
  // unrelated photo, between them so they do not stack in the grid.
  FakeMediaSource source() {
    final media = FakeMediaSource(
      items: [
        testItem(1, takenAt: now, sizeBytes: 2000),
        testItem(2, takenAt: now.subtract(const Duration(minutes: 1))),
        testItem(
          3,
          takenAt: now.subtract(const Duration(minutes: 2)),
          sizeBytes: 2000,
          isFavorite: true,
        ),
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

  /// File name in the viewer's top bar.
  String shownName(WidgetTester tester) =>
      tester.widget<Text>(find.textContaining('IMG_').first).data!;

  testApp('a photo of a group shows the group, its best one marked', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    expect(find.byType(GroupStrip), findsOneWidget);
    expect(find.text('2 duplicates'), findsOneWidget);
    expect(find.bySemanticsLabel('Best'), findsOneWidget);
  });

  final thumbsRow = find.descendant(
    of: find.byType(GroupStrip),
    matching: find.byType(ListView),
  );

  testApp('a tall screen shows the thumbnails row, in portrait and in '
      'landscape at 500 dp', (tester) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    expect(thumbsRow, findsOneWidget);
    expect(find.bySemanticsLabel('Best'), findsOneWidget);

    // Landscape, 800x500 dp: the first height that keeps the thumbnails.
    tester.view.physicalSize = const Size(2400, 1500);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    expect(thumbsRow, findsOneWidget);
  });

  testApp('a short screen (800x360) shows the title, Trash and Keep without '
      'the thumbnails; swiping still moves through the grid', (tester) async {
    await pumpTestApp(tester, media: source());
    // After pumpTestApp, which sets a portrait view.
    tester.view.physicalSize = const Size(2400, 1080);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    await openPhoto(tester, 0);
    expect(find.byType(GroupStrip), findsOneWidget);
    expect(thumbsRow, findsNothing);
    expect(find.text('2 duplicates'), findsOneWidget);
    expect(find.text('Trash').hitTestable(), findsOneWidget);
    expect(find.text('Keep').hitTestable(), findsOneWidget);
    // From well above the strip, so a change of its height does not matter.
    await tester.flingFrom(const Offset(400, 80), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_2.jpg');
  });

  testApp('large text makes the strip short on a screen that is tall enough '
      'at the normal size (item 8)', (tester) async {
    await pumpTestApp(tester, media: source());
    // 800x700 dp: 500 dp are enough at the normal text size.
    tester.view.physicalSize = const Size(2400, 2100);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await openPhoto(tester, 0);
    expect(find.byType(GroupStrip), findsOneWidget);
    expect(thumbsRow, findsNothing);
  });

  testApp('the room under the top inset decides, not the screen height '
      '(item 8)', (tester) async {
    await pumpTestApp(tester, media: source());
    // 800x540 dp with a 60 dp status bar: 480 dp are left.
    tester.view
      ..physicalSize = const Size(2400, 1620)
      ..padding = const FakeViewPadding(top: 180)
      ..viewPadding = const FakeViewPadding(top: 180);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    await openPhoto(tester, 0);
    expect(find.byType(GroupStrip), findsOneWidget);
    expect(thumbsRow, findsNothing);
  });

  testApp('a tall screen at a large text size draws the strip without '
      'overflow (item 8)', (tester) async {
    await pumpTestApp(tester, media: source());
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await openPhoto(tester, 0);
    expect(find.byType(GroupStrip), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testApp('a photo outside any group has no strip', (tester) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 1);
    expect(find.byType(GroupStrip), findsNothing);
  });

  // The action bar's button, not the strip's.
  final trashButton = find.descendant(
    of: find.byKey(viewerActionBarKey),
    matching: find.byIcon(Icons.delete_outline_rounded),
  );

  testApp('after a trash from the action bar the strip of the next photo '
      'shows at once (a group of two)', (tester) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 1);
    expect(find.byType(GroupStrip), findsNothing);

    await tester.tap(trashButton);
    await tester.pumpAndSettle();
    // Photo 3 is now shown: its strip is there, with no swipe.
    expect(shownName(tester), 'IMG_3.jpg');
    expect(find.byType(GroupStrip), findsOneWidget);
    expect(find.text('2 duplicates'), findsOneWidget);
  });

  testApp('after a trash from the action bar the strip of a group of three '
      'shows at once', (tester) async {
    final media = FakeMediaSource(
      items: [
        testItem(1, takenAt: now),
        testItem(
          2,
          takenAt: now.subtract(const Duration(minutes: 1)),
          sizeBytes: 2000,
        ),
        testItem(
          3,
          takenAt: now.subtract(const Duration(minutes: 2)),
          sizeBytes: 2000,
        ),
        testItem(
          4,
          takenAt: now.subtract(const Duration(minutes: 3)),
          sizeBytes: 2000,
        ),
      ],
    );
    media.hashes
      ..['2'] = 'same'
      ..['3'] = 'same'
      ..['4'] = 'same';
    await pumpTestApp(tester, media: media);
    await openPhoto(tester, 0);
    expect(find.byType(GroupStrip), findsNothing);

    await tester.tap(trashButton);
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_2.jpg');
    expect(find.byType(GroupStrip), findsOneWidget);
    expect(find.text('3 duplicates'), findsOneWidget);
  });

  testApp('after a trash from the action bar no strip shows on a photo '
      'outside any group', (tester) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    expect(find.byType(GroupStrip), findsOneWidget);

    await tester.tap(trashButton);
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_2.jpg');
    expect(find.byType(GroupStrip), findsNothing);
  });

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

  /// Ids trashed from the strip, as the strip shows them.
  Set<String> dimmed(WidgetTester tester) =>
      tester.widget<GroupStrip>(find.byType(GroupStrip)).trashed;

  testApp('after a trash from the strip with nothing left to sort, a later '
      'trash from the action bar looks the group up again', (tester) async {
    await pumpTestApp(tester, media: source5());
    await openPhoto(tester, 0);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_3.jpg');
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    // Nothing left to sort: photo 4 shows, with the strip and its Undo.
    expect(shownName(tester), 'IMG_4.jpg');
    expect(find.byType(GroupStrip), findsOneWidget);
    expect(dimmed(tester), {'3'});

    await tester.tap(trashButton);
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_5.jpg');
    expect(find.byType(GroupStrip), findsNothing);
  });

  testApp('trashing the two photos of the strip keeps them dimmed with their '
      'Undo, which restores the last', (tester) async {
    await pumpTestApp(tester, media: source5());
    await openPhoto(tester, 0);
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_3.jpg');
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupStrip), findsOneWidget);
    expect(dimmed(tester), {'1', '3'});

    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(find.byType(GroupStrip), findsOneWidget);
    expect(dimmed(tester), {'1'});
    expect(shownName(tester), 'IMG_3.jpg');
  });

  testApp('restoring the first photo of the strip from its thumbnail keeps '
      'the strip and the other trashed photo', (tester) async {
    await pumpTestApp(tester, media: source5());
    await openPhoto(tester, 0);
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_4.jpg');
    expect(dimmed(tester), {'1', '3'});

    // Photo 1 comes back before the photo shown: the page that shows the
    // restored photo is not in the strip while the list grows.
    final strip = tester.widget<GroupStrip>(find.byType(GroupStrip));
    strip.onRestore(strip.group.items.firstWhere((i) => i.id == '1'));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_1.jpg');
    expect(find.byType(GroupStrip), findsOneWidget);
    expect(dimmed(tester), {'3'});
  });

  testApp('the next photo to sort takes the place of the trashed one: a later '
      'trash from the action bar looks the group up again', (tester) async {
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

    // Trash 2 from the strip: 3 takes its place in the list.
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_3.jpg');
    expect(find.byType(GroupStrip), findsOneWidget);

    // Trash 3 from the action bar: photo 4 is outside the group.
    await tester.tap(trashButton);
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_4.jpg');
    expect(find.byType(GroupStrip), findsNothing);
  });

  testApp('a next photo to sort that the viewer does not list does not block '
      'the lookup after a later trash', (tester) async {
    // The group is {1, 2}; the viewer lists 1, 3 and 4 only.
    final media = FakeMediaSource(
      items: [
        testItem(1, takenAt: now, sizeBytes: 2000),
        testItem(
          2,
          takenAt: now.subtract(const Duration(minutes: 5)),
          sizeBytes: 2000,
        ),
        testItem(3, takenAt: now.subtract(const Duration(minutes: 9))),
        testItem(4, takenAt: now.subtract(const Duration(minutes: 20))),
      ],
    );
    media.hashes
      ..['1'] = 'same'
      ..['2'] = 'same';
    await pumpTestApp(tester, media: media);
    unawaited(
      GoRouter.of(tester.element(find.byType(Scaffold).first)).push(
        AppRoutes.viewer,
        extra: const ViewerArgs(
          selection: MediaSelection(ids: ['1', '3', '4']),
          initialIndex: 0,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_1.jpg');
    expect(find.byType(GroupStrip), findsOneWidget);

    // Trash 1 from the strip: photo 2, the next to sort, is not listed.
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_3.jpg');

    // Trash 3 from the action bar: photo 4 is in no group.
    await tester.tap(trashButton);
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_4.jpg');
    expect(find.byType(GroupStrip), findsNothing);
  });

  testApp('a thumbnail of the strip shows that photo', (tester) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    expect(shownName(tester), 'IMG_1.jpg');
    await tester.tap(find.bySemanticsLabel('Best'));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_3.jpg');
    expect(find.byType(GroupStrip), findsOneWidget);
  });

  testApp('Trash moves the photo to the trash and shows the next; Undo '
      'brings it back', (tester) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_3.jpg');
    // The trashed photo stays in the strip, dimmed.
    expect(
      find.bySemanticsLabel('in the trash, tap to restore'),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_1.jpg');
    expect(find.bySemanticsLabel('in the trash, tap to restore'), findsNothing);
  });

  testApp('Keep marks the photo and shows the next one to sort', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_3.jpg');
    // The button, and now the kept thumbnail.
    expect(find.bySemanticsLabel('Keep'), findsNWidgets(2));
  });

  /// Taps [position], which on the photo hides or shows the controls (the
  /// photo waits for a double tap before it takes the tap for a single one).
  Future<void> tapAtPoint(WidgetTester tester, Offset position) async {
    await tester.tapAt(position);
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
  }

  /// Taps the photo, which hides or shows the controls.
  Future<void> tapPhoto(WidgetTester tester) =>
      tapAtPoint(tester, tester.getCenter(find.byType(PageView)));

  final actionButtons = find.descendant(
    of: find.byKey(viewerActionBarKey),
    matching: find.byType(IconButton),
  );
  final thumbnails = find.descendant(
    of: find.byType(GroupStrip),
    matching: find.byType(Image),
  );
  Finder trashedThumb() =>
      find.bySemanticsLabel('in the trash, tap to restore');

  /// Largest scale of the photo's transform: above 1 when zoomed.
  double photoScale(WidgetTester tester) => tester
      .widgetList<Transform>(
        find.descendant(
          of: find.byType(ZoomableImage),
          matching: find.byType(Transform),
        ),
      )
      .map((t) => t.transform.getMaxScaleOnAxis())
      .reduce((a, b) => a > b ? a : b);

  /// Opens the viewer on the first photo and puts it in clean mode, and
  /// returns where the action bar and the Keep button were.
  Future<({Rect bar, Rect keep, Rect strip})> openClean(
    WidgetTester tester,
    FakeMediaSource media,
  ) async {
    await pumpTestApp(tester, media: media);
    await openPhoto(tester, 0);
    // Its left end: in clean mode the thumbnails take the middle.
    final bar = Rect.fromCenter(
      center: tester
          .getRect(find.byKey(viewerActionBarKey))
          .centerLeft
          .translate(24, 0),
      width: 8,
      height: 8,
    );
    final keep = tester.getRect(find.text('Keep'));
    final strip = tester.getRect(find.byType(GroupStrip));
    await tapPhoto(tester);
    expect(actionButtons.hitTestable(), findsNothing);
    return (bar: bar, keep: keep, strip: strip);
  }

  testApp('clean mode keeps only the strip thumbnails, tappable', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    expect(actionButtons.hitTestable(), findsWidgets);
    expect(find.text('Trash').hitTestable(), findsOneWidget);

    await tapPhoto(tester);
    expect(find.byType(GroupStrip), findsOneWidget);
    expect(thumbnails.hitTestable(), findsNWidgets(2));
    // The action bar, Keep, Trash and the title are out of reach.
    expect(actionButtons.hitTestable(), findsNothing);
    expect(find.text('Trash').hitTestable(), findsNothing);
    expect(find.text('Keep').hitTestable(), findsNothing);
    expect(find.text('2 duplicates').hitTestable(), findsNothing);
  });

  testApp('a thumbnail in clean mode shows that photo and stays clean', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    await tapPhoto(tester);
    expect(shownName(tester), 'IMG_1.jpg');

    await tester.tap(find.bySemanticsLabel('Best'));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_3.jpg');
    expect(thumbnails.hitTestable(), findsNWidgets(2));
    expect(actionButtons.hitTestable(), findsNothing);
    expect(find.text('Trash').hitTestable(), findsNothing);
  });

  testApp('tapping the photo toggles the controls, the thumbnails stay', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    await tapPhoto(tester);
    expect(actionButtons.hitTestable(), findsNothing);
    await tapPhoto(tester);
    expect(actionButtons.hitTestable(), findsWidgets);
    expect(find.text('Keep').hitTestable(), findsOneWidget);
    expect(thumbnails.hitTestable(), findsNWidgets(2));
    await tapPhoto(tester);
    expect(actionButtons.hitTestable(), findsNothing);
    expect(thumbnails.hitTestable(), findsNWidgets(2));
  });

  testApp('a photo outside any group shows no strip in clean mode', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 1);
    await tapPhoto(tester);
    expect(find.byType(GroupStrip), findsNothing);
    expect(actionButtons.hitTestable(), findsNothing);
  });

  testApp('clean mode: a tap where the action bar was shows the controls', (
    tester,
  ) async {
    final where = await openClean(tester, source());
    await tapAtPoint(tester, where.bar.center);
    expect(actionButtons.hitTestable(), findsWidgets);
  });

  testApp('clean mode: a tap where Keep was shows the controls', (
    tester,
  ) async {
    final where = await openClean(tester, source());
    await tapAtPoint(tester, where.keep.center);
    expect(actionButtons.hitTestable(), findsWidgets);
    expect(find.text('Keep').hitTestable(), findsOneWidget);
  });

  testApp('clean mode: a swipe starting in the bar area turns the page', (
    tester,
  ) async {
    final where = await openClean(tester, source());
    expect(shownName(tester), 'IMG_1.jpg');
    await tester.flingFrom(where.bar.center, const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_2.jpg');
    expect(actionButtons.hitTestable(), findsNothing);
  });

  testApp('clean mode: a double tap in the bar area zooms the photo', (
    tester,
  ) async {
    final where = await openClean(tester, source());
    expect(photoScale(tester), closeTo(1, 0.01));
    await tester.tapAt(where.bar.center);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(where.bar.center);
    await tester.pumpAndSettle();
    expect(photoScale(tester), greaterThan(1.5));
  });

  testApp('landscape, clean mode: a tap at the top of the bottom band shows '
      'the controls', (tester) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    await tapPhoto(tester);
    // Turn to 800 × 360 dp: the strip (without its thumbnails, issue #30)
    // and the bar take the lower half.
    tester.view
      ..physicalSize = const Size(2400, 1080)
      ..devicePixelRatio = 3;
    await tester.pumpAndSettle();
    final strip = tester.getRect(find.byType(GroupStrip));
    expect(strip.top, greaterThan(150));
    expect(actionButtons.hitTestable(), findsNothing);
    await tapAtPoint(tester, Offset(strip.center.dx, strip.top + 4));
    expect(actionButtons.hitTestable(), findsWidgets);
  });

  testApp('clean mode hides the controls from the semantics tree', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    // The semantics tree itself (the grid below has its own labels, so
    // look for the viewer's controls by their wording).
    final controls = find.semantics.byLabel(
      RegExp('^(Keep|Trash|Share|Favorite|Edit|Undo|2 duplicates)'),
    );
    expect(controls, findsWidgets);

    await tapPhoto(tester);
    expect(controls, findsNothing);
    // The thumbnails, with their labels, stay.
    expect(find.bySemanticsLabel('Best'), findsOneWidget);

    await tapPhoto(tester);
    expect(controls, findsWidgets);
    handle.dispose();
  });

  testApp('a short screen in clean mode fades the whole bottom block, and a '
      'tap in the band brings the controls back', (tester) async {
    await pumpTestApp(tester, media: source());
    tester.view.physicalSize = const Size(2400, 1080);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    await openPhoto(tester, 0);
    double opacity(Finder of) => tester
        .widgetList<AnimatedOpacity>(
          find.ancestor(of: of, matching: find.byType(AnimatedOpacity)),
        )
        .map((a) => a.opacity)
        .reduce((a, b) => a < b ? a : b);
    expect(opacity(find.byType(GroupStrip)), 1);

    await tapAtPoint(tester, const Offset(400, 100));
    expect(actionButtons.hitTestable(), findsNothing);
    // The block, strip gradient included, is invisible: no dark band.
    expect(opacity(find.byType(GroupStrip)), 0);
    expect(opacity(find.byKey(viewerActionBarKey)), 0);
    // And it takes no tap: the band is the photo's again.
    await tapAtPoint(tester, const Offset(400, 300));
    expect(actionButtons.hitTestable(), findsWidgets);
    expect(opacity(find.byType(GroupStrip)), 1);
  });

  testApp('clean mode fades the rows and the bar, not the thumbnails', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    double opacity(Finder of) => tester
        .widgetList<AnimatedOpacity>(
          find.ancestor(of: of, matching: find.byType(AnimatedOpacity)),
        )
        .map((a) => a.opacity)
        .reduce((a, b) => a < b ? a : b);
    expect(opacity(find.text('Keep')), 1);
    expect(opacity(thumbnails.first), 1);

    await tapPhoto(tester);
    expect(opacity(find.text('Keep')), 0);
    expect(opacity(find.text('2 duplicates')), 0);
    expect(opacity(find.byKey(viewerActionBarKey)), 0);
    expect(opacity(thumbnails.first), 1);
    expect(opacity(thumbnails.last), 1);
  });

  testApp('clean mode: a trashed thumbnail is not restored by a tap', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_3.jpg');
    expect(trashedThumb(), findsOneWidget);

    await tapPhoto(tester);
    await tester.tap(trashedThumb());
    await tester.pumpAndSettle();
    // Still dimmed, nothing restored, nothing shown, still clean.
    expect(trashedThumb(), findsOneWidget);
    expect(shownName(tester), 'IMG_3.jpg');
    expect(actionButtons.hitTestable(), findsNothing);

    // With the controls back, the same tap restores it.
    await tapPhoto(tester);
    await tester.tap(trashedThumb());
    await tester.pumpAndSettle();
    expect(trashedThumb(), findsNothing);
  });

  testApp('clean mode: a group of three switches between its photos', (
    tester,
  ) async {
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
        testItem(
          5,
          takenAt: now.subtract(const Duration(minutes: 4)),
          sizeBytes: 2000,
        ),
      ],
    );
    media.hashes
      ..['1'] = 'same'
      ..['3'] = 'same'
      ..['5'] = 'same';
    await openClean(tester, media);
    expect(thumbnails, findsNWidgets(3));
    final seen = <String>{};
    for (var i = 0; i < 3; i++) {
      await tester.tap(thumbnails.at(i));
      await tester.pumpAndSettle();
      seen.add(shownName(tester));
      expect(thumbnails.hitTestable(), findsNWidgets(3));
      expect(actionButtons.hitTestable(), findsNothing);
    }
    expect(seen, {'IMG_1.jpg', 'IMG_3.jpg', 'IMG_5.jpg'});
  });

  testApp('clean mode: a manual group switches between its photos', (
    tester,
  ) async {
    final media = FakeMediaSource(
      items: [
        for (var id = 1; id <= 5; id++)
          testItem(
            id,
            takenAt: now.subtract(Duration(minutes: id)),
            sizeBytes: id,
          ),
      ],
    );
    await pumpTestApp(tester, media: media);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp).first),
    );
    await tester.runAsync(
      () =>
          container.read(manualGroupRepositoryProvider).create(['1', '3', '5']),
    );
    await tester.pumpAndSettle();
    await openPhoto(tester, 0);
    expect(find.byType(GroupStrip), findsOneWidget);
    expect(find.byTooltip('Remove from group').hitTestable(), findsOneWidget);

    await tapPhoto(tester);
    expect(find.byTooltip('Remove from group').hitTestable(), findsNothing);
    expect(thumbnails.hitTestable(), findsNWidgets(3));
    final seen = <String>{};
    for (var i = 0; i < 3; i++) {
      await tester.tap(thumbnails.at(i));
      await tester.pumpAndSettle();
      seen.add(shownName(tester));
      expect(thumbnails.hitTestable(), findsNWidgets(3));
      expect(actionButtons.hitTestable(), findsNothing);
    }
    expect(seen, {'IMG_1.jpg', 'IMG_3.jpg', 'IMG_5.jpg'});
  });

  testApp('one gradient, gone in clean mode, thumbnails at the bottom', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    final gradient = find.byKey(viewerGradientKey);
    double opacity() => tester
        .widget<AnimatedOpacity>(
          find
              .ancestor(of: gradient, matching: find.byType(AnimatedOpacity))
              .first,
        )
        .opacity;
    // It covers the strip and the action bar: no edge between them.
    final block = tester.getRect(gradient);
    expect(block.top, tester.getRect(find.byType(GroupStrip)).top);
    expect(block.bottom, 800);
    expect(
      find.descendant(
        of: find.byType(GroupStrip),
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).gradient != null,
        ),
      ),
      findsNothing,
    );
    expect(opacity(), 1);
    final before = tester.getRect(thumbnails.first);

    await tapPhoto(tester);
    expect(opacity(), 0);
    final after = tester.getRect(thumbnails.first);
    expect(after.top, greaterThan(before.bottom));
    expect(after.bottom, inInclusiveRange(780, 800));

    await tapPhoto(tester);
    expect(opacity(), 1);
    expect(tester.getRect(thumbnails.first), before);
  });

  testApp('the Best pill is whole, only on the best photo', (tester) async {
    await pumpTestApp(tester, media: source());
    await openPhoto(tester, 0);
    expect(find.text('Best'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Best'));
    await tester.pumpAndSettle();
    final text = tester.renderObject<RenderParagraph>(find.text('Best'));
    expect(
      text.size.width,
      greaterThanOrEqualTo(text.getMaxIntrinsicWidth(99)),
    );
  });
}
