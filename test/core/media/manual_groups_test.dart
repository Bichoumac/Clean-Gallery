import 'package:clean_gallery/core/database/app_database.dart';
import 'package:clean_gallery/core/database/manual_group_repository.dart';
import 'package:clean_gallery/core/media/duplicates.dart';
import 'package:clean_gallery/core/media/media_index.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/domain/album.dart';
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

  test('a group needs two different items; the first is the best', () async {
    expect(await repository.create(['3']), isNull);
    expect(await repository.create(['3', '3']), isNull);
    expect(await repository.create(['5', '3', '4']), isNotNull);
    expect(await groups(), ['manual: 5,3,4']);
    final group =
        (await container
                .read(mediaIndexRepositoryProvider)
                .duplicateGroups(MediaSelection.all))
            .single;
    expect(group.isManual, isTrue);
    expect(group.best.id, '5');
    expect(group.id, lessThan(0), reason: 'never meets an automatic id');
  });

  test('adding keeps the order and counts only new items', () async {
    final id = (await repository.create(['3', '4']))!;
    expect(await repository.add(id, ['4', '5', '1', '5']), 2);
    expect(await repository.add(id, ['1']), 0);
    expect(await groups(), ['manual: 3,4,5,1']);
  });

  test('merging gives the union, an item in both counted once', () async {
    final a = (await repository.create(['3', '4']))!;
    final b = (await repository.create(['4', '5']))!;
    final merged = await repository.merge([a, b], const []);
    expect(merged, a);
    expect(await groups(), ['manual: 3,4,5']);
    expect(await db.select(db.manualGroups).get(), hasLength(1));
  });

  test('merging adds the items of automatic groups too', () async {
    await syncAndScan();
    final a = (await repository.create(['3', '4']))!;
    await repository.merge([a], ['1', '2', '3']);
    // The similar group 1,2 is now inside the manual group: it replaces it.
    expect(await groups(), ['manual: 3,4,1,2']);
    expect(await repository.merge([], ['5', '5']), isNull);
    final other = await repository.merge([], ['5', '1']);
    expect(other, isNotNull);
  });

  test('an item can be in several groups', () async {
    await repository.create(['3', '4']);
    await repository.create(['4', '5']);
    expect(await groups(), unorderedEquals(['manual: 3,4', 'manual: 4,5']));
  });

  test('a group survives a new analysis', () async {
    await syncAndScan();
    await repository.create(['3', '5']);
    expect(await groups(), containsAll(['similar: 1,2', 'manual: 3,5']));

    await container.read(duplicateScanProvider.notifier).reanalyze();
    expect(await groups(), containsAll(['similar: 1,2', 'manual: 3,5']));
    await container.read(duplicateScanProvider.notifier).run();
    expect(await groups(), containsAll(['similar: 1,2', 'manual: 3,5']));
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

  test('deleting a group keeps its items', () async {
    final id = (await repository.create(['3', '4']))!;
    await repository.delete(id);
    expect(await groups(), isEmpty);
    expect(await db.select(db.manualGroupItems).get(), isEmpty);
    expect(await db.select(db.assets).get(), hasLength(5));
  });
}
