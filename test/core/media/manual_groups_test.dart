import 'package:clean_gallery/core/database/app_database.dart';
import 'package:clean_gallery/core/database/manual_group_repository.dart';
import 'package:clean_gallery/core/media/duplicates.dart';
import 'package:clean_gallery/core/media/media_index.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/domain/album.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../analysis/photo_set.dart';
import '../../helpers/fakes.dart';

/// Groups built by hand (issue #24): creating, adding, merging, surviving an
/// analysis, ignoring the "Not duplicates" pairs.
void main() {
  late AppDatabase db;
  late FakeMediaSource source;
  late ProviderContainer container;

  // 1 and 2 are similar photos (an automatic group); 3, 4 and 5 are
  // unrelated, 4 without a readable thumbnail. Sizes differ, so no file is
  // read for exact duplicates.
  final beach = PhotoSet.scene(1);
  final items = [
    testItem(1, sizeBytes: 900, takenAt: DateTime(2026, 5)),
    testItem(2, sizeBytes: 800, takenAt: DateTime(2026, 6)),
    testItem(3, sizeBytes: 700, takenAt: DateTime(2026, 4)),
    testItem(4, sizeBytes: 600, takenAt: DateTime(2026, 3)),
    testItem(5, sizeBytes: 500, takenAt: DateTime(2026, 2)),
  ];

  setUp(() {
    db = inMemoryDatabase();
    source = FakeMediaSource(items: [items[1], items[0], ...items.skip(2)])
      ..grayImages.addAll({
        '1': PhotoSet.thumbnail(beach),
        '2': PhotoSet.thumbnail(PhotoSet.brightened(beach, 20)),
        '3': PhotoSet.thumbnail(PhotoSet.scene(2)),
        '5': PhotoSet.thumbnail(PhotoSet.scene(3)),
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

  Future<void> syncAndScan() async {
    await container.read(mediaIndexProvider.notifier).sync();
    await container.read(duplicateScanProvider.notifier).run();
  }

  /// Groups as `kind: ids` in their order, e.g. `manual: 3,4`.
  Future<List<String>> groups() async => [
    for (final group
        in await container
            .read(mediaIndexRepositoryProvider)
            .duplicateGroups(MediaSelection.all))
      '${group.kind.name}: ${group.items.map((i) => i.id).join(',')}',
  ];

  late ManualGroupRepository repository;
  setUp(() async {
    await container.read(mediaIndexProvider.notifier).sync();
    repository = container.read(manualGroupRepositoryProvider);
  });

  Future<void> ignore(List<String> ids) =>
      container.read(duplicateRepositoryProvider).ignorePairs(ids);

  test('a group needs two different items; the best comes first', () async {
    expect(await repository.create(['3']), isNull);
    expect(await repository.create(['3', '3']), isNull);
    expect(await repository.create(['5', '3', '4']), isNotNull);
    // Photo 3 has the largest file, the rule of the automatic groups.
    expect(await groups(), ['manual: 3,5,4']);
    final group =
        (await container
                .read(mediaIndexRepositoryProvider)
                .duplicateGroups(MediaSelection.all))
            .single;
    expect(group.isManual, isTrue);
    expect(group.best.id, '3');
    expect(group.id, lessThan(0), reason: 'never meets an automatic id');
  });

  test('a favorite is the best of a new group', () async {
    await (db.update(db.assets)..where((t) => t.id.equals(5))).write(
      const AssetsCompanion(isFavorite: Value(true)),
    );
    await repository.create(['3', '4', '5']);
    expect(await groups(), ['manual: 5,3,4']);
  });

  test('adding keeps the order and the best, and counts new items', () async {
    final id = (await repository.create(['3', '4']))!;
    final first = (await repository.add(id, ['4', '5', '1', '5']))!;
    expect(first.added, [5, 1]);
    expect((await repository.add(id, ['1']))!.added, isEmpty);
    // Photo 1 would be the best, but adding leaves the best alone.
    expect(await groups(), ['manual: 3,4,5,1']);
  });

  test('merging gives the union, an item in both counted once', () async {
    final a = (await repository.create(['4', '5']))!;
    final b = (await repository.create(['3', '4']))!;
    final merged = await repository.merge([a, b], const []);
    expect(merged!.groupId, a);
    // The best of the union (3) first, the others in the order of the
    // groups.
    expect(await groups(), ['manual: 3,4,5']);
    expect(await db.select(db.manualGroups).get(), hasLength(1));
  });

  test('a favorite is the best of a merged group', () async {
    await (db.update(db.assets)..where((t) => t.id.equals(5))).write(
      const AssetsCompanion(isFavorite: Value(true)),
    );
    final a = (await repository.create(['3', '4']))!;
    final b = (await repository.create(['2', '1']))!;
    await repository.merge([a, b], const []);
    expect(await groups(), ['manual: 1,3,4,2']);
    await repository.merge(
      [a],
      [
        ['5', '2'],
      ],
    );
    expect(await groups(), ['manual: 5,1,3,4,2']);
  });

  test('merging adds the items of automatic groups too', () async {
    await syncAndScan();
    final a = (await repository.create(['4', '3']))!;
    await repository.merge(
      [a],
      [
        ['1', '2', '3'],
      ],
    );
    // The similar group stays in the shared list (stacks, Stats); only the
    // duplicates screen and the tile hide it, see withoutCoveredGroups.
    expect(
      await groups(),
      unorderedEquals(['similar: 1,2', 'manual: 3,4,1,2']),
    );
    expect(
      await repository.merge([], [
        ['5', '5'],
      ]),
      isNull,
    );
    final other = await repository.merge([], [
      ['5', '1'],
    ]);
    expect(other, isNotNull);
  });

  test('an item can be in several groups', () async {
    await repository.create(['3', '4']);
    await repository.create(['4', '5']);
    expect(await groups(), unorderedEquals(['manual: 3,4', 'manual: 4,5']));
  });

  test('the same items, in any order, are found as one group', () async {
    final id = (await repository.create(['3', '4', '5']))!;
    expect(await repository.findExact(['5', '3', '4']), id);
    expect(await repository.findExact(['3', '4']), isNull, reason: 'subset');
    expect(
      await repository.findExact(['3', '4', '5', '1']),
      isNull,
      reason: 'superset',
    );
  });

  test('a group survives a new analysis', () async {
    await syncAndScan();
    await repository.create(['3', '5']);
    // Once analysed, photos have a sharpness: the sharper one is the best.
    final expected = containsAll(['similar: 1,2', 'manual: 5,3']);
    expect(await groups(), expected);

    await container.read(duplicateScanProvider.notifier).reanalyze();
    expect(await groups(), expected);
    await container.read(duplicateScanProvider.notifier).run();
    expect(await groups(), expected);
  });

  test('"Not duplicates" does not apply to a manual group', () async {
    await syncAndScan();
    final similar =
        (await container
                .read(mediaIndexRepositoryProvider)
                .duplicateGroups(MediaSelection.all))
            .single;
    await container.read(duplicateScanProvider.notifier).ignore(similar);
    expect(await groups(), isEmpty);

    // The pair is ignored, yet the user can group it.
    await repository.create(['1', '2']);
    expect(await groups(), ['manual: 1,2']);
    await container.read(duplicateScanProvider.notifier).reanalyze();
    expect(await groups(), ['manual: 1,2']);
  });

  test(
    'a merge warns when an ignored pair lands together, and undoes',
    () async {
      await ignore(['3', '5']);
      final a = (await repository.create(['3', '4']))!;
      final b = (await repository.create(['5', '2']))!;
      final merged = (await repository.merge([a, b], const []))!;
      expect(merged.ignoredPair, isTrue);
      expect(await groups(), ['manual: 2,3,4,5']);

      await repository.restore(merged.undo);
      expect(await groups(), unorderedEquals(['manual: 3,4', 'manual: 2,5']));
      final ids = {
        for (final row in await db.select(db.manualGroups).get()) row.id,
      };
      expect(ids, {a, b}, reason: 'the same ids');
    },
  );

  test('a merge does not warn for a pair already together', () async {
    await ignore(['3', '5']);
    final a = (await repository.create(['3', '5']))!;
    final b = (await repository.create(['1', '2']))!;
    final merged = (await repository.merge([a, b], const []))!;
    expect(merged.ignoredPair, isFalse);
  });

  test('adding warns for an ignored pair once, and undoes', () async {
    await ignore(['3', '5']);
    final id = (await repository.create(['3', '4']))!;
    final added = (await repository.add(id, ['5']))!;
    expect(added.ignoredPair, isTrue);
    expect(await groups(), ['manual: 3,4,5']);
    await repository.removeItems(id, added.added);
    expect(await groups(), ['manual: 3,4']);

    await repository.add(id, ['5']);
    expect(
      (await repository.add(id, ['5']))!.ignoredPair,
      isFalse,
      reason: 'nothing new together',
    );
  });

  test('undoing a merge that made a new group removes it', () async {
    final merged = (await repository.merge([], [
      ['3', '4'],
      ['5'],
    ]))!;
    expect(await groups(), ['manual: 3,4,5']);
    await repository.restore(merged.undo);
    expect(await groups(), isEmpty);
  });

  test('ungrouping can be undone: same id, same order', () async {
    final id = (await repository.create(['5', '4', '3']))!;
    final backup = (await repository.delete(id))!;
    expect(await groups(), isEmpty);
    await repository.restore(backup);
    expect(await groups(), ['manual: 3,5,4']);
    expect((await db.select(db.manualGroups).getSingle()).id, id);
    expect(await repository.delete(id + 100), isNull);
  });

  test('a group goes with fewer than two items outside the trash', () async {
    await repository.create(['3', '4', '5']);
    final trash = container.read(trashRepositoryProvider);
    await trash.trash([items[2]], retentionDays: 30);
    expect(await groups(), ['manual: 4,5']);
    await trash.trash([items[3]], retentionDays: 30);
    expect(await groups(), isEmpty);
    await trash.restore(['3']);
    expect(await groups(), ['manual: 3,5']);
  });

  test('positions stay distinct after an item is deleted for good', () async {
    final id = (await repository.create(['3', '4', '5']))!;
    await repository.forget(['4']);
    expect((await repository.add(id, ['1']))!.added, [1]);
    expect(await groups(), ['manual: 3,5,1']);
    final positions = [
      for (final row in await db.select(db.manualGroupItems).get())
        row.position,
    ];
    expect(positions.toSet(), hasLength(positions.length));
  });

  test('items deleted for good leave every group', () async {
    await repository.create(['3', '4']);
    await repository.create(['4', '5']);
    await repository.forget(['4']);
    expect(await db.select(db.manualGroupItems).get(), hasLength(2));
  });

  test('items that left the index keep their rows, not shown', () async {
    await repository.create(['3', '4', '5']);
    await (db.delete(db.assets)..where((t) => t.id.equals(4))).go();
    expect(await db.select(db.manualGroupItems).get(), hasLength(3));
    expect(await groups(), ['manual: 3,5']);
  });

  test('adding to or merging a group that is gone does not crash', () async {
    final a = (await repository.create(['3', '4']))!;
    await repository.delete(a);
    expect(await repository.add(a, ['5']), isNull);
    expect(await db.select(db.manualGroupItems).get(), isEmpty);

    final b = (await repository.create(['3', '4']))!;
    // The first group is gone: the merge goes on with the other.
    final merged = await repository.merge(
      [a, b],
      [
        ['5'],
      ],
    );
    expect(merged!.groupId, b);
    expect(await groups(), ['manual: 3,4,5']);
    // None left: a new group holds the items.
    await repository.delete(b);
    final c = await repository.merge(
      [a, b],
      [
        ['1', '5'],
      ],
    );
    expect(c, isNotNull);
    expect(await groups(), ['manual: 1,5']);
  });

  test('a trashed favorite is not the best after a merge', () async {
    await (db.update(db.assets)..where((t) => t.id.equals(5))).write(
      const AssetsCompanion(isFavorite: Value(true)),
    );
    await container.read(trashRepositoryProvider).trash([
      items[4],
    ], retentionDays: 30);
    final a = (await repository.create(['3', '4']))!;
    final b = (await repository.create(['5', '2']))!;
    await repository.merge([a, b], const []);
    // 5 is a favorite but in the trash: the best of the others comes first.
    expect(await groups(), ['manual: 2,3,4']);
  });

  test('the same items are found when the others are in the trash', () async {
    await repository.create(['3', '4', '5']);
    await container.read(trashRepositoryProvider).trash([
      items[4],
    ], retentionDays: 30);
    expect(await groups(), ['manual: 3,4']);
    expect(await repository.findExact(['4', '3']), isNotNull);
    expect(await repository.findExact(['3', '4', '5']), isNull);
  });

  Future<Map<int, int>> positions(int groupId) async => {
    for (final row in await (db.select(
      db.manualGroupItems,
    )..where((t) => t.groupId.equals(groupId))).get())
      row.assetId: row.position,
  };

  test('removing a photo that is not the best, and undoing', () async {
    final id = (await repository.create(['3', '4', '5']))!;
    final backup = (await repository.removeItem(id, 4))!;
    expect(await groups(), ['manual: 3,5']);
    expect(await db.select(db.assets).get(), hasLength(5), reason: 'files');

    await repository.restore(backup);
    expect(await groups(), ['manual: 3,4,5']);
    expect((await positions(id))[4], 1, reason: 'back at its place');
  });

  test('removing the best picks the best of the rest, and undoing', () async {
    await (db.update(db.assets)..where((t) => t.id.equals(5))).write(
      const AssetsCompanion(isFavorite: Value(true)),
    );
    final id = (await repository.create(['3', '4', '5']))!;
    expect(await groups(), ['manual: 5,3,4']);
    final backup = (await repository.removeItem(id, 5))!;
    // 3 and 4: 3 has the larger file.
    expect(await groups(), ['manual: 3,4']);
    await repository.removeItem(id, 3);
    await repository.restore(backup);
    expect(await groups(), ['manual: 5,3,4']);

    // The favorite is the best of the rest: it goes first.
    final other = (await repository.create(['1', '2', '5']))!;
    expect(await groups(), contains('manual: 5,1,2'));
    await repository.removeItem(other, 1);
    expect(await groups(), contains('manual: 5,2'));
  });

  test(
    'removing down to one item removes the group; undo brings it back',
    () async {
      final id = (await repository.create(['3', '4']))!;
      final backup = (await repository.removeItem(id, 4))!;
      expect(await groups(), isEmpty);
      expect(await db.select(db.manualGroups).get(), isEmpty);
      expect(await repository.removeItem(id, 3), isNull, reason: 'gone');
      await repository.restore(backup);
      expect(await groups(), ['manual: 3,4']);
    },
  );

  test('removing from a manual group leaves the automatic group', () async {
    await syncAndScan();
    await repository.create(['1', '2', '3']);
    final id = (await db.select(db.manualGroups).getSingle()).id;
    await repository.removeItem(id, 1);
    expect(await groups(), unorderedEquals(['similar: 1,2', 'manual: 3,2']));
  });

  test('a removed photo stays in its other groups', () async {
    final a = (await repository.create(['3', '4', '5']))!;
    await repository.create(['3', '5']);
    await repository.removeItem(a, 3);
    expect(await groups(), unorderedEquals(['manual: 4,5', 'manual: 3,5']));
  });

  test('splitting two photos out of four, and undoing', () async {
    final id = (await repository.create(['2', '3', '4', '5']))!;
    expect(await groups(), ['manual: 2,3,4,5']);
    final result = (await repository.split(id, [4, 5]))!;
    expect(await groups(), unorderedEquals(['manual: 2,3', 'manual: 4,5']));
    expect(result.groupId, isNot(id));

    await repository.restore(result.undo);
    expect(await groups(), ['manual: 2,3,4,5']);
    expect((await db.select(db.manualGroups).getSingle()).id, id);
    expect(await positions(id), {2: 0, 3: 1, 4: 2, 5: 3});
  });

  test('splitting the best out gives the rest a new best', () async {
    await (db.update(db.assets)..where((t) => t.id.equals(5))).write(
      const AssetsCompanion(isFavorite: Value(true)),
    );
    final id = (await repository.create(['2', '3', '4', '5']))!;
    expect(await groups(), ['manual: 5,2,3,4']);
    await repository.split(id, [5, 4]);
    // The new group: favorite 5 first; the rest: 2 has the larger file.
    expect(await groups(), unorderedEquals(['manual: 5,4', 'manual: 2,3']));
  });

  test(
    'a split below two items removes the original; bad splits do nothing',
    () async {
      final id = (await repository.create(['3', '4', '5']))!;
      expect(await repository.split(id, [4]), isNull);
      expect(await repository.split(id, [3, 4, 5]), isNull);
      final result = (await repository.split(id, [3, 4]))!;
      expect(await groups(), ['manual: 3,4']);
      await repository.restore(result.undo);
      expect(await groups(), ['manual: 3,4,5']);
    },
  );

  test(
    'a split photo stays in its other groups and automatic groups',
    () async {
      await syncAndScan();
      final a = (await repository.create(['1', '3', '4', '5']))!;
      await repository.create(['4', '5']);
      await repository.split(a, [4, 5]);
      expect(
        await groups(),
        unorderedEquals([
          'similar: 1,2',
          'manual: 3,1',
          'manual: 4,5',
          'manual: 4,5',
        ]),
      );
    },
  );

  Future<void> favorite(int id) =>
      (db.update(db.assets)..where((t) => t.id.equals(id))).write(
        const AssetsCompanion(isFavorite: Value(true)),
      );

  Future<void> trash(int index) => container
      .read(trashRepositoryProvider)
      .trash([items[index]], retentionDays: 30);

  test(
    'removing the best re-picks, even when the next is not the best',
    () async {
      final id = (await repository.create(['3', '4']))!;
      await repository.add(id, ['5']);
      await favorite(5);
      expect(await groups(), ['manual: 3,4,5']);
      await repository.removeItem(id, 3);
      // The next in order is 4, but the favorite 5 is the best of the rest.
      expect(await groups(), ['manual: 5,4']);
    },
  );

  test('removing a photo that is not the best leaves the best alone', () async {
    final id = (await repository.create(['3', '4', '5']))!;
    await favorite(5);
    await repository.removeItem(id, 4);
    expect(await groups(), ['manual: 3,5']);
  });

  test(
    'removing the best shown re-picks when the stored first is trashed',
    () async {
      await favorite(5);
      final id = (await repository.create(['5', '2']))!;
      await repository.add(id, ['3', '4']);
      await favorite(4);
      await trash(4); // photo 5, stored first
      // Shown: 2, 3, 4; the best shown is 2.
      expect(await groups(), ['manual: 2,3,4']);
      await repository.removeItem(id, 2);
      expect(await groups(), ['manual: 4,3']);
    },
  );

  test(
    'removing leaves a group with fewer than two items outside the trash',
    () async {
      final id = (await repository.create(['3', '4', '5']))!;
      await trash(4); // photo 5
      final backup = (await repository.removeItem(id, 4))!;
      expect(await groups(), isEmpty);
      expect(await db.select(db.manualGroups).get(), isEmpty);
      // The trashed photo coming back does not bring the group back.
      await container.read(trashRepositoryProvider).restore(['5']);
      expect(await groups(), isEmpty);
      // Undo does.
      await repository.restore(backup);
      expect(await groups(), ['manual: 3,4,5']);
    },
  );

  test(
    'splitting a group with trashed members counts the ones outside',
    () async {
      final id = (await repository.create(['2', '3', '4', '5']))!;
      await trash(4); // photo 5
      final result = (await repository.split(id, [2, 3]))!;
      // The original keeps 4 and the trashed 5: one outside the trash.
      expect(await groups(), ['manual: 2,3']);
      await container.read(trashRepositoryProvider).restore(['5']);
      expect(await groups(), ['manual: 2,3']);
      await repository.restore(result.undo);
      expect(await groups(), ['manual: 2,3,4,5']);
    },
  );

  test(
    'splitting out the best shown re-picks when the stored first is trashed',
    () async {
      await favorite(5);
      final id = (await repository.create(['5', '2']))!;
      await repository.add(id, ['3', '4', '1']);
      await favorite(4);
      await trash(4); // photo 5, stored first; the best shown is 2
      expect(await groups(), ['manual: 2,3,4,1']);
      await repository.split(id, [2, 1]);
      // The best of 3 and 4 is the favorite 4; the moved pair has 1 first.
      expect(await groups(), unorderedEquals(['manual: 4,3', 'manual: 1,2']));
    },
  );

  test('deleting a group keeps its items', () async {
    final id = (await repository.create(['3', '4']))!;
    await repository.delete(id);
    expect(await groups(), isEmpty);
    expect(await db.select(db.manualGroupItems).get(), isEmpty);
    expect(await db.select(db.assets).get(), hasLength(5));
  });
}
