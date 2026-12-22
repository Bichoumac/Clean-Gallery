import 'dart:async';

import 'package:clean_gallery/core/media/media_actions.dart';
import 'package:clean_gallery/core/media/media_index.dart';
import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/media/selection_bar.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/settings/app_settings.dart';
import 'package:clean_gallery/core/settings/settings_controller.dart';
import 'package:clean_gallery/domain/enums.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:clean_gallery/features/editor/editor_screen.dart';
import 'package:clean_gallery/features/onboarding/onboarding_controller.dart';
import 'package:clean_gallery/features/slideshow/slideshow_screen.dart';
import 'package:clean_gallery/features/swipe/swipe_session.dart';
import 'package:clean_gallery/features/swipe/swipe_source.dart';
import 'package:clean_gallery/features/viewer/info_panel.dart';
import 'package:clean_gallery/features/viewer/viewer_screen.dart';
import 'package:clean_gallery/features/viewer/zoomable_image.dart';
import 'package:clean_gallery/platform/permission_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

/// Android shows one request at a time and refuses the others as "busy";
/// each waits for an answer in [answers].
class _OnePromptBridge extends FakePlatformBridge {
  final answers = <Completer<bool>>[];
  bool _open = false;

  @override
  Future<bool> trashMedia(List<MediaItem> items, {required bool trash}) async {
    if (_open) throw PlatformException(code: 'busy');
    _open = true;
    final answer = Completer<bool>();
    answers.add(answer);
    try {
      return await answer.future;
    } finally {
      _open = false;
    }
  }
}

/// A source whose pictures cannot be read.
class _UnreadableSource extends FakeMediaSource {
  _UnreadableSource({super.items});

  @override
  ImageProvider preview(MediaItem item, {required int longestSide}) =>
      MemoryImage(Uint8List.fromList([longestSide % 7]));
}

