import 'package:clean_gallery/core/database/app_database.dart';
import 'package:drift/drift.dart';

/// The groups the user built by hand, in the `manual_groups` and
/// `manual_group_items` tables (issue #24).
///
/// They are kept apart from the automatic groups, which each analysis
/// rebuilds, so a manual group survives any analysis. Only rows change
/// here: no file is moved, copied or deleted. Reads for screens are in
/// `MediaIndexRepository.duplicateGroups`.
final class ManualGroupRepository {
  /// Creates the repository on [_db].
  const ManualGroupRepository(this._db);

  final AppDatabase _db;

  /// A number increased on every change to the manual groups, so the
  /// duplicate lists reload.
  Stream<int> watchChanges() {
    var changes = 0;
    return _db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            _db.manualGroups,
            _db.manualGroupItems,
          ]),
        )
        .map((_) => ++changes);
  }

  /// Creates a group of the items with [ids], the first one carrying the
  /// "Best" badge. Returns its id, or `null` when fewer than two different
  /// items are given.
  Future<int?> create(Iterable<String> ids, {DateTime? now}) async {
    final keys = _keys(ids);
    if (keys.length < 2) return null;
    return await _db.transaction(() async {
      final id = await _db
          .into(_db.manualGroups)
          .insert(
            ManualGroupsCompanion.insert(createdAt: now ?? DateTime.now()),
          );
      await _insert(id, keys, from: 0);
      return id;
    });
  }

  /// Adds the items with [ids] to group [groupId], after its own; returns
  /// how many were not in it yet.
  Future<int> add(int groupId, Iterable<String> ids) =>
      _db.transaction(() async {
        final present = await _members(groupId);
        final added = [
          for (final key in _keys(ids))
            if (!present.contains(key)) key,
        ];
        await _insert(groupId, added, from: present.length);
        return added.length;
      });

  /// Merges the manual groups [groupIds] and the items with [ids] into one
  /// group: the union of everything, an item in several counted once, in
  /// the order of the groups then of [ids]. Returns the id of the group
  /// that holds it: the first of [groupIds] (the other groups are deleted),
  /// or a new group when [groupIds] is empty. `null` when the union has
  /// fewer than two items.
  Future<int?> merge(
    List<int> groupIds,
    Iterable<String> ids, {
    DateTime? now,
  }) async {
    if (groupIds.isEmpty) return await create(ids, now: now);
    return await _db.transaction(() async {
      final target = groupIds.first;
      final present = await _members(target);
      final union = <int>{...present};
      for (final other in groupIds.skip(1)) {
        union.addAll(await _members(other));
      }
      union.addAll(_keys(ids));
      if (union.length < 2) return null;
      await _insert(target, [
        for (final key in union)
          if (!present.contains(key)) key,
      ], from: present.length);
      for (final other in groupIds.skip(1)) {
        await delete(other);
      }
      return target;
    });
  }

  /// Deletes group [id] and its list; the files stay.
  Future<void> delete(int id) =>
      (_db.delete(_db.manualGroups)..where((t) => t.id.equals(id))).go();

  /// Items of group [groupId] in their order, trashed or not.
  Future<List<int>> _members(int groupId) async {
    final items = _db.manualGroupItems;
    final rows =
        await (_db.select(items)
              ..where((t) => t.groupId.equals(groupId))
              ..orderBy([(t) => OrderingTerm.asc(t.position)]))
            .get();
    return [for (final row in rows) row.assetId];
  }

  Future<void> _insert(int groupId, List<int> keys, {required int from}) =>
      _db.batch((batch) {
        batch.insertAll(_db.manualGroupItems, [
          for (final (i, key) in keys.indexed)
            ManualGroupItemsCompanion.insert(
              groupId: groupId,
              assetId: key,
              position: from + i,
            ),
        ]);
      });

  /// The distinct item ids of [ids], in order, as database keys.
  static List<int> _keys(Iterable<String> ids) => [
    ...{for (final id in ids) ?int.tryParse(id)},
  ];
}
