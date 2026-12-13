import 'dart:async';

import 'package:clean_gallery/core/app_links.dart';
import 'package:clean_gallery/core/database/settings_repository.dart';
import 'package:clean_gallery/core/settings/app_settings.dart';
import 'package:clean_gallery/features/updates/release_version.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  group('version comparison', () {
    test('compares numbers, not text', () {
      expect(isNewerRelease('1.10.0', '1.9.0'), isTrue);
      expect(isNewerRelease('1.9.0', '1.10.0'), isFalse);
    });

    test('accepts a v prefix and a build number', () {
      expect(isNewerRelease('v1.2.0', '1.1.0+2'), isTrue);
      expect(isNewerRelease('V2.0.0', 'v1.9.9'), isTrue);
    });

    test('the same version, an older one or a pre-release is not newer', () {
      expect(isNewerRelease('v1.1.0', '1.1.0+2'), isFalse);
      expect(isNewerRelease('v1.0.9', '1.1.0'), isFalse);
      expect(isNewerRelease('v2.0.0-beta.1', '1.1.0'), isFalse);
    });

    test('text that is not a version is never newer', () {
      expect(isNewerRelease('nightly', '1.1.0'), isFalse);
      expect(isNewerRelease('v2.0.0', ''), isFalse);
    });

    test('short versions count missing parts as zero', () {
      expect(isNewerRelease('v2', '1.9.9'), isTrue);
      expect(isNewerRelease('v1.1', '1.1.0'), isFalse);
    });
  });

  group('weekly release check', () {
    final start = DateTime(2026, 12, 13, 10);
    const enabled = AppSettings(releaseCheckEnabled: true);

    Future<void> resume(WidgetTester tester) async {
      final binding = tester.binding;
      [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ].forEach(binding.handleAppLifecycleStateChanged);
      await tester.pumpAndSettle();
    }

    testApp('is off by default: nothing is requested', (tester) async {
      final releases = FakeReleaseChecker(tag: 'v9.0.0');
      await pumpTestApp(tester, releases: releases, clock: () => start);
      expect(releases.requests, 0);
      expect(find.text('Version 9.0.0 is available'), findsNothing);
    });

    testApp('a newer release shows the version and opens its page', (
      tester,
    ) async {
      final releases = FakeReleaseChecker(tag: 'v1.10.0');
      final bridge = FakePlatformBridge();
      final db = inMemoryDatabase();
      addTearDown(db.close);
      await pumpTestApp(
        tester,
        settings: enabled,
        releases: releases,
        bridge: bridge,
        database: db,
        clock: () => start,
      );
      expect(releases.requests, 1);
      expect(find.text('Version 1.10.0 is available'), findsOneWidget);

      await tester.tap(find.text('View release'));
      await tester.pumpAndSettle();
      expect(bridge.openedLinks, [AppLinks.release('v1.10.0')]);
      expect(
        bridge.openedLinks.single.toString(),
        'https://github.com/Bichoumac/Clean-Gallery/releases/tag/v1.10.0',
      );
      final repository = SettingsRepository(db);
      expect(await repository.read(SettingKeys.dismissedRelease), '1.10.0');
      expect(
        await repository.read(SettingKeys.lastReleaseCheck),
        start.toIso8601String(),
      );
    });

    testApp('a release that is not newer shows nothing', (tester) async {
      final releases = FakeReleaseChecker(tag: 'v1.0.0');
      await pumpTestApp(
        tester,
        settings: enabled,
        releases: releases,
        clock: () => start,
      );
      expect(releases.requests, 1);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testApp('a version already shown is not offered again', (tester) async {
      final releases = FakeReleaseChecker(tag: 'v1.10.0');
      var now = start;
      await pumpTestApp(
        tester,
        settings: enabled,
        releases: releases,
        clock: () => now,
      );
      expect(find.text('Version 1.10.0 is available'), findsOneWidget);
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();

      now = start.add(const Duration(days: 8));
      await resume(tester);
      expect(releases.requests, 2);
      expect(find.byType(AlertDialog), findsNothing);

      // A still newer version is offered.
      releases.tag = 'v1.11.0';
      now = now.add(const Duration(days: 8));
      await resume(tester);
      expect(find.text('Version 1.11.0 is available'), findsOneWidget);
    });

    testApp('without a network it is skipped and not retried for a week', (
      tester,
    ) async {
      final releases = FakeReleaseChecker(tag: 'v1.10.0')..offline = true;
      final db = inMemoryDatabase();
      addTearDown(db.close);
      var now = start;
      await pumpTestApp(
        tester,
        settings: enabled,
        releases: releases,
        database: db,
        clock: () => now,
      );
      expect(releases.requests, 1);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        await SettingsRepository(db).read(SettingKeys.lastReleaseCheck),
        start.toIso8601String(),
      );

      now = start.add(const Duration(days: 6, hours: 23));
      await resume(tester);
      expect(releases.requests, 1);

      releases.offline = false;
      now = start.add(const Duration(days: 7));
      await resume(tester);
      expect(releases.requests, 2);
      expect(find.text('Version 1.10.0 is available'), findsOneWidget);
    });

    testApp('the time is saved before the request, not after it', (
      tester,
    ) async {
      // A request that never ends: the time must already be stored.
      final releases = FakeReleaseChecker()
        ..pending = Completer<String?>().future;
      final db = inMemoryDatabase();
      addTearDown(db.close);
      await pumpTestApp(
        tester,
        settings: enabled,
        releases: releases,
        database: db,
        clock: () => start,
      );
      expect(releases.requests, 1);
      expect(
        await SettingsRepository(db).read(SettingKeys.lastReleaseCheck),
        start.toIso8601String(),
      );
    });

    testApp('a last check in the future (clock set back) is due: it runs', (
      tester,
    ) async {
      final releases = FakeReleaseChecker(tag: 'v1.10.0');
      await pumpTestApp(
        tester,
        settings: AppSettings(
          releaseCheckEnabled: true,
          lastReleaseCheck: start.add(const Duration(days: 2)),
        ),
        releases: releases,
        clock: () => start,
      );
      expect(releases.requests, 1);
      expect(find.text('Version 1.10.0 is available'), findsOneWidget);
    });

    testApp('not due yet: no request', (tester) async {
      final releases = FakeReleaseChecker(tag: 'v1.10.0');
      await pumpTestApp(
        tester,
        settings: AppSettings(
          releaseCheckEnabled: true,
          lastReleaseCheck: start.subtract(const Duration(days: 3)),
        ),
        releases: releases,
        clock: () => start,
      );
      expect(releases.requests, 0);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testApp('turning the switch on in Settings is saved', (tester) async {
      final db = inMemoryDatabase();
      addTearDown(db.close);
      await pumpTestApp(tester, database: db);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      final tile = find.text('Check for new releases');
      await tester.scrollUntilVisible(
        tile,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      // The longer retention help text moved it to the screen's edge.
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(
        await SettingsRepository(db).read(SettingKeys.releaseCheckEnabled),
        'true',
      );
    });
  });
}