/// The bugs fixed in 1.2.1, see `docs/bug-hunt-1.2.1.md`. Each test failed on
/// 1.2.0.
void main() {
  final today = DateTime.now();
  final now = DateTime(today.year, today.month, today.day, 12);

  FakeMediaSource source({int count = 4}) => FakeMediaSource(
    items: [
      for (var id = 1; id <= count; id++)
        testItem(
          id,
          takenAt: now.subtract(Duration(minutes: id)),
          sizeBytes: id,
        ),
    ],
  );

  final thumbs = find.byType(MediaThumbnail);

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp).first));

  String shownName(WidgetTester tester) =>
      tester.widget<Text>(find.textContaining('IMG_').first).data!;

  Future<void> sync(WidgetTester tester) async {
    // In the fake clock, like the app's own syncs.
    unawaited(containerOf(tester).read(mediaIndexProvider.notifier).sync());
    await tester.pumpAndSettle();
  }

  group("Android's prompts", () {
    late _OnePromptBridge bridge;
    late ProviderContainer container;
    const all = SwipeSource.allPhotos();

    setUp(() async {
      final db = inMemoryDatabase();
      addTearDown(db.close);
      bridge = _OnePromptBridge();
      container = ProviderContainer(
        overrides: [
          initialAppSettingsProvider.overrideWithValue(const AppSettings()),
          systemTrashFlagProvider.overrideWithValue(true),
          appDatabaseProvider.overrideWithValue(db),
          mediaSourceProvider.overrideWithValue(source()),
          permissionServiceProvider.overrideWithValue(FakePermissionService()),
          platformBridgeProvider.overrideWithValue(bridge),
        ],
      );
      addTearDown(container.dispose);
      await container.read(mediaIndexProvider.notifier).sync();
      container.listen(swipeSessionProvider(all), (_, _) {});
      await container.read(swipeSessionProvider(all).future);
    });

    test('a second trash waits for the first prompt', () async {
      final actions = container.read(mediaActionsProvider);
      final first = actions.trash([testItem(1)]);
      final second = actions.trash([testItem(2)]);
      await pumpEventQueue();
      expect(bridge.answers, hasLength(1));
      bridge.answers.single.complete(true);
      await pumpEventQueue();
      bridge.answers.last.complete(true);
      expect((await first).ids, ['1']);
      expect((await second).ids, ['2'], reason: 'not refused as busy');
    });

    test('a declined card comes back, not the one sorted after it', () async {
      final session = container.read(swipeSessionProvider(all).notifier);
      final start = container.read(swipeSessionProvider(all)).value!;
      final [declined, kept, ...] = start.remaining;
      final trash = session.decide(SwipeAction.trash);
      await pumpEventQueue();
      await session.decide(SwipeAction.keep);
      bridge.answers.single.complete(false);
      expect(await trash, isFalse);
      final state = container.read(swipeSessionProvider(all)).value!;
      expect(state.current!.id, declined.id);
      expect(state.decided(SwipeAction.keep).single.id, kept.id);
    });

    test('a large batch of favorites goes in several requests', () async {
      final items = [for (var id = 1; id <= 2500; id++) testItem(id)];
      await container
          .read(mediaActionsProvider)
          .setFavorite(items, favorite: true);
      final sizes = [
        for (final (ids, _) in bridge.favoriteRequests) ids.length,
      ];
      expect(sizes, [1000, 1000, 500]);
    });
  });

  testApp('a trash while zoomed does not block the next photo', (tester) async {
    await pumpTestApp(tester, media: source());
    await tester.tap(thumbs.first);
    await tester.pumpAndSettle();
    final center = tester.getCenter(find.byType(ZoomableImage).first);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move to trash'));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_2.jpg');
    await tester.flingFrom(const Offset(300, 300), const Offset(-250, 0), 1500);
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_3.jpg');
  });

  testApp('a new photo does not change the one shown', (tester) async {
    final media = source();
    await pumpTestApp(tester, media: media);
    await tester.tap(thumbs.at(1));
    await tester.pumpAndSettle();
    expect(shownName(tester), 'IMG_2.jpg');
    media.items = [testItem(9, takenAt: now, sizeBytes: 9), ...media.items];
    await sync(tester);
    expect(shownName(tester), 'IMG_2.jpg');
    expect(find.byType(ViewerScreen), findsOneWidget);
  });

  testApp('a selected photo that leaves by a sync ends the selection', (
    tester,
  ) async {
    final media = source();
    await pumpTestApp(tester, media: media);
    await tester.longPress(thumbs.first);
    await tester.pumpAndSettle();
    expect(find.byType(SelectionBar), findsOneWidget);
    media.items = media.items.sublist(1);
    await sync(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(SelectionBar), findsNothing);
  });

  testApp('leaving the app pauses the slideshow and its music', (tester) async {
    final music = FakeMusicPlayer();
    await pumpTestApp(tester, media: source(), music: music);
    await tester.longPress(thumbs.first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Slideshow'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Start'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(SlideshowScreen), findsOneWidget);
    expect(music.paused, isFalse);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(music.paused, isTrue);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    expect(music.paused, isTrue, reason: 'the user resumes it');
  });

  testApp('the editor says when a photo cannot be read', (tester) async {
    final media = _UnreadableSource(items: source().items);
    await pumpTestApp(tester, media: media);
    await tester.tap(thumbs.first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    tester.takeException();
    expect(
      find.descendant(
        of: find.byType(EditorScreen),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    expect(find.textContaining("can't be read"), findsOneWidget);
  });

  testApp('the share sheet fits in landscape at a large text size', (
    tester,
  ) async {
    await pumpTestApp(tester, media: source());
    tester.view.physicalSize = const Size(2400, 1080);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    tester.takeException();
    await tester.longPress(thumbs.first);
    await tester.pumpAndSettle();
    tester.takeException();
    await tester.tap(find.byTooltip('Share'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final share = find.widgetWithText(FilledButton, 'Share');
    await tester.ensureVisible(share);
    await tester.pumpAndSettle();
    expect(share.hitTestable(), findsOneWidget);
  });

  test('coming back from the settings updates the onboarding', () async {
    final permissions = FakePermissionService(result: MediaAccess.denied);
    final container = ProviderContainer(
      overrides: [permissionServiceProvider.overrideWithValue(permissions)],
    );
    addTearDown(container.dispose);
    container.listen(onboardingControllerProvider, (_, _) {});
    final controller = container.read(onboardingControllerProvider.notifier);
    await controller.requestMediaAccess();
    permissions.result = MediaAccess.granted;
    await controller.refreshAccess();
    expect(
      container.read(onboardingControllerProvider).mediaAccess,
      MediaAccess.granted,
    );
  });

  test('leaving the onboarding during the prompt is not an error', () async {
    final container = ProviderContainer(
      overrides: [
        permissionServiceProvider.overrideWithValue(FakePermissionService()),
      ],
    );
    final request = container
        .read(onboardingControllerProvider.notifier)
        .requestMediaAccess();
    container.dispose();
    await request;
  });

  test('long exposures are written in seconds', () {
    expect(formatShutter(0.8, 'en'), '0.8 s');
    expect(formatShutter(0.5, 'en'), '0.5 s');
    expect(formatShutter(0.25, 'en'), '1/4 s');
    expect(formatShutter(1 / 250, 'en'), '1/250 s');
    expect(formatShutter(2, 'en'), '2 s');
  });
}
