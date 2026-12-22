import 'dart:io';

import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/media/selection_bar.dart';
import 'package:clean_gallery/core/router/app_router.dart';
import 'package:clean_gallery/core/settings/app_settings.dart';
import 'package:clean_gallery/domain/album.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:clean_gallery/features/cleanup/cleanup_lists.dart';
import 'package:clean_gallery/features/slideshow/slideshow_builder.dart';
import 'package:clean_gallery/features/swipe/swipe_screen.dart';
import 'package:clean_gallery/features/swipe/swipe_source.dart';
import 'package:clean_gallery/platform/permission_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

/// Every screen on a small phone, in landscape and with large text, in the
/// longer of the two languages (French): nothing may overflow.
///
/// Uses the app's real fonts: the letters of the test font are much wider.
void main() {
  setUpAll(() async {
    const fonts = {
      'Manrope': 'manrope/Manrope-Variable.ttf',
      'Bricolage Grotesque':
          'bricolage_grotesque/BricolageGrotesque-Variable.ttf',
    };
    for (final MapEntry(:key, :value) in fonts.entries) {
      final bytes = await File('assets/fonts/$value').readAsBytes();
      await (FontLoader(
        key,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  final today = DateTime.now();
  final now = DateTime(today.year, today.month, today.day, 12);
  final items = [
    for (var id = 1; id <= 9; id++)
      testItem(
        id,
        takenAt: now.subtract(Duration(minutes: id)),
        sizeBytes:
            90000000 *
            switch (id) {
              1 || 2 || 4 => 1,
              5 || 6 => 2,
              _ => id,
            },
        relativePath: id > 6 ? 'Pictures/Screenshots/' : 'DCIM/Camera/',
        duration: id == 3 ? const Duration(minutes: 72) : null,
      ),
    // A memory: a year ago today.
    for (var id = 10; id <= 16; id++)
      testItem(id, takenAt: DateTime(now.year - 1, now.month, now.day, 9, id)),
  ];

  FakeMediaSource source() =>
      FakeMediaSource(
          items: items,
          folders: [
            for (final (i, name) in const [
              'Captures d’écran du téléphone',
              'WhatsApp Images',
              'Vacances',
            ].indexed)
              Album(id: 'f$i', name: name, count: 0),
          ],
          folderItems: {
            'f0': items.sublist(6, 9),
            'f1': [items[4]],
            'f2': [items[5]],
          },
        )
        ..hashes.addAll({'1': 'a', '2': 'a', '4': 'a', '5': 'b', '6': 'b'})
        ..positions.addAll({'1': (latitude: 48.85, longitude: 2.35)});

  /// Name of the screen, where it is, and buttons to press once there.
  final screens = <(String, String, Object?, List<String>)>[
    ('camera', AppRoutes.camera, null, []),
    ('sort', AppRoutes.camera, null, ['Trier et filtrer']),
    ('videos', AppRoutes.videos, null, []),
    ('albums', AppRoutes.albums, null, []),
    ('trash', AlbumRoutes.trash, null, []),
    ('slideshows', AlbumRoutes.slideshows, null, []),
    ('memories', AlbumRoutes.memories, null, []),
    ('album', AlbumRoutes.location('f0', 'Captures d’écran'), null, []),
    ('stats', AppRoutes.stats, null, []),
    for (final list in CleanupList.values)
      (list.name, CleanupRoutes.location(list), null, []),
    ('swipe sources', SwipeRoutes.sources, null, []),
    (
      'swipe',
      SwipeRoutes.location(
        SwipeSource.parse('all')!,
        'Captures d’écran du téléphone',
      ),
      null,
      [],
    ),
    ('settings', AppRoutes.settings, null, []),
    ('rituals', AppRoutes.rituals, null, []),
    ('about', AppRoutes.about, null, []),
    ('duplicates', AppRoutes.duplicates, MediaSelection.all, []),
    (
      'merge groups',
      AppRoutes.duplicates,
      MediaSelection.all,
      ['Fusionner des groupes'],
    ),
    ('search', AppRoutes.search, null, []),
    ('map', AppRoutes.map, null, []),
    ('map pick', AppRoutes.mapPick, null, []),
    ('editor', AppRoutes.editor, items.first, []),
    ('scan', AppRoutes.scan, items.first, []),
    (
      'viewer',
      AppRoutes.viewer,
      const ViewerArgs(selection: MediaSelection.all, initialIndex: 6),
      [],
    ),
    (
      'viewer on a group',
      AppRoutes.viewer,
      const ViewerArgs(selection: MediaSelection.all, initialIndex: 0),
      [],
    ),
    for (final button in ['Détails', 'Partager', 'Ajouter à un album'])
      (
        'viewer: $button',
        AppRoutes.viewer,
        const ViewerArgs(selection: MediaSelection.all, initialIndex: 0),
        [button],
      ),
    (
      'slideshow',
      AppRoutes.slideshow,
      const SlideshowArgs(
        source: SelectionSlideshow(
          MediaSelection.all,
          title: 'Tous les médias',
        ),
      ),
      [],
    ),
  ];

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> start(
    WidgetTester tester,
    Size size,
    double scale, {
    FakeMediaSource? media,
    bool onboarded = true,
    MediaAccess access = MediaAccess.granted,
  }) async {
    await pumpTestApp(
      tester,
      media: media ?? source(),
      clock: () => now,
      onboardingCompleted: onboarded,
      permissions: FakePermissionService(result: access),
      settings: const AppSettings(
        trashDestination: TrashDestination.app,
        language: LanguagePreference.french,
      ),
    );
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await settle(tester);
  }

  Future<void> open(WidgetTester tester, String path, Object? extra) async {
    final router = GoRouter.of(tester.element(find.byType(Scaffold).last));
    if (extra == null && !path.startsWith('/map')) {
      router.go(path);
    } else {
      router.push<void>(path, extra: extra).ignore();
    }
    await settle(tester);
  }

  /// Scrolls through the page, to lay out what is below.
  Future<void> scroll(WidgetTester tester, Size size) async {
    for (var i = 0; i < 4; i++) {
      final list = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .hitTestable();
      if (list.evaluate().isEmpty) break;
      await tester.drag(
        list.last,
        Offset(0, -size.height / 2),
        warnIfMissed: false,
      );
      await settle(tester);
    }
  }

  for (final (size, scale) in const [
    (Size(360, 640), 1.0),
    (Size(360, 640), 1.3),
    (Size(360, 640), 2.0),
    (Size(640, 360), 1.0),
    (Size(640, 360), 1.3),
    (Size(640, 360), 2.0),
  ]) {
    group('${size.width.round()}x${size.height.round()}, text ×$scale:', () {
      for (final (name, path, extra, buttons) in screens) {
        testApp('$name fits', (tester) async {
          await start(tester, size, scale);
          await open(tester, path, extra);
          for (final button in buttons) {
            await tester.tap(find.byTooltip(button).last);
            await settle(tester);
          }
          await scroll(tester, size);
          expect(tester.takeException(), isNull);
        });
        // Those that open an item need one.
        if (extra is! MediaItem && extra is! ViewerArgs && buttons.isEmpty) {
          testApp('$name fits when empty', (tester) async {
            await start(tester, size, scale, media: FakeMediaSource());
            await open(tester, path, extra);
            await scroll(tester, size);
            expect(tester.takeException(), isNull);
          });
        }
      }

      testApp('onboarding fits', (tester) async {
        await start(tester, size, scale, onboarded: false);
        await scroll(tester, size);
        expect(tester.takeException(), isNull);
      });

      testApp('no access fits', (tester) async {
        await start(tester, size, scale, access: MediaAccess.denied);
        await scroll(tester, size);
        expect(tester.takeException(), isNull);
      });

      testApp('a selection fits', (tester) async {
        await start(tester, size, scale);
        final photos = find.byType(MediaThumbnail).hitTestable();
        for (var i = 0; i < 10 && photos.evaluate().isEmpty; i++) {
          await tester.drag(
            find.byType(CustomScrollView).first,
            const Offset(0, -80),
          );
          await settle(tester);
        }
        await tester.longPress(photos.first);
        await settle(tester);
        expect(find.byType(SelectionBar), findsOneWidget);
        // The bar may cover the only photo in view.
        if (photos.evaluate().isNotEmpty) await tester.tap(photos.last);
        await settle(tester);
        expect(tester.takeException(), isNull);
      });

      testApp('the end of a swipe session fits', (tester) async {
        await start(
          tester,
          size,
          scale,
          media: FakeMediaSource(items: [items.first]),
        );
        await open(
          tester,
          SwipeRoutes.location(SwipeSource.parse('all')!, 'Photos'),
          null,
        );
        await tester.fling(
          find.byType(SwipeScreen),
          const Offset(300, 0),
          2000,
        );
        await settle(tester);
        await scroll(tester, size);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
