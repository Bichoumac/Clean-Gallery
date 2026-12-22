import 'dart:io';

import 'package:clean_gallery/core/database/among.dart';
import 'package:clean_gallery/core/database/app_database.dart';
import 'package:clean_gallery/core/database/duplicate_repository.dart';
import 'package:clean_gallery/core/media/duplicates.dart';
import 'package:clean_gallery/core/media/media_index.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/domain/album.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../analysis/photo_set.dart';
import '../../helpers/fakes.dart';

/// Taking photos out of the groups the app found (1.2.1).
void main() {
  late AppDatabase db;
  late ProviderContainer container;

  // 1, 2 and 3 are identical copies; 4 and 5 are similar photos.
  final beach = PhotoSet.scene(1);
  setUp(() {
    db = inMemoryDatabase();
    final source =
        FakeMediaSource(
            items: [
              for (var id = 1; id <= 3; id++)
                testItem(id, sizeBytes: 900, takenAt: DateTime(2026, id)),
              testItem(4, sizeBytes: 400, takenAt: DateTime(2026, 5)),
              testItem(5, sizeBytes: 500, takenAt: DateTime(2026, 6)),
            ],
          )
          ..hashes.addAll({'1': 'x', '2': 'x', '3': 'x'})
          ..grayImages.addAll({
            '4': PhotoSet.thumbnail(beach),
            '5': PhotoSet.thumbnail(PhotoSet.brightened(beach, 20)),
          });
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        mediaSourceProvider.overrideWithValue(source),
        permissionServiceProvider.overrideWithValue(FakePermissionService()),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  DuplicateScan scan() => container.read(duplicateScanProvider.notifier);

  /// Groups as `kind: ids`, ids in order.
  Future<Set<String>> groups() async => {
    for (final group
        in await container
            .read(mediaIndexRepositoryProvider)
            .duplicateGroups(MediaSelection.all))
      [
        group.kind.name,
        (group.items.map((i) => i.id).toList()..sort()).join(','),
      ].join(': '),
  };

  Future<void> syncAndScan() async {
    await container.read(mediaIndexProvider.notifier).sync();
    await scan().run();
  }

  test('a copy taken out stays out, the others stay grouped', () async {
    await syncAndScan();
    expect(await groups(), {'exact: 1,2,3', 'similar: 4,5'});
    await scan().separate(['1']);
    expect(await groups(), {'exact: 2,3', 'similar: 4,5'}, reason: 'at once');
    await scan().run();
    expect(await groups(), {'exact: 2,3', 'similar: 4,5'});
    await scan().reanalyze();
    expect(await groups(), {'exact: 2,3', 'similar: 4,5'});
  });

  test('a group ungrouped whole never comes back', () async {
    await syncAndScan();
    await scan().separate(['1', '2', '3', '4', '5']);
    expect(await groups(), isEmpty);
    await scan().reanalyze();
    expect(await groups(), isEmpty);
  });

  test('Undo brings the groups back, also after an analysis', () async {
    await syncAndScan();
    final before = await groups();
    var undo = await scan().separate(['1', '4']);
    await scan().undoSeparate(undo!);
    expect(await groups(), before);
    undo = await scan().separate(['1', '4']);
    await scan().reanalyze();
    await scan().undoSeparate(undo!);
    expect(await groups(), before, reason: 'at once');
    await scan().run();
    expect(await groups(), before);
    expect(await db.select(db.ignoredPairs).get(), isEmpty);
  });

  test('"Not duplicates" on similar photos leaves copies grouped', () async {
    await syncAndScan();
    // As every version before 1.2.1 stored them.
    await container.read(duplicateRepositoryProvider).ignorePairs(['1', '2']);
    await scan().run();
    expect(await groups(), {'exact: 1,2,3', 'similar: 4,5'});
  });

  test('items in no group: nothing to undo', () async {
    await container.read(mediaIndexProvider.notifier).sync();
    expect(await scan().separate(['1']), isNull);
  });

  test('splitApart puts no separated pair together', () {
    final items = [for (var id = 1; id <= 4; id++) testItem(id)];
    List<List<String>> parts(Set<(int, int)> apart) => [
      for (final part in splitApart(items, apart)) [for (final i in part) i.id],
    ];
    expect(parts({}), [
      ['1', '2', '3', '4'],
    ]);
    expect(parts({(1, 2), (1, 3), (1, 4)}), [
      ['2', '3', '4'],
    ]);
    expect(parts({(1, 3), (1, 4), (2, 3), (2, 4)}), [
      ['1', '2'],
      ['3', '4'],
    ]);
  });

  test('more ids than SQLite takes variables', () async {
    await container.read(mediaIndexProvider.notifier).sync();
    final rows = await (db.select(
      db.assets,
    )..where((t) => t.id.among([for (var i = 4; i < 40000; i++) i]))).get();
    expect(rows.map((r) => r.id).toSet(), {4, 5});
    await container.read(mediaIndexRepositoryProvider).setFavorite([
      for (var i = 1; i < 40000; i++) '$i',
    ], favorite: true);
    final all = await db.select(db.assets).get();
    expect(all.every((r) => r.isFavorite), isTrue);
  });

  test('a group of more items than SQLite takes variables', () async {
    final change = await container.read(manualGroupRepositoryProvider).merge(
      const [],
      [
        [for (var i = 1; i < 40000; i++) '$i'],
      ],
    );
    expect(change, isNotNull);
    expect(
      Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where(
            (file) =>
                file.path.endsWith('.dart') &&
                !file.path.endsWith('.g.dart') &&
                file.readAsStringSync().contains('.isIn('),
          ),
      isEmpty,
      reason: 'use among',
    );
  });
}
