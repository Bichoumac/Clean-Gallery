import 'package:clean_gallery/core/media/media_thumbnail.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/settings/app_settings.dart';
import 'package:clean_gallery/features/viewer/viewer_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

/// The group strip with Android's trash (issue #28): a declined take-out
/// changes nothing.
void main() {
  final now = DateTime.now();

  testApp('a declined restore from the strip leaves the photo trashed', (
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
          isFavorite: true,
        ),
      ],
    );
    media.hashes
      ..['1'] = 'same'
      ..['3'] = 'same';
    final bridge = FakePlatformBridge()..trashAnswers.addAll([true, false]);
    await pumpTestApp(
      tester,
      media: media,
      bridge: bridge,
      settings: const AppSettings(trashDestination: TrashDestination.system),
      overrides: [systemTrashFlagProvider.overrideWithValue(true)],
    );
    await tester.tap(find.byType(MediaThumbnail).first);
    await tester.pumpAndSettle();
    expect(find.byType(ViewerScreen), findsOneWidget);
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    final trashedMark = find.bySemanticsLabel('in the trash, tap to restore');
    expect(trashedMark, findsOneWidget);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();

    expect(find.text('Nothing was restored.'), findsOneWidget);
    expect(trashedMark, findsOneWidget);
    expect(bridge.trashRequests, [('1', true), ('1', false)]);
  });
}
