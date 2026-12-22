import 'package:clean_gallery/core/database/app_database.dart';
import 'package:clean_gallery/core/database/settings_repository.dart';
import 'package:clean_gallery/domain/enums.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';

/// `ignored_pairs` as every version before 9 had it.
const _ignoredPairs =
    'CREATE TABLE "ignored_pairs" ("asset_a" INTEGER NOT NULL, '
    '"asset_b" INTEGER NOT NULL, PRIMARY KEY ("asset_a", "asset_b"))';

void main() {
  late AppDatabase db;

  setUp(() => db = inMemoryDatabase());
  tearDown(() => db.close());

  AssetsCompanion asset(int id) => AssetsCompanion.insert(
    id: Value(id),
    folder: 'Camera',
    relativePath: 'DCIM/Camera/',
    fileName: 'IMG_$id.jpg',
    mimeType: 'image/jpeg',
    kind: MediaKind.photo,
    sizeBytes: 1000,
    width: 4000,
    height: 3000,
    modifiedAt: DateTime(2026),
    takenAt: DateTime(2026),
  );

  test('schema version is 9', () {
    expect(db.schemaVersion, 9);
  });

  test('stores enums by name', () async {
    await db
        .into(db.assets)
        .insert(
          asset(1).copyWith(captureSource: const Value(DateSource.filename)),
        );
    final row = await db.select(db.assets).getSingle();
    expect(row.kind, MediaKind.photo);
    expect(row.captureSource, DateSource.filename);
    expect(row.analysisVersion, 0);
  });

  test('foreign keys are enforced', () async {
    // Trash entry for an asset that does not exist.
    final insert = db
        .into(db.trashEntries)
        .insert(
          TrashEntriesCompanion.insert(
            assetId: const Value(42),
            trashedAt: DateTime(2026),
            expiresAt: DateTime(2026, 2),
            originalFolder: 'Camera',
          ),
        );
    await expectLater(insert, throwsA(isA<Exception>()));
  });

  test('deleting an asset cascades to its trash entry', () async {
    await db.into(db.assets).insert(asset(1));
    await db
        .into(db.trashEntries)
        .insert(
          TrashEntriesCompanion.insert(
            assetId: const Value(1),
            trashedAt: DateTime(2026),
            expiresAt: DateTime(2026, 2),
            originalFolder: 'Camera',
          ),
        );
    await db.delete(db.assets).go();
    expect(await db.select(db.trashEntries).get(), isEmpty);
  });

  test('migration 1 → 4 keeps trashed items and moves their date', () async {
    final old = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          // The two version 1 tables the migration touches, as Drift
          // created them, with one trashed item.
          raw
            ..execute(
              'CREATE TABLE "assets" ("id" INTEGER NOT NULL, '
              '"folder" TEXT NOT NULL, "relative_path" TEXT NOT NULL, '
              '"file_name" TEXT NOT NULL, "mime_type" TEXT NOT NULL, '
              '"kind" TEXT NOT NULL, "size_bytes" INTEGER NOT NULL, '
              '"width" INTEGER NOT NULL, "height" INTEGER NOT NULL, '
              '"duration_ms" INTEGER NULL, "modified_at" INTEGER NOT NULL, '
              '"capture_at" INTEGER NULL, "capture_source" TEXT NULL, '
              '"content_hash" TEXT NULL, "d_hash" INTEGER NULL, '
              '"p_hash" INTEGER NULL, "blur_score" REAL NULL, '
              '"burst_id" TEXT NULL, '
              '"is_screenshot" INTEGER NOT NULL DEFAULT 0, '
              '"is_favorite" INTEGER NOT NULL DEFAULT 0, '
              '"latitude" REAL NULL, "longitude" REAL NULL, '
              '"camera_model" TEXT NULL, '
              '"analysis_version" INTEGER NOT NULL DEFAULT 0, '
              'PRIMARY KEY ("id"))',
            )
            ..execute(
              'CREATE TABLE "trash_entries" ("asset_id" INTEGER NOT NULL '
              'REFERENCES assets (id) ON DELETE CASCADE, '
              '"trashed_at" INTEGER NOT NULL, "expires_at" INTEGER NOT NULL, '
              '"original_folder" TEXT NOT NULL, PRIMARY KEY ("asset_id"))',
            )
            ..execute(
              'INSERT INTO assets (id, folder, relative_path, file_name, '
              'mime_type, kind, size_bytes, width, height, modified_at, '
              "capture_at) VALUES (7, 'Camera', 'DCIM/Camera/', 'a.jpg', "
              "'image/jpeg', 'photo', 10, 4, 3, 100, 200)",
            )
            ..execute(
              'INSERT INTO trash_entries VALUES (7, 300, 400, '
              "'Camera')",
            )
            ..execute(_ignoredPairs)
            ..userVersion = 1;
        },
      ),
    );
    addTearDown(old.close);

    final row = await old.select(old.assets).getSingle();
    expect(row.takenAt, DateTime.fromMillisecondsSinceEpoch(200 * 1000));
    expect(row.captureAt, isNull);
    expect(row.bucketId, isNull);
    expect(row.mediaRevision, isNull);
    expect(await old.select(old.trashEntries).get(), hasLength(1));
    expect(row.brightness, isNull);
    expect(row.contrast, isNull);
  });

  test(
    'migration 2 → 4 adds the brightness and contrast, keeping the rows',
    () async {
      final old = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            // The version 2 assets table, as Drift created it.
            raw
              ..execute(
                'CREATE TABLE "assets" ("id" INTEGER NOT NULL, '
                '"folder" TEXT NOT NULL, "bucket_id" TEXT NULL, '
                '"relative_path" TEXT NOT NULL, '
                '"file_name" TEXT NOT NULL, "mime_type" TEXT NOT NULL, '
                '"kind" TEXT NOT NULL, "size_bytes" INTEGER NOT NULL, '
                '"width" INTEGER NOT NULL, "height" INTEGER NOT NULL, '
                '"duration_ms" INTEGER NULL, "modified_at" INTEGER NOT NULL, '
                '"taken_at" INTEGER NOT NULL, "media_revision" INTEGER NULL, '
                '"capture_at" INTEGER NULL, "capture_source" TEXT NULL, '
                '"content_hash" TEXT NULL, "d_hash" INTEGER NULL, '
                '"p_hash" INTEGER NULL, "blur_score" REAL NULL, '
                '"burst_id" TEXT NULL, '
                '"is_screenshot" INTEGER NOT NULL DEFAULT 0, '
                '"is_favorite" INTEGER NOT NULL DEFAULT 0, '
                '"latitude" REAL NULL, "longitude" REAL NULL, '
                '"camera_model" TEXT NULL, '
                '"analysis_version" INTEGER NOT NULL DEFAULT 0, '
                'PRIMARY KEY ("id"))',
              )
              ..execute(
                'INSERT INTO assets (id, folder, relative_path, file_name, '
                'mime_type, kind, size_bytes, width, height, modified_at, '
                "taken_at, p_hash, analysis_version) VALUES (7, 'Camera', "
                "'DCIM/Camera/', 'a.jpg', 'image/jpeg', 'photo', 10, 4, 3, "
                '100, 200, 42, 1)',
              )
              ..execute(_ignoredPairs)
              ..userVersion = 2;
          },
        ),
      );
      addTearDown(old.close);

      final row = await old.select(old.assets).getSingle();
      expect(row.pHash, 42);
      expect(row.analysisVersion, 1);
      expect(row.brightness, isNull);
      expect(row.contrast, isNull);
    },
  );

  test(
    'migration 7 → 8 adds the manual group tables, keeping the data',
    () async {
      final old = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            // The tables of version 7 the data lives in, as Drift created
            // them, with an item in the trash, an item in a user album and
            // an automatic group.
            raw
              ..execute(
                'CREATE TABLE "assets" ("id" INTEGER NOT NULL, '
                '"folder" TEXT NOT NULL, "bucket_id" TEXT NULL, '
                '"relative_path" TEXT NOT NULL, '
                '"file_name" TEXT NOT NULL, "mime_type" TEXT NOT NULL, '
                '"kind" TEXT NOT NULL, "size_bytes" INTEGER NOT NULL, '
                '"width" INTEGER NOT NULL, "height" INTEGER NOT NULL, '
                '"duration_ms" INTEGER NULL, "modified_at" INTEGER NOT NULL, '
                '"taken_at" INTEGER NOT NULL, "media_revision" INTEGER NULL, '
                '"capture_at" INTEGER NULL, "capture_source" TEXT NULL, '
                '"content_hash" TEXT NULL, "d_hash" INTEGER NULL, '
                '"p_hash" INTEGER NULL, "blur_score" REAL NULL, '
                '"brightness" REAL NULL, "contrast" REAL NULL, '
                '"burst_id" TEXT NULL, '
                '"is_screenshot" INTEGER NOT NULL DEFAULT 0, '
                '"is_favorite" INTEGER NOT NULL DEFAULT 0, '
                '"latitude" REAL NULL, "longitude" REAL NULL, '
                '"location_read" INTEGER NOT NULL DEFAULT 0, '
                '"camera_model" TEXT NULL, '
                '"analysis_version" INTEGER NOT NULL DEFAULT 0, '
                'PRIMARY KEY ("id"))',
              )
              ..execute(
                'CREATE TABLE "duplicate_groups" ("id" INTEGER NOT NULL '
                'PRIMARY KEY AUTOINCREMENT, "kind" TEXT NOT NULL, '
                '"computed_at" INTEGER NOT NULL)',
              )
              ..execute(
                'INSERT INTO assets (id, folder, relative_path, file_name, '
                'mime_type, kind, size_bytes, width, height, modified_at, '
                "taken_at) VALUES (7, 'Camera', 'DCIM/Camera/', 'a.jpg', "
                "'image/jpeg', 'photo', 10, 4, 3, 100, 200)",
              )
              ..execute(
                'CREATE TABLE "trash_entries" ("asset_id" INTEGER NOT NULL '
                'REFERENCES assets (id) ON DELETE CASCADE, '
                '"trashed_at" INTEGER NOT NULL, "expires_at" INTEGER NOT NULL, '
                '"original_folder" TEXT NOT NULL, PRIMARY KEY ("asset_id"))',
              )
              ..execute(
                'CREATE TABLE "user_albums" ("id" INTEGER NOT NULL PRIMARY KEY '
                'AUTOINCREMENT, "name" TEXT NOT NULL, '
                '"cover_asset_id" INTEGER NULL, "created_at" INTEGER NOT NULL)',
              )
              ..execute(
                'CREATE TABLE "user_album_items" ("album_id" INTEGER NOT NULL '
                'REFERENCES user_albums (id) ON DELETE CASCADE, '
                '"asset_id" INTEGER NOT NULL, "added_at" INTEGER NOT NULL, '
                'PRIMARY KEY ("album_id", "asset_id"))',
              )
              ..execute("INSERT INTO duplicate_groups VALUES (1, 'exact', 300)")
              ..execute("INSERT INTO trash_entries VALUES (7, 300, 400, 'C')")
              ..execute("INSERT INTO user_albums VALUES (1, 'Trip', NULL, 500)")
              ..execute('INSERT INTO user_album_items VALUES (1, 7, 600)')
              ..execute(_ignoredPairs)
              ..userVersion = 7;
          },
        ),
      );
      addTearDown(old.close);

      // The old data is still there.
      expect((await old.select(old.assets).getSingle()).id, 7);
      expect(
        (await old.select(old.duplicateGroups).getSingle()).kind,
        DuplicateKind.exact,
      );
      expect(await old.select(old.trashEntries).get(), hasLength(1));
      expect(await old.select(old.userAlbumItems).get(), hasLength(1));
      // The new tables exist and work; the item column has no foreign key
      // (like user albums) but an index.
      expect(await old.select(old.manualGroups).get(), isEmpty);
      final group = await old
          .into(old.manualGroups)
          .insert(ManualGroupsCompanion.insert(createdAt: DateTime(2026)));
      await old
          .into(old.manualGroupItems)
          .insert(
            ManualGroupItemsCompanion.insert(
              groupId: group,
              assetId: 7,
              position: 0,
            ),
          );
      await old.delete(old.trashEntries).go();
      await old.delete(old.assets).go();
      expect(await old.select(old.manualGroupItems).get(), hasLength(1));
      final indexes = await old
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND name = 'manual_group_items_asset'",
          )
          .get();
      expect(indexes, hasLength(1));
    },
  );

  test('migration 3 → 4 analyses again only the photos below the blur '
      'threshold', () async {
    final old = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw
            ..execute(_ignoredPairs)
            // The version 3 assets table, as Drift created it.
            ..execute(
              'CREATE TABLE "assets" ("id" INTEGER NOT NULL, '
              '"folder" TEXT NOT NULL, "bucket_id" TEXT NULL, '
              '"relative_path" TEXT NOT NULL, '
              '"file_name" TEXT NOT NULL, "mime_type" TEXT NOT NULL, '
              '"kind" TEXT NOT NULL, "size_bytes" INTEGER NOT NULL, '
              '"width" INTEGER NOT NULL, "height" INTEGER NOT NULL, '
              '"duration_ms" INTEGER NULL, "modified_at" INTEGER NOT NULL, '
              '"taken_at" INTEGER NOT NULL, "media_revision" INTEGER NULL, '
              '"capture_at" INTEGER NULL, "capture_source" TEXT NULL, '
              '"content_hash" TEXT NULL, "d_hash" INTEGER NULL, '
              '"p_hash" INTEGER NULL, "blur_score" REAL NULL, '
              '"brightness" REAL NULL, "burst_id" TEXT NULL, '
              '"is_screenshot" INTEGER NOT NULL DEFAULT 0, '
              '"is_favorite" INTEGER NOT NULL DEFAULT 0, '
              '"latitude" REAL NULL, "longitude" REAL NULL, '
              '"camera_model" TEXT NULL, '
              '"analysis_version" INTEGER NOT NULL DEFAULT 0, '
              'PRIMARY KEY ("id"))',
            );
          // Sharp, blurry, unreadable thumbnail, and not analysed yet.
          for (final (id, blur, version) in [
            (1, '120.0', 2),
            (2, '12.0', 2),
            (3, 'NULL', 2),
            (4, 'NULL', 0),
          ]) {
            raw.execute(
              'INSERT INTO assets (id, folder, relative_path, file_name, '
              'mime_type, kind, size_bytes, width, height, modified_at, '
              'taken_at, blur_score, analysis_version) VALUES '
              "($id, 'Camera', 'DCIM/Camera/', 'a.jpg', 'image/jpeg', "
              "'photo', 10, 4, 3, 100, 200, $blur, $version)",
            );
          }
          raw.userVersion = 3;
        },
      ),
    );
    addTearDown(old.close);

    final rows = await (old.select(
      old.assets,
    )..orderBy([(t) => OrderingTerm(expression: t.id)])).get();
    expect([for (final row in rows) row.analysisVersion], [3, 2, 3, 0]);
    expect(rows.first.blurScore, 120);
    expect(rows.first.contrast, isNull);
  });

  test('migration 4 → 5 adds location_read, keeping the rows', () async {
    final old = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          // The version 4 assets table, as Drift created it.
          raw
            ..execute(
              'CREATE TABLE "assets" ("id" INTEGER NOT NULL, '
              '"folder" TEXT NOT NULL, "bucket_id" TEXT NULL, '
              '"relative_path" TEXT NOT NULL, '
              '"file_name" TEXT NOT NULL, "mime_type" TEXT NOT NULL, '
              '"kind" TEXT NOT NULL, "size_bytes" INTEGER NOT NULL, '
              '"width" INTEGER NOT NULL, "height" INTEGER NOT NULL, '
              '"duration_ms" INTEGER NULL, "modified_at" INTEGER NOT NULL, '
              '"taken_at" INTEGER NOT NULL, "media_revision" INTEGER NULL, '
              '"capture_at" INTEGER NULL, "capture_source" TEXT NULL, '
              '"content_hash" TEXT NULL, "d_hash" INTEGER NULL, '
              '"p_hash" INTEGER NULL, "blur_score" REAL NULL, '
              '"brightness" REAL NULL, "contrast" REAL NULL, '
              '"burst_id" TEXT NULL, '
              '"is_screenshot" INTEGER NOT NULL DEFAULT 0, '
              '"is_favorite" INTEGER NOT NULL DEFAULT 0, '
              '"latitude" REAL NULL, "longitude" REAL NULL, '
              '"camera_model" TEXT NULL, '
              '"analysis_version" INTEGER NOT NULL DEFAULT 0, '
              'PRIMARY KEY ("id"))',
            )
            ..execute(
              'INSERT INTO assets (id, folder, relative_path, file_name, '
              'mime_type, kind, size_bytes, width, height, modified_at, '
              'taken_at, contrast, analysis_version) VALUES '
              "(1, 'Camera', 'DCIM/Camera/', 'a.jpg', 'image/jpeg', "
              "'photo', 10, 4, 3, 100, 200, 40.0, 3)",
            )
            ..execute(_ignoredPairs)
            ..userVersion = 4;
        },
      ),
    );
    addTearDown(old.close);

    final row = await old.select(old.assets).getSingle();
    expect(row.locationRead, isFalse);
    expect(row.contrast, 40);
    expect(row.analysisVersion, 3);
  });

  test('migration 5 → 6 creates the user album tables', () async {
    final old = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw
            ..execute(
              'CREATE TABLE "settings" ("key" TEXT NOT NULL, '
              '"value" TEXT NOT NULL, PRIMARY KEY ("key"))',
            )
            ..execute("INSERT INTO settings VALUES ('k', 'v')")
            ..execute(_ignoredPairs)
            ..userVersion = 5;
        },
      ),
    );
    addTearDown(old.close);

    expect(await old.select(old.settings).get(), hasLength(1));
    final id = await old
        .into(old.userAlbums)
        .insert(
          UserAlbumsCompanion.insert(name: 'A', createdAt: DateTime(2026)),
        );
    await old
        .into(old.userAlbumItems)
        .insert(
          UserAlbumItemsCompanion.insert(
            albumId: id,
            assetId: 7,
            addedAt: DateTime(2026),
          ),
        );
    expect(await old.select(old.userAlbumItems).get(), hasLength(1));
  });

  test(
    'migration 6 → 7 creates the slideshow, memory and ritual tables',
    () async {
      final old = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            raw
              ..execute(
                'CREATE TABLE "settings" ("key" TEXT NOT NULL, '
                '"value" TEXT NOT NULL, PRIMARY KEY ("key"))',
              )
              ..execute("INSERT INTO settings VALUES ('k', 'v')")
              ..execute(_ignoredPairs)
              ..userVersion = 6;
          },
        ),
      );
      addTearDown(old.close);

      expect(await old.select(old.settings).get(), hasLength(1));
      final id = await old
          .into(old.slideshows)
          .insert(
            SlideshowsCompanion.insert(
              title: 'A',
              options: '{}',
              createdAt: DateTime(2026),
            ),
          );
      await old
          .into(old.slideshowItems)
          .insert(
            SlideshowItemsCompanion.insert(
              slideshowId: id,
              position: 0,
              assetId: 7,
            ),
          );
      expect(await old.select(old.slideshowItems).get(), hasLength(1));
      expect(await old.select(old.memories).get(), isEmpty);
      expect(await old.select(old.rituals).get(), isEmpty);
    },
  );

  test('deleting a user album cascades to its items', () async {
    final id = await db
        .into(db.userAlbums)
        .insert(
          UserAlbumsCompanion.insert(name: 'A', createdAt: DateTime(2026)),
        );
    await db
        .into(db.userAlbumItems)
        .insert(
          UserAlbumItemsCompanion.insert(
            albumId: id,
            assetId: 7,
            addedAt: DateTime(2026),
          ),
        );
    await (db.delete(db.userAlbums)..where((t) => t.id.equals(id))).go();
    expect(await db.select(db.userAlbumItems).get(), isEmpty);
  });

  group('SettingsRepository', () {
    late SettingsRepository settings;

    setUp(() => settings = SettingsRepository(db));

    test('returns null for an unset key', () async {
      expect(await settings.read('missing'), isNull);
    });

    test('overwrites an existing value', () async {
      await settings.write('k', 'a');
      await settings.write('k', 'b');
      expect(await settings.read('k'), 'b');
    });

    test('round-trips booleans with a default', () async {
      expect(await settings.readBool('flag'), isFalse);
      expect(await settings.readBool('flag', defaultValue: true), isTrue);
      await settings.writeBool('flag', value: true);
      expect(await settings.readBool('flag'), isTrue);
    });
  });

  test('migration 8 → 9 keeps the ignored pairs, not certain', () async {
    final old = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) => raw
          ..execute(_ignoredPairs)
          ..execute('INSERT INTO ignored_pairs VALUES (1, 2)')
          ..userVersion = 8,
      ),
    );
    addTearDown(old.close);
    final row = await old.select(old.ignoredPairs).getSingle();
    expect((row.assetA, row.assetB, row.certain), (1, 2, false));
  });
}
