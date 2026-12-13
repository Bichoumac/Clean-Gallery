import 'package:clean_gallery/analysis/similarity.dart';
import 'package:clean_gallery/core/database/app_database.dart';
import 'package:clean_gallery/core/database/settings_repository.dart';
import 'package:clean_gallery/core/settings/app_settings.dart';
import 'package:clean_gallery/domain/album.dart';
import 'package:clean_gallery/domain/enums.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';

void main() {
  test('a fresh install has the default settings', () async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    final settings = await SettingsRepository(db).loadAppSettings();
    expect(settings, const AppSettings());
    expect(settings.trashRetentionDays, 30);
    expect(settings.removeGpsOnShare, isTrue);
    expect(settings.defaultColumns, 4);
  });

  group('the trash destination of the first load (ADR 0037)', () {
    test('an empty database, a new install, defaults to Android', () async {
      final db = inMemoryDatabase();
      addTearDown(db.close);
      final repository = SettingsRepository(db);
      final settings = await repository.loadAppSettings();
      expect(settings.trashDestination, TrashDestination.system);
      expect(await repository.read(SettingKeys.trashDestination), 'system');
    });

    test('an existing database with a settings row keeps the app trash, '
        'and the value is stored', () async {
      final db = inMemoryDatabase();
      addTearDown(db.close);
      final repository = SettingsRepository(db);
      // What an earlier version left: the onboarding marker.
      await repository.writeBool(SettingKeys.onboardingCompleted, value: true);
      final settings = await repository.loadAppSettings();
      expect(settings.trashDestination, TrashDestination.app);
      expect(await repository.read(SettingKeys.trashDestination), 'app');
    });

    test('an existing database with only media index rows keeps the app '
        'trash', () async {
      final db = inMemoryDatabase();
      addTearDown(db.close);
      await db
          .into(db.assets)
          .insert(
            AssetsCompanion.insert(
              id: const Value(1),
              folder: 'Camera',
              relativePath: 'DCIM/Camera/',
              fileName: 'IMG_1.jpg',
              mimeType: 'image/jpeg',
              kind: MediaKind.photo,
              sizeBytes: 1000,
              width: 4000,
              height: 3000,
              modifiedAt: DateTime(2026),
              takenAt: DateTime(2026),
            ),
          );
      final settings = await SettingsRepository(db).loadAppSettings();
      expect(settings.trashDestination, TrashDestination.app);
    });

    test('a stored value is kept, system or app', () async {
      for (final stored in ['system', 'app']) {
        final db = inMemoryDatabase();
        addTearDown(db.close);
        final repository = SettingsRepository(db);
        await repository.write(SettingKeys.trashDestination, stored);
        await repository.writeBool(
          SettingKeys.onboardingCompleted,
          value: true,
        );
        final settings = await repository.loadAppSettings();
        expect(settings.trashDestination.name, stored);
        expect(await repository.read(SettingKeys.trashDestination), stored);
      }
    });

    test('the decision is made once: later loads keep it', () async {
      final db = inMemoryDatabase();
      addTearDown(db.close);
      final repository = SettingsRepository(db);
      await repository.loadAppSettings(); // new install: system
      await repository.writeBool(SettingKeys.onboardingCompleted, value: true);
      expect(
        (await repository.loadAppSettings()).trashDestination,
        TrashDestination.system,
      );
    });
  });

  test('stored values are read back', () async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    final repository = SettingsRepository(db);
    await repository.write(SettingKeys.trashRetentionDays, '7');
    await repository.write(SettingKeys.removeGpsOnShare, 'false');
    await repository.write(SettingKeys.defaultColumns, '3');
    await repository.write(SettingKeys.theme, 'dark');
    await repository.write(SettingKeys.language, 'french');
    await repository.write('${SettingKeys.viewSortPrefix}photos:', 'size:desc');
    final settings = await repository.loadAppSettings();
    expect(settings.trashRetentionDays, 7);
    expect(settings.removeGpsOnShare, isFalse);
    expect(settings.defaultColumns, 3);
    expect(settings.theme, ThemePreference.dark);
    expect(settings.language, LanguagePreference.french);
    expect(
      settings.viewSorts['photos:'],
      const MediaSort(field: MediaSortField.size),
    );
  });

  test('invalid stored values fall back to defaults', () async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    final repository = SettingsRepository(db);
    await repository.write(SettingKeys.trashRetentionDays, '500');
    await repository.write(SettingKeys.defaultColumns, 'many');
    await repository.write(SettingKeys.theme, 'purple');
    await repository.write('${SettingKeys.viewSortPrefix}videos:', 'oops');
    final settings = await repository.loadAppSettings();
    expect(settings.trashRetentionDays, 30);
    expect(settings.defaultColumns, 4);
    expect(settings.theme, ThemePreference.system);
    expect(settings.viewSorts, isEmpty);
  });

  test('similarity settings are read back, out of range ones not', () async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    final repository = SettingsRepository(db);
    expect(
      (await repository.loadAppSettings()).similarityThresholds,
      SimilarityThresholds.medium,
    );
    await repository.write(SettingKeys.similaritySensitivity, 'custom');
    await repository.write(SettingKeys.similarityStrict, '3');
    await repository.write(SettingKeys.similarityLoose, '99');
    await repository.write(SettingKeys.similarityWindow, '20');
    final settings = await repository.loadAppSettings();
    expect(
      settings.similarityThresholds,
      // The loose distance is out of range: the default is kept.
      SimilarityThresholds.medium.copyWith(
        strict: 3,
        window: const Duration(seconds: 20),
      ),
    );
    await repository.write(SettingKeys.similaritySensitivity, 'high');
    expect(
      (await repository.loadAppSettings()).similarityThresholds,
      SimilarityThresholds.high,
    );
  });

  test('cleanup thresholds are read back, invalid ones not', () async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    final repository = SettingsRepository(db);
    expect((await repository.loadAppSettings()).screenshotAgeDays, 30);
    expect((await repository.loadAppSettings()).largeVideoMegabytes, 100);

    await repository.write(SettingKeys.screenshotAgeDays, '90');
    await repository.write(SettingKeys.largeVideoMegabytes, '250');
    var settings = await repository.loadAppSettings();
    expect(settings.screenshotAgeDays, 90);
    expect(settings.largeVideoMegabytes, 250);

    await repository.write(SettingKeys.screenshotAgeDays, '0');
    await repository.write(SettingKeys.largeVideoMegabytes, 'big');
    settings = await repository.loadAppSettings();
    expect(settings.screenshotAgeDays, 30);
    expect(settings.largeVideoMegabytes, 100);
  });

  test('sorts round-trip through their text form', () {
    for (final field in MediaSortField.values) {
      for (final descending in [true, false]) {
        final sort = MediaSort(field: field, descending: descending);
        expect(decodeSort(encodeSort(sort)), sort);
      }
    }
    expect(decodeSort('date'), isNull);
    expect(decodeSort('weight:desc'), isNull);
  });

  test('view keys tell tabs and folders apart', () {
    expect(viewKey(MediaSelection.photos), 'photos:');
    expect(viewKey(const MediaSelection(albumId: '42')), 'all:42');
  });

  test('the duplicate period is read back as days, a wrong one not', () async {
    final db = inMemoryDatabase();
    addTearDown(db.close);
    final repository = SettingsRepository(db);
    expect((await repository.loadAppSettings()).duplicatePeriod, isNull);

    await repository.write(SettingKeys.duplicatePeriodStart, '2024-01-15');
    await repository.write(SettingKeys.duplicatePeriodEnd, '2024-03-31');
    expect(
      (await repository.loadAppSettings()).duplicatePeriod,
      DateFilter.days(DateTime(2024, 1, 15), DateTime(2024, 3, 31)),
    );

    // Either end may be missing.
    await repository.write(SettingKeys.duplicatePeriodStart, '');
    expect(
      (await repository.loadAppSettings()).duplicatePeriod,
      DateFilter(end: DateTime(2024, 4)),
    );

    // The wrong way round: ignored.
    await repository.write(SettingKeys.duplicatePeriodStart, '2024-05-01');
    expect((await repository.loadAppSettings()).duplicatePeriod, isNull);
  });
}
