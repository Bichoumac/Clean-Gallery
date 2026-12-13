import 'package:clean_gallery/app.dart';
import 'package:clean_gallery/core/database/app_database.dart';
import 'package:clean_gallery/core/media/duplicates.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/settings/app_settings.dart';
import 'package:clean_gallery/core/settings/settings_controller.dart';
import 'package:clean_gallery/features/map/map_tiles.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// Pumps the whole app with fake services and an in-memory database.
///
/// Pass fakes to inspect or configure them; defaults are an empty library,
/// granted permissions and completed onboarding. Pass [database] to prepare
/// rows before the app starts; the caller then closes it.
Future<void> pumpTestApp(
  WidgetTester tester, {
  bool onboardingCompleted = true,
  FakeMediaSource? media,
  FakePermissionService? permissions,
  FakePlatformBridge? bridge,
  FakeMusicPlayer? music,
  FakeReminderService? reminders,
  FakeReleaseChecker? releases,
  DateTime Function()? clock,
  AppSettings? settings,
  AppDatabase? database,
  List<Override> overrides = const [],
}) async {
  // A phone-sized screen (1080 × 2400 px at 3×), portrait.
  tester.view
    ..physicalSize = const Size(1080, 2400)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final db = database ?? inMemoryDatabase();
  if (database == null) addTearDown(db.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        // Never reach the network for map tiles.
        mapTileProviderProvider.overrideWithValue(BlankTileProvider()),
        mediaSourceProvider.overrideWithValue(media ?? FakeMediaSource()),
        permissionServiceProvider.overrideWithValue(
          permissions ?? FakePermissionService(),
        ),
        platformBridgeProvider.overrideWithValue(
          bridge ?? FakePlatformBridge(),
        ),
        musicPlayerProvider.overrideWithValue(music ?? FakeMusicPlayer()),
        reminderServiceProvider.overrideWithValue(
          reminders ?? FakeReminderService(),
        ),
        // Never reach GitHub.
        releaseCheckerProvider.overrideWithValue(
          releases ?? FakeReleaseChecker(),
        ),
        if (clock != null) clockProvider.overrideWithValue(clock),
        initialOnboardingCompletedProvider.overrideWithValue(
          onboardingCompleted,
        ),
        // Most tests were written for the app trash: it is set here
        // explicitly. Pass `settings` (with the destination) to test Android's.
        initialAppSettingsProvider.overrideWithValue(
          settings ?? const AppSettings(trashDestination: TrashDestination.app),
        ),
        // The fake clock cannot wait for an isolate.
        analysisRunnerProvider.overrideWithValue(
          <R>(work) async => await work(),
        ),
        ...overrides,
      ],
      child: const CleanGalleryApp(),
    ),
  );
  await tester.pumpAndSettle();
}

/// A widget test of the whole app.
///
/// After [body], unmounts the app and lets one frame pass: Drift closes
/// cancelled stream queries on a zero-duration timer, which must run before
/// the test ends, or Flutter reports a pending timer.
void testApp(String description, Future<void> Function(WidgetTester) body) {
  testWidgets(description, (tester) async {
    try {
      await body(tester);
    } finally {
      // Also after a failure, or the pending timer hangs the whole run.
      await tester.pumpWidget(const SizedBox());
      // A real (fake-clock) delay: a zero-length pump does not fire timers
      // created during that frame.
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 1));
    }
  });
}
