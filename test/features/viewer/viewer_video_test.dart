import 'package:clean_gallery/core/media/duplicates.dart';
import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/domain/media_item.dart';
import 'package:clean_gallery/features/viewer/group_strip.dart';
import 'package:clean_gallery/features/viewer/viewer_screen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// A fake player platform: no other way to give the viewer a ready video.
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

/// A player platform where every video is ready at once, and nothing plays.
class _FakeVideoPlatform extends VideoPlayerPlatform {
  @override
  Future<void> init() async {}

  @override
  Future<void> dispose(int playerId) async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => 1;

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(minutes: 1),
      size: const Size(1920, 1080),
    ),
  );

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> play(int playerId) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<Duration> getPosition(int playerId) async =>
      const Duration(seconds: 10);

  @override
  Widget buildView(int playerId) => const SizedBox();

  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

/// A source that gives every video an address, so the page opens a player.
class _VideoSource extends FakeMediaSource {
  _VideoSource({required super.items});

  @override
  Future<Uri?> videoUri(MediaItem item) async =>
      Uri.parse('content://video/${item.id}');
}

void main() {
  testApp('the video controls stay above the action bar, 48 dp inset', (
    tester,
  ) async {
    final previous = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = _FakeVideoPlatform();
    addTearDown(() => VideoPlayerPlatform.instance = previous);
    tester.view
      ..padding = const FakeViewPadding(bottom: 144)
      ..viewPadding = const FakeViewPadding(bottom: 144);
    addTearDown(tester.view.reset);
    await pumpTestApp(
      tester,
      media: _VideoSource(
        items: [testItem(1, duration: const Duration(minutes: 1))],
      ),
    );
    await tester.tap(find.byIcon(Icons.smart_display_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MediaThumbnail).first);
    await tester.pumpAndSettle();
    expect(find.byType(ViewerScreen), findsOneWidget);

    final bar = tester.getRect(find.byKey(viewerActionBarKey));
    final slider = find.byType(Slider);
    final mute = find.byTooltip('Mute');
    final rotate = find.byTooltip('Rotate');
    for (final control in [slider, mute, rotate]) {
      expect(control, findsOneWidget);
      expect(control.hitTestable(), findsOneWidget);
      expect(tester.getRect(control).bottom, lessThanOrEqualTo(bar.top));
    }
    // 16 dp of room above the action bar, the inset counted once.
    expect(bar.top - tester.getRect(slider).bottom, closeTo(16, 1));
    // And the trash button of the bar itself can still be reached.
    expect(
      find.byIcon(Icons.delete_outline_rounded).hitTestable(),
      findsOneWidget,
    );
  });

  testApp('a video of a group in clean mode: no strip, nothing overlaps', (
    tester,
  ) async {
    final previous = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = _FakeVideoPlatform();
    addTearDown(() => VideoPlayerPlatform.instance = previous);
    final now = DateTime.now();
    // Videos 1 and 3 are identical copies; 2, unrelated, keeps them apart
    // in the grid.
    final media = _VideoSource(
      items: [
        testItem(
          1,
          takenAt: now,
          sizeBytes: 2000,
          duration: const Duration(minutes: 1),
        ),
        testItem(
          2,
          takenAt: now.subtract(const Duration(minutes: 1)),
          duration: const Duration(minutes: 1),
        ),
        testItem(
          3,
          takenAt: now.subtract(const Duration(minutes: 2)),
          sizeBytes: 2000,
          duration: const Duration(minutes: 1),
        ),
      ],
    );
    media.hashes
      ..['1'] = 'same'
      ..['3'] = 'same';
    await pumpTestApp(tester, media: media);
    // The videos do form a group, so a strip could show.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp).first),
    );
    final groups = (await tester.runAsync(
      () => container.read(libraryGroupsByItemProvider.future),
    ))!;
    expect(groups['1']?.items.map((i) => i.id), unorderedEquals(['1', '3']));

    await tester.tap(find.byIcon(Icons.smart_display_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MediaThumbnail).first);
    await tester.pumpAndSettle();
    expect(find.byType(ViewerScreen), findsOneWidget);

    // The strip never shows on a video, with the controls or without.
    expect(find.byType(GroupStrip), findsNothing);
    await tester.tapAt(
      tester.getCenter(find.byType(PageView)) + const Offset(0, -200),
    );
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.byType(GroupStrip), findsNothing);
    // The playback controls and the bar leave together, as before.
    expect(find.byType(Slider).hitTestable(), findsNothing);
    expect(
      find.byIcon(Icons.delete_outline_rounded).hitTestable(),
      findsNothing,
    );
  });
}
